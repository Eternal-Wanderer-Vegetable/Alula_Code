import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
    'dirty shared buffers replace disk hits, update during search, and restore disk on close',
    skip: !_hasRipgrep(),
    (tester) async {
      final fixture = jsonDecode(
        File('../tools/vscode-parity/fixtures/src-04/open-buffers.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      final disk = fixture['disk'] as Map<String, Object?>;
      final first = fixture['firstBuffers'] as Map<String, Object?>;
      final edited = fixture['editedBuffers'] as Map<String, Object?>;
      final temp = Directory.systemTemp.createTempSync('alula-src04-');
      final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
      for (final MapEntry(key: path, :value) in disk.entries) {
        File(p.join(workspace.path, path)).writeAsStringSync(value as String);
      }
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final release = Completer<void>();
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await tester.runAsync(() => temp.delete(recursive: true));
      });
      final session = SessionStore(path: p.join(temp.path, 'session.json'));
      expect(session.save({'groups': [], 'workspace': workspace.path}), isTrue);
      late CommandService commands;
      var delayed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            autoLsp: false,
            layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
            keybindingsStore:
                KeybindingsStore(path: p.join(temp.path, 'keys.json')),
            sessionStore: session,
            onCommandServiceReady: (value) => commands = value,
            searchProcessStarter: (exe, args, {workingDirectory}) async {
              if (exe == 'rg' && args.contains('--json') && !delayed) {
                delayed = true;
                await release.future;
              }
              return Process.start(exe, args,
                  workingDirectory: workingDirectory);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder editor(String text) => find.descendant(
            of: find.byType(RustTextInputField),
            matching: find.byWidgetPredicate((widget) =>
                widget is EditableText && widget.controller.text == text),
          );
      Future<void> waitFor(bool Function() done) async {
        for (var i = 0; i < 100 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(done(), isTrue);
      }

      Future<void> open(String file) async {
        final opening = commands.execute('workbench.action.files.openFile');
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byWidgetPredicate((widget) =>
              widget is TextField && widget.decoration?.labelText == '文件路径'),
          p.join(workspace.path, file),
        );
        await tester.tap(find.widgetWithText(FilledButton, '打开'));
        await tester.pumpAndSettle();
        await opening;
      }

      Future<void> closeActive({bool discard = false}) async {
        final closing = commands.execute('workbench.action.closeActiveEditor');
        await tester.pumpAndSettle();
        if (discard) {
          await tester.tap(find.byKey(const ValueKey('editor-close-discard')));
          await tester.pumpAndSettle();
        }
        await closing;
      }

      Finder row(String file, int line) => find.text('$file · 行 $line');
      Finder hits(int count) => find.textContaining('ripgrep · $count 个匹配');

      await open('removed.txt');
      await tester.enterText(
          editor('needle\n'), first['removed.txt'] as String);
      await tester.pumpAndSettle();
      await open('added.txt');
      final firstAdded = first['added.txt'] as String;
      final editedAdded = edited['added.txt'] as String;
      await tester.enterText(editor('old disk contents\n'), firstAdded);
      await tester.pumpAndSettle();
      await commands.execute('workbench.action.splitEditorRight');
      await tester.pumpAndSettle();
      expect(editor(firstAdded), findsNWidgets(2));

      await commands.execute('view.search');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('search-input')),
          fixture['query'] as String);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await waitFor(() => delayed && row('added.txt', 1).evaluate().isNotEmpty);
      expect(row('added.txt', 1), findsOneWidget);
      expect(row('removed.txt', 1), findsNothing);

      await tester.enterText(editor(firstAdded).last, editedAdded);
      await tester.pump();
      expect(row('added.txt', 1), findsNothing);
      release.complete();
      await waitFor(() => hits(2).evaluate().isNotEmpty);
      expect(row('added.txt', 2), findsOneWidget);
      expect(row('added.txt', 1), findsNothing);
      expect(row('disk.txt', 1), findsOneWidget);
      expect(row('removed.txt', 1), findsNothing);

      await tester.tap(row('added.txt', 2));
      await waitFor(() => tester.widgetList<EditableText>(editor(editedAdded))
          .any((view) => view.controller.selection.textInside(view.controller.text) ==
              fixture['query']));
      expect(
        tester.widgetList<EditableText>(editor(editedAdded)).map((view) =>
            view.controller.selection.textInside(view.controller.text)),
        contains(fixture['query']),
      );
      await closeActive();
      await waitFor(() => editor(editedAdded).evaluate().length == 1);
      expect(row('added.txt', 2), findsOneWidget);
      await tester.tap(editor(editedAdded));
      await tester.pumpAndSettle();
      await closeActive(discard: true);
      await waitFor(() => hits(1).evaluate().isNotEmpty);
      expect(row('added.txt', 2), findsNothing);

      final removed = first['removed.txt'] as String;
      await waitFor(() => editor(removed).evaluate().isNotEmpty);
      await tester.tap(editor(removed));
      await tester.pumpAndSettle();
      await closeActive(discard: true);
      await waitFor(() => hits(2).evaluate().isNotEmpty);
      expect(row('removed.txt', 1), findsOneWidget);
      expect(row('disk.txt', 1), findsOneWidget);
      for (final MapEntry(key: file, :value) in disk.entries) {
        expect(File(p.join(workspace.path, file)).readAsStringSync(), value);
      }
    },
  );
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
