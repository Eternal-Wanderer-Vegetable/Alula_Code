import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/search/search_editor_document.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/src-13/search-editor-rerun.json')
          .readAsStringSync()) as Map<String, dynamic>;
  final first = fixture['first'] as String;
  final second = fixture['second'] as String;
  final note = fixture['note'] as String;
  final excluded = fixture['exclude'] as String;

  testWidgets('SRC-13 reruns, cancels old searches and keeps editor ownership',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-src13-test-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    final settings = File(p.join(root.path, '.vscode', 'settings.json'));
    settings.parent.createSync();
    settings.writeAsStringSync(jsonEncode({
      'search.searchEditor.reusePriorSearchConfiguration': true,
      'search.searchEditor.defaultNumberOfContextLines': null,
      'search.searchOnType': false,
    }));
    for (final entry in (fixture['files'] as Map).entries) {
      File(p.join(root.path, entry.key as String))
          .writeAsStringSync(entry.value as String);
    }
    tester.view.physicalSize = const Size(1360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workers = <Process>[];
    final exited = <int, int>{};
    addTearDown(() async {
      for (final worker in workers) {
        if (!exited.containsKey(worker.pid)) worker.kill();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temp.delete(recursive: true));
    });
    late CommandService commands;
    final sharedSession = SessionStore(path: p.join(temp.path, 'session.json'));
    Widget app() => MaterialApp(
          home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
            sessionStore: sharedSession,
            keybindingsStore:
                KeybindingsStore(path: p.join(temp.path, 'keys.json')),
            onCommandServiceReady: (value) => commands = value,
            searchProcessStarter: (exe, args, {workingDirectory}) async {
              if (exe == 'rg' &&
                  args.contains('--json') &&
                  args.any((arg) => arg.contains('hold-editor'))) {
                final worker = await Process.start(
                  'node',
                  ['-e', 'setInterval(() => {}, 1000)'],
                  workingDirectory: workingDirectory,
                );
                workers.add(worker);
                worker.exitCode.then((code) => exited[worker.pid] = code);
                return worker;
              }
              return Process.start(exe, args,
                  workingDirectory: workingDirectory);
            },
          ),
        );
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 600));

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 200 && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    final query = find.byKey(const ValueKey('search-editor-query'));
    final rerun = find.byKey(const ValueKey('search-editor-rerun'));
    final cancel = find.byKey(const ValueKey('search-editor-cancel'));
    final editor = find.byType(RustTextInputField);
    RustTextInputField view() => tester.widget<RustTextInputField>(editor);
    TextField queryField() => tester.widget<TextField>(query);
    SearchEditorDocument document() =>
        SearchEditorDocument.parse(view().inputWindow.text);

    await commands.execute('search.action.openNewEditor', arguments: {
      'query': first,
      'filesToExclude': excluded,
      'contextLines': 2,
      'triggerSearch': true,
    });
    await waitFor(
        () => query.evaluate().isNotEmpty && document().body.contains(first));
    await waitFor(() => queryField().focusNode!.hasPrimaryFocus);
    final originalId = view().inputWindow.document.id;
    expect(document().settings.exclude, excluded);
    expect(document().settings.contextLines, 2);
    expect(document().body, isNot(contains('skip.txt')));
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText));
    await tester.enterText(editable, '${view().inputWindow.text}$note\n');
    await tester.pumpAndSettle();
    expect(document().body, contains(note));
    await commands.execute('search.action.focusQueryEditorWidget');
    await waitFor(() => queryField().focusNode!.hasPrimaryFocus);

    await tester.enterText(query, 'hold-editor-one');
    await tester.tap(rerun);
    await waitFor(() => workers.length == 1);
    expect(document().body, contains(note));
    await tester.enterText(query, second);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await waitFor(() =>
        exited.containsKey(workers.first.pid) &&
        document().body.contains(second));
    expect(exited[workers.first.pid], isNot(0));
    expect(document().body, isNot(contains(note)));
    expect(document().body, isNot(contains(first)));
    expect(document().settings.query, second);

    await tester.enterText(editable, '${view().inputWindow.text}$note\n');
    await tester.pumpAndSettle();
    await tester.enterText(query, 'hold-editor-cancel');
    await tester.tap(rerun);
    await waitFor(() => workers.length == 2 && cancel.evaluate().isNotEmpty);
    await tester.tap(cancel);
    await waitFor(() =>
        exited.containsKey(workers.last.pid) && cancel.evaluate().isEmpty);
    expect(document().body, contains(note));
    expect(document().body, contains(second));
    expect(document().settings.query, second);

    await commands.execute('search.action.openEditor', arguments: {
      'query': first,
      'triggerSearch': false,
    });
    await waitFor(() => queryField().controller!.text == first);
    expect(view().inputWindow.document.id, originalId);
    expect(document().body, contains(note));

    await commands.execute('search.action.openNewEditorToSide', arguments: {
      'triggerSearch': false,
    });
    await waitFor(
        () => query.evaluate().length == 2 && editor.evaluate().length == 2);
    final side = tester
        .widgetList<RustTextInputField>(editor)
        .firstWhere((field) => field.inputWindow.document.id != originalId);
    final sideDocument = SearchEditorDocument.parse(side.inputWindow.text);
    expect(sideDocument.settings.exclude, excluded);
    expect(sideDocument.settings.contextLines, 2);
    expect(sideDocument.body, isEmpty);
    expect(
        tester.widgetList<TextField>(query).any((field) =>
            field.controller!.text.isEmpty && field.focusNode!.hasPrimaryFocus),
        isTrue);
  }, skip: !_available('rg') || !_available('node'));
}

bool _available(String executable) {
  try {
    return Process.runSync(executable, ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
