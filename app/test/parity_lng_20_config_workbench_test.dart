import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:alula_app/workbench/configuration_proposals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  List<ConfigurationProposal> items(String name, String fixture,
          {String language = 'jsonc'}) =>
      configurationProposals(
          text: fixture.replaceFirst('|', ''),
          caret: fixture.indexOf('|'),
          language: language,
          name: name,
          extensions: ['vscode.json', 'example.a', 'example.b', 'example.b'],
          languages: ['rust', 'dart', 'json'],
          keys: {'editorTextFocus': 'boolean'}).toList();
  test('registration filters, ranges, overrides and extension inventory', () {
    const task = r'{"command":"${fi|le}"}';
    final rows = items('tasks.json', task);
    expect(rows, hasLength(17));
    expect(rows.map((item) => item.label).toSet(), hasLength(17));
    expect(rows.first.matchingLabels,
        [r'${workspaceFolder}', r'"${workspaceFolder}"']);
    expect(rows.first.start, 12);
    expect(rows.first.end, 19);
    expect(rows.last.snippet, isTrue);
    expect(items('other.json', task), isEmpty);
    expect(items('launch.json', task, language: 'json'), isEmpty);
    expect(items('x.code-workspace', '{"settings":{"x":"|"}}'), isEmpty);
    expect(items('x.code-workspace', '{"tasks":{"x":"|"}}'), hasLength(17));
    expect(items('launch.json', '{"|": "name"}'), isEmpty);
    expect(items('tasks.json', r'{"x":"${file}|"}').first.start, 13);
    expect(items('keybindings.json', '[{"command":"un|known"}]'), isEmpty);
    final key =
        items('keybindings.json', '[{"when":"ed|itorTextFocus"}]').single;
    expect([key.label, key.start, key.insertEnd, key.end],
        ['editorTextFocus', 10, 12, 25]);
    expect(
        items('package.json', '{"contributes":{"views":{"x":[{"when":"|"}]}}}',
                language: 'json')
            .single
            .label,
        'editorTextFocus');
    expect(
        items(
            'package.json', '{"contributes":{"commands":[{"enablement":"|"}]}}',
            language: 'json'),
        isEmpty);
    expect(
        items('extensions.json', '{"recommendations":["example.a",|]}')
            .single
            .label,
        'example.b');
    expect(
        items('a.code-workspace',
                '{"extensions":{"recommendations":["example.b",|]}}')
            .single
            .label,
        'example.a');
    expect(
        items('settings.json',
                '{"settingsSync.ignoredExtensions":["example.a",|]}')
            .map((e) => e.label),
        ['vscode.json', 'example.b']);
    expect(items('settings.json', '{"remote.extensionKind":{ | }}').first.text,
        contains('"ui"'));
    expect(items('settings.json', '{"[ru|st][dart]":{}}'), isEmpty);
    expect(items('settings.json', '{"[rust][da|rt]":{}}').map((e) => e.label),
        ['[dart]', '[json]']);
    for (final (fixture, count) in [
      ('{"remote.portsAttributes":{ | }}', 3),
      ('{"files.exclude":{ | }}', 6),
      ('{"search.exclude":{"*.js": | }}', 2),
      ('{"files.associations":{ | }}', 2),
      ('{"files.associations":{"*.js":"|"}}', 3),
      ('{"window.title":"|"}', 21),
      ('{"workbench.editor.label.patterns":{"*":"|"}}', 4),
      ('{"files.defaultLanguage":"|"}', 4),
    ]) {
      expect(items('settings.json', fixture), hasLength(count),
          reason: fixture);
    }
    expect(
        items('extensions.json',
                '{"recommendations":["example.a","example.b",|]}')
            .single
            .text,
        '"vscode.csharp"');
    const launch =
        '{"configurations":[\r\n{"name":"😀"},{"type":"unknown"},{"name":"server"}]}';
    final symbols = launchTargets(launch);
    expect(symbols.map((s) => s.name), ['😀', 'server']);
    expect(symbols.last.startUtf16, launch.indexOf('{"name":"server"}'));
    expect(symbols.last.line, 2);
  });
  for (final (filename, source, prefix, choice, replace, scoped) in [
    (
      'launch.json',
      r'{"configurations":[{"name":"😀 Run","program":"${fiXX}"}]}',
      'fi',
      r'${fileBasename}',
      r'${fiXX}',
      true
    ),
    (
      'tasks.json',
      r'{"tasks":[{"label":"😀 job","command":"${fiXX}"}]}',
      'fi',
      r'${fileBasename}',
      r'${fiXX}',
      false
    ),
    (
      'settings.json',
      r'{"window.title":"😀 ${activeXX}"}',
      'active',
      r'${activeEditorShort}',
      r'${activeXX}',
      true
    ),
    (
      'keybindings.json',
      '[{"key":"ctrl+9","command":"missing.command","when":"editorTextF"}]',
      'editorTextF',
      'editorTextFocus',
      'editorTextF',
      false
    ),
    (
      'extensions.json',
      '{"recommendations":[""]}',
      '["',
      'ms-vscode.js-debug',
      '""',
      false
    ),
  ]) {
    testWidgets('configuration-editing at $filename scoped=$scoped',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-ext-');
      final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      File write(Directory parent, String name, String text) =>
          File(p.join(parent.path, name))..writeAsStringSync(text);

      String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
      final left = Directory(p.join(root.path, 'left'))..createSync();
      Directory(p.join(root.path, 'right')).createSync();
      final workspace = write(
          root,
          'ext.code-workspace',
          jsonEncode({
            'folders': [
              {'path': 'left'},
              {'path': 'right'}
            ]
          }));

      final folder = scoped
          ? (Directory(p.join(left.path, '.vscode'))..createSync())
          : left;
      final inputFile = write(folder, filename, disk(source));
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await deleteWatchedFixture(scratch, tester: tester);
      });
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          if (scoped) 'workspaceFile': workspace.path,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 435001,
              'docs': [
                {'id': 435001, 'path': inputFile.path}
              ],
            },
          ],
        });
      tester.view.physicalSize = const Size(1540, 1120);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: scoped ? workspace.path : null,
          useDesktopStartupEditor: true,
          workspaceTrustStore: trust,
          onCommandServiceReady: (service) => commands = service,
          layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: p.join(profile.path, 'keys.json')),
          recentHistoryPath: p.join(profile.path, 'recent.json'),
        ),
      ));

      Future<void> until(bool Function() condition, String reason) async {
        for (var pass = 0; !condition() && pass < 620; pass++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(condition(), isTrue, reason: reason);
      }

      Future<void> execute(String id) async {
        CommandExecutionStatus? status;
        final result = commands.execute(id).then((value) => status = value);
        await until(() => status != null, id);
        expect(await result, CommandExecutionStatus.executed);
        await tester.pumpAndSettle();
      }

      final editor = find.byType(RustTextInputField).first;
      final editable = find
          .descendant(of: editor, matching: find.byType(EditableText))
          .first;
      TextEditingController controller() =>
          tester.widget<EditableText>(editable).controller;
      AlulaDoc document() =>
          tester.widget<RustTextInputField>(editor).inputWindow.document;
      await until(() => editable.evaluate().isNotEmpty, 'open source');
      await tester.showKeyboard(editable);

      Future<void> caret(int offset) async {
        await tester.showKeyboard(editable);
        tester.testTextInput.updateEditingValue(controller()
            .value
            .copyWith(selection: TextSelection.collapsed(offset: offset)));
        await tester.pump();
      }

      String text() => document().resync().content;

      expect(text(), source);
      commands.context.setValue('editorTextFocus', true);
      final offset = source.lastIndexOf(prefix) + prefix.length;
      await caret(offset);
      final request = commands.execute('editor.completion');
      final row = filename == 'settings.json'
          ? find.byKey(ValueKey('qi-$choice'))
          : find.byWidgetPredicate((w) =>
              w is ListTile &&
              w.title is Text &&
              (w.title as Text).data == choice);
      await until(() => row.evaluate().isNotEmpty, 'dynamic $choice');
      expect(row, findsOneWidget);
      await tester.tap(row);
      final expected = source.replaceFirst(
          replace, filename == 'extensions.json' ? jsonEncode(choice) : choice);
      await until(() => text() == expected, 'applied dynamic range');
      expect(await request, CommandExecutionStatus.executed);
      await execute('editor.undo');
      await until(() => text() == source, 'single undo');
      expect(inputFile.readAsBytesSync(), utf8.encode(disk(source)));
      if (filename == 'launch.json') {
        final showing = commands.execute('workbench.action.gotoSymbol');
        final symbol = find.byKey(const ValueKey('qi-😀 Run'));
        await until(
            () => symbol.evaluate().isNotEmpty, 'Launch Targets symbol');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(await showing, CommandExecutionStatus.executed);
      }
    });
  }
}
