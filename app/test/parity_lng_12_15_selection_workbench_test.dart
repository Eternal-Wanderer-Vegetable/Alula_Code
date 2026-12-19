import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_test/flutter_test.dart';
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

  // Same line numbers as tools/vscode-parity/p08-provider-behavior.mjs.
  const expand = 'editor.action.smartSelect.expand';
  const shrink = 'editor.action.smartSelect.shrink';
  test('selection bindings follow the host platform', () {
    for (final host in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS
    ]) {
      final keys = KeybindingSet.defaultsFor(host);
      final mac = host == TargetPlatform.macOS;
      expect(
          keys[expand],
          mac
              ? 'cmd+ctrl+shift+arrowright,ctrl+shift+arrowright'
              : 'alt+shift+arrowright');
      expect(
          keys[shrink],
          mac
              ? 'cmd+ctrl+shift+arrowleft,ctrl+shift+arrowleft'
              : 'alt+shift+arrowleft');
    }
  });
  const fixtures = [
    (
      'html',
      '<section>\n  <script>\n    function add(a, b) { return a + b; }\n    const sum = add(1, 2);\n    const broken = ;\n  </script>\n  <style>.a { colr: red; }</style>\n</section>',
      3,
      17
    ),
    ('css', '.item {\n  colr: red;\n}\n.item { color: blue; }', 1, 10),
    (
      'json',
      '{\n  "accent": "#aabbcc",\n  "\$defs": {"n":{"type":"string"}},\n  "item": {"\$ref":"#/\$defs/n"},\n  "bad": true,\n}',
      1,
      16
    ),
    (
      'md',
      '# Scope Alpha\n\n![logo](./logo.png)\n\n[bad](#missing)\n\n## Nested\n\n[text][b]\n\n[b]: ./notes.md\n[a]: ./notes.md\n\n[go](./notes.md)',
      2,
      10
    ),
    ('txt', '  oneTwo 🌟\n  oneTwo 🌟\n', 0, 6),
  ];
  for (final (ext, source, line, column) in fixtures) {
    testWidgets('smart selection expands and shrinks nested $ext ranges',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-select-');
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
              'active': 573,
              'docs': [
                {'id': 573, 'path': file.path}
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
      RustTextInputField editor() => tester.widget<RustTextInputField>(field);
      Future<void> until(bool Function() ready, String reason) async {
        for (var i = 0; i < 500 && !ready(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(ready(), isTrue, reason: reason);
      }

      Future<void> run(String command, [Object? arg]) async {
        CommandExecutionStatus? status;
        commands
            .execute(command, arguments: arg)
            .then((result) => status = result);
        await until(() => status != null, 'finish $command');
        await tester.pump();
        expect(status, CommandExecutionStatus.executed);
      }

      await until(
          () =>
              edit.evaluate().isNotEmpty &&
              (ext == 'txt' || editor().foldingProviderKey != null),
          '$ext service ready');
      await tester.showKeyboard(edit);
      final doc = editor().inputWindow.document;
      final input = tester.widget<EditableText>(edit).controller;
      final caret = source
          .split('\n')
          .take(line)
          .fold<int>(column, (n, text) => n + text.length + 1);
      final original = TextSelection.collapsed(offset: caret);
      input.selection = original;
      await tester.pump();

      if (ext == 'txt') {
        expect(editor().foldingProviderKey, isNull);
        await run('editor.addCursorBelow');
        expect(editor().additionalSelections, hasLength(1));
        await run(expand);
        expect(input.selection.textInside(source), 'Two');
        expect(editor().additionalSelections.single.textInside(source), 'Two');
        await run(expand);
        expect(input.selection.textInside(source), 'oneTwo');
        expect(
            editor().additionalSelections.single.textInside(source), 'oneTwo');
        await run(expand);
        expect(input.selection.textInside(source), 'oneTwo 🌟');
        await run(expand);
        expect(input.selection.textInside(source), '  oneTwo 🌟');
        await run(expand);
        expect(input.selection.textInside(source), source);
        expect(editor().additionalSelections, isEmpty);
        await run(shrink);
        expect(editor().additionalSelections.single.textInside(source),
            '  oneTwo 🌟');
        await run(expand);
        expect(editor().additionalSelections, isEmpty);
        input.selection = original;
        for (final key in [
          'selectSubwords',
          'selectLeadingAndTrailingWhitespace'
        ]) {
          await run(
              writeSettingsJsonCommandId,
              SettingsJsonWrite(SettingsJsonScope.user,
                  JsoncPropertyEdit.set(['editor.smartSelect.$key'], false)));
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
        }
        await run(expand);
        expect(input.selection.textInside(source), 'oneTwo');
        await run(expand);
        expect(input.selection.textInside(source), source);
      } else {
        final history = <TextSelection>[original];
        for (var i = 0; i < 16; i++) {
          await run(expand);
          final selected = input.selection;
          if (history.last == selected) break;
          expect(selected.start, lessThanOrEqualTo(history.last.start));
          expect(selected.end, greaterThanOrEqualTo(history.last.end));
          expect(selected.end - selected.start,
              greaterThan(history.last.end - history.last.start));
          history.add(selected);
        }
        final texts = history.map((s) => s.textInside(source)).toList();
        expect(
            texts,
            contains(switch (ext) {
              'html' => 'add(1, 2)',
              'css' => 'colr: red',
              'json' => '"accent": "#aabbcc"',
              _ => '(./logo.png)'
            }));
        expect(texts.last, source);
        expect(texts.length, greaterThanOrEqualTo(4));
        for (final previous in history.reversed.skip(1)) {
          await run(shrink);
          expect(input.selection.start, previous.start);
          expect(input.selection.end, previous.end);
        }
        if (ext == 'html') {
          final mac = defaultTargetPlatform == TargetPlatform.macOS;
          final modifiers = [
            LogicalKeyboardKey.shiftLeft,
            if (mac) ...[
              LogicalKeyboardKey.controlLeft,
              LogicalKeyboardKey.metaLeft
            ] else
              LogicalKeyboardKey.altLeft
          ];
          for (final key in modifiers) {
            await tester.sendKeyDownEvent(key);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          for (final key in modifiers.reversed) {
            await tester.sendKeyUpEvent(key);
          }
          await until(() => input.selection == history[1], 'expand shortcut');
          input.selection = const TextSelection.collapsed(offset: 2);
          await tester.pump();
          await run(shrink);
          expect(input.selection.extentOffset, 2);
          final pending = commands.execute(expand);
          input.selection = original;
          await tester.pump(const Duration(milliseconds: 80));
          expect(await pending, CommandExecutionStatus.executed);
          expect(input.selection, original);
        }
        if (ext == 'css') {
          const draft = '.a { /*🌟*/ color: red; }\n.b { /*🌟*/ color: tan; }';
          final offset = draft.indexOf('red') + 1;
          tester.testTextInput.updateEditingValue(TextEditingValue(
              text: draft, selection: TextSelection.collapsed(offset: offset)));
          await tester.pump();
          await run('editor.addCursorBelow');
          expect(editor().additionalSelections, hasLength(1));
          await run(expand);
          expect(input.selection.textInside(draft), 'red');
          expect(editor().additionalSelections.single.textInside(draft), 'tan');
          await run(expand);
          expect(input.selection.textInside(draft), 'color: red');
          expect(editor().additionalSelections.single.textInside(draft),
              'color: tan');
          await run(shrink);
          expect(input.selection.textInside(draft), 'red');
          expect(doc.resync().content, draft);
          expect(doc.isDirty, isTrue);
          expect(file.readAsBytesSync(), bytes);
          await run('editor.undo');
          final afterUndo = input.selection;
          await run(shrink);
          expect(input.selection, afterUndo);
        }
      }
      expect(doc.resync().content, source);
      expect(doc.isDirty, isFalse);
      expect(file.readAsBytesSync(), bytes);
    }, skip: ext != 'txt' && !native);
  }
}
