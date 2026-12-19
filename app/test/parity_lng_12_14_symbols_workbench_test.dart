import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();

  const fixtures = [
    (
      'html',
      '<section>\n<script>/*🌟*/ function add(a,b) {return a+b;}</script>\n<style>.item {color:red}</style>\n</section>',
      'add',
      'sum',
      'function sum'
    ),
    (
      'css',
      '/*🌟*/.item { color:red }\n.base { color:blue }',
      '.item',
      '.chip',
      '.chip'
    ),
    (
      'json',
      '{ "outer": {"prefix":"🌟", "accent": 5} }',
      'accent',
      'tone',
      '"tone"'
    ),
    ('rs', '/*🌟*/ fn local() {}\n', 'local', 'updated', 'fn updated'),
  ];
  for (final (ext, source, original, updated, anchor) in fixtures) {
    final fallback = ext == 'rs';
    testWidgets('outline and keyboard symbol picker follow $ext edits',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-symbol-');
      final root = Directory(p.join(scratch.path, 'site'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final bytes = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
      final file = File(p.join(root.path, 'test.$ext'))
        ..writeAsBytesSync(bytes);
      File(p.join(profile.path, 'settings.json'))
          .writeAsStringSync('{"editor.quickSuggestions":false}');
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          'workspace': root.path,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 571,
              'docs': [
                {'id': 571, 'path': file.path}
              ]
            }
          ],
        });
      tester.view.physicalSize = const Size(1520, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(scratch));
      });
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      )));
      final field = find.byType(RustTextInputField);
      final edit =
          find.descendant(of: field, matching: find.byType(EditableText));
      EditableText input() => tester.widget<EditableText>(edit);
      final outline = find.byKey(const ValueKey('outline-symbols-focus'));
      Finder row(String title) =>
          find.descendant(of: outline, matching: find.text(title));
      final quick = find.byKey(const ValueKey('quick-input'));
      final query =
          find.descendant(of: quick, matching: find.byType(TextField));
      Future<void> until(bool Function() ready, String reason) async {
        for (var i = 0; i < 500 && !ready(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(ready(), isTrue, reason: reason);
      }

      await until(
          () =>
              edit.evaluate().isNotEmpty &&
              commands.context['editorHasReferenceProvider'] == !fallback,
          '$ext provider state');
      final doc = tester.widget<RustTextInputField>(field).inputWindow.document;
      expect(doc.resync().content, source);
      unawaited(commands.execute('outline.focus'));
      await until(() => row(original).evaluate().isNotEmpty,
          'outline contains $original');
      if (ext == 'html') {
        expect(row('section'), findsOneWidget);
        expect(row('.item'), findsOneWidget);
      }
      if (ext == 'json') {
        expect(row('outer'), findsOneWidget);
        final collapse =
            find.descendant(of: outline, matching: find.byMaterialTooltip('折叠符号'));
        await tester.tap(collapse.first);
        await tester.pump();
        expect(row(original), findsNothing);
        await tester.tap(find
            .descendant(of: outline, matching: find.byMaterialTooltip('展开符号'))
            .first);
        await tester.pump();
        expect(row(original), findsOneWidget);
      }
      await tester.showKeyboard(edit);
      final draft = source.replaceFirst(original, updated);
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: draft, selection: const TextSelection.collapsed(offset: 0)));
      await until(() => row(updated).evaluate().isNotEmpty,
          'outline recomputed for the unsaved $updated');
      expect(row(original), findsNothing);
      expect(doc.isDirty, isTrue);
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await until(
          () => query.evaluate().isNotEmpty, 'keyboard opens Go to Symbol');
      await tester.pumpAndSettle();
      await tester.enterText(
          query, ext == 'json' ? '@$updated outer' : '@$updated');
      await until(
          () => find.byKey(ValueKey('qi-$updated')).evaluate().isNotEmpty,
          'symbol query finds $updated');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(() => quick.evaluate().isEmpty && input().focusNode.hasFocus,
          'focus returns after symbol navigation');
      expect(input().controller.selection.extentOffset, draft.indexOf(anchor));
      expect(doc.resync().content, draft);
      expect(file.readAsBytesSync(), bytes);
      await commands.execute('editor.undo');
      await until(() => row(original).evaluate().isNotEmpty,
          'outline restored after undo');
      expect(row(updated), findsNothing);
      expect(doc.resync().content, source);
      expect(doc.isDirty, isFalse);
      expect(file.readAsBytesSync(), bytes);
    }, skip: !fallback && !native);
  }
}
