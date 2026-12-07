import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/modal_editor.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _defaults = 'workbench.action.openRawDefaultSettings';
const _user = 'workbench.action.openSettingsJson';
const _workspace = 'workbench.action.openWorkspaceSettingsFile';
const _folder = 'workbench.action.openFolderSettingsFile';

void main() {
  test('parity-cfg-04-insertion keeps comments, strings and trailing commas',
      () {
    const source = '{\r\n'
        '  "folders": [], // 😀 keep on this line\r\n'
        '  "tasks": {"settings": "nested"}, /* retain */\r\n'
        '}\r\n';
    final inserted = insertWorkspaceSettings(source)!;
    expect(
        inserted, source.replaceFirst('}\r\n', '  "settings": {},\r\n}\r\n'));
    expect(decodeJsonc(inserted), {
      'folders': [],
      'tasks': {'settings': 'nested'},
      'settings': {},
    });
    expect(insertWorkspaceSettings(inserted), isNull);
    expect(
      decodeJsonc(insertWorkspaceSettings('{"folders": []}')!),
      {'folders': [], 'settings': {}},
    );
    expect(
        () => insertWorkspaceSettings('{"folders": [}'), throwsFormatException);
  });

  testWidgets('parity-cfg-04-defaults opens from the palette and is searchable',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount();
    expect(fixture.commands.isVisible(_workspace), isFalse);
    expect(fixture.commands.isVisible(_folder), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await tester.enterText(fixture.pickerInput, '>打开默认设置');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final doc = fixture.editor.inputWindow.document;
    final original = doc.resync().content;
    expect(doc.readOnly, isTrue);
    expect((jsonDecode(original) as Map)['editor.tabSize'], 4);
    expect(find.text(defaultSettingsName), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await fixture.run('editor.action.insertLineAfter');
    await fixture.run(saveFileCommandId);
    expect(doc.resync().content, original);
    expect(doc.isDirty, isFalse);
    expect(fixture.userSettings.existsSync(), isFalse);

    const query = '"editor.tabSize": 4';
    await fixture.run('editor.find');
    await tester.enterText(
      find.byKey(const ValueKey('find-query-input')),
      query,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('下一个匹配'));
    await tester.pumpAndSettle();
    final match = fixture.editor.inputWindow.initialValue;
    expect(match.selection.textInside(match.text), query);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await fixture.run(_defaults);
    expect(fixture.editor.inputWindow.document, same(doc));
  });

  for (final mode in ['some', 'off']) {
    testWidgets('parity-cfg-04-user preserves the $mode editor and saves',
        (tester) async {
      final fixture = _Fixture(tester);
      await fixture.mount(mode: mode);
      final open = fixture.commands.execute(_user);
      await tester.pumpAndSettle();
      expect(find.byType(ModalEditorDialog),
          mode == 'some' ? findsOneWidget : findsNothing);
      expect(fixture.editor.inputWindow.document.readOnly, isFalse);
      await fixture.edit('{"editor.tabSize": 3}\n');
      if (mode == 'some') {
        await tester.tap(find.byTooltip('移回编辑器标签'));
        await tester.pumpAndSettle();
      }
      await open;
      await fixture.run(saveFileCommandId);
      expect(
          fixture.userSettings.readAsStringSync(), '{"editor.tabSize": 3}\n');
      final doc = fixture.editor.inputWindow.document;
      await fixture.run(_user);
      expect(fixture.editor.inputWindow.document, same(doc));
    });
  }

  testWidgets('parity-cfg-04-workspace routes a single folder to its settings',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount(startup: fixture.first.path);
    expect(fixture.commands.isVisible(_workspace), isTrue);
    expect(fixture.commands.isVisible(_folder), isFalse);
    await fixture.run(_workspace);
    expect(fixture.settings(fixture.first).readAsStringSync(), '{\n}');
    await fixture.edit('{ // comment\n  "editor.tabSize": 5,\n}\n');
    await fixture.run(saveFileCommandId);
    expect(decodeJsonc(fixture.settings(fixture.first).readAsStringSync()),
        {'editor.tabSize': 5});
    expect(fixture.userSettings.existsSync(), isFalse);
  });

  testWidgets(
      'parity-cfg-04-workspace adds settings to the real workspace file',
      (tester) async {
    final fixture = _Fixture(tester);
    final source = '\uFEFF{\r\n'
        '  // metadata 😀\r\n'
        '  "folders": [{"path":"left/same"},{"path":"right/same"}],\r\n'
        '  "tasks": {},\r\n'
        '}\r\n';
    fixture.config.writeAsStringSync(source);
    await fixture.mount(startup: fixture.config.path);
    await fixture.run(_workspace);
    final doc = fixture.editor.inputWindow.document;
    expect(doc.readOnly, isFalse);
    final withSettings =
        source.replaceFirst('}\r\n', '  "settings": {},\r\n}\r\n');
    expect(fixture.config.readAsBytesSync(), utf8.encode(withSettings));
    expect(fixture.settings(fixture.first).existsSync(), isFalse);
    expect(fixture.settings(fixture.second).existsSync(), isFalse);
    await fixture.edit(doc
        .resync()
        .content
        .replaceFirst('"settings": {}', '"settings": {"editor.tabSize": 6}'));
    await fixture.run(_workspace);
    expect(fixture.editor.inputWindow.document, same(doc));
    expect(doc.isDirty, isTrue);
    expect(fixture.config.readAsBytesSync(), utf8.encode(withSettings));
    await fixture.run(saveFileCommandId);
    expect(
        fixture.config.readAsBytesSync(),
        utf8.encode(withSettings.replaceFirst(
            '"settings": {}', '"settings": {"editor.tabSize": 6}')));
  });

  testWidgets(
      'parity-cfg-04-roots cancel, disambiguate, reopen and fail safely',
      (tester) async {
    final fixture = _Fixture(tester);
    final draft = File(p.join(fixture.first.path, 'draft.txt'))
      ..writeAsStringSync('disk');
    fixture.config.writeAsStringSync(
        '{"folders":[{"path":"left/same"},{"path":"right/same"}]}');
    await fixture.mount(startup: fixture.config.path);
    expect(fixture.commands.isVisible(_folder), isTrue);
    await tester.tap(find.byKey(ValueKey((fixture.first.path, draft.path))));
    await tester.pumpAndSettle();
    await fixture.run(focusActiveEditorGroupCommandId);
    await fixture.edit('unsaved 😀');
    final source = fixture.editor.inputWindow.document;

    final cancelled = fixture.commands.execute(_folder);
    await tester.pumpAndSettle();
    expect(find.text('same'), findsWidgets);
    expect(fixture.pickerRoot(fixture.first), findsOneWidget);
    expect(fixture.pickerRoot(fixture.second), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await cancelled;
    expect(fixture.editor.inputWindow.document, same(source));
    expect(source.resync().content, 'unsaved 😀');
    expect(fixture.settings(fixture.second).existsSync(), isFalse);

    await fixture.pickRoot(fixture.second);
    final target = fixture.editor.inputWindow.document;
    expect(target, isNot(same(source)));
    await fixture.edit('{"editor.tabSize": 7}\n');
    await fixture.pickRoot(fixture.second);
    expect(fixture.editor.inputWindow.document, same(target));
    expect(target.resync().content, '{"editor.tabSize": 7}\n');
    expect(fixture.settings(fixture.second).readAsStringSync(), '{\n}');
    await fixture.run(saveFileCommandId);
    expect(fixture.settings(fixture.second).readAsStringSync(),
        '{"editor.tabSize": 7}\n');

    final blocked = File(p.join(fixture.first.path, '.vscode'))
      ..writeAsStringSync('occupied');
    await fixture.edit('{"editor.tabSize": 8}\n');
    await fixture.pickRoot(fixture.first);
    expect(find.textContaining('打开配置文件失败'), findsWidgets);
    expect(fixture.editor.inputWindow.document, same(target));
    expect(target.resync().content, '{"editor.tabSize": 8}\n');
    expect(blocked.readAsStringSync(), 'occupied');
    expect(fixture.settings(fixture.first).existsSync(), isFalse);
    expect(fixture.settings(fixture.second).readAsStringSync(),
        '{"editor.tabSize": 7}\n');
    expect(draft.readAsStringSync(), 'disk');
    expect(source.resync().content, 'unsaved 😀');
  });

  testWidgets('parity-cfg-04-dirty workspace blocks automatic insertion',
      (tester) async {
    final fixture = _Fixture(tester);
    const source = '{"folders":[{"path":"left/same"}]}';
    const draft = '{"folders":[{"path":"left/same"}]} // unsaved 😀';
    fixture.config.writeAsStringSync(source);
    await fixture.mount(
      startup: fixture.config.path,
      initialFile: fixture.config.path,
    );
    await fixture.run(focusActiveEditorGroupCommandId);
    await fixture.edit(draft);
    final doc = fixture.editor.inputWindow.document;
    await fixture.run(_workspace);
    expect(find.textContaining('请先保存工作区文件中的现有更改'), findsWidgets);
    expect(fixture.editor.inputWindow.document, same(doc));
    expect(doc.resync().content, draft);
    expect(fixture.config.readAsStringSync(), source);
  });
}

class _Fixture {
  _Fixture(this.tester) {
    first = Directory(p.join(directory.path, 'left', 'same'))
      ..createSync(recursive: true);
    second = Directory(p.join(directory.path, 'right', 'same'))
      ..createSync(recursive: true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      directory.deleteSync(recursive: true);
    });
  }

  final WidgetTester tester;
  final directory = Directory.systemTemp.createTempSync('alula-cfg04-');
  late final Directory first, second;
  late CommandService commands;

  File get config => File(p.join(directory.path, 'multi.code-workspace'));
  File get userSettings => File(p.join(directory.path, 'settings.json'));
  File settings(Directory root) =>
      File(p.join(root.path, '.vscode', 'settings.json'));
  RustTextInputField get editor =>
      tester.widget<RustTextInputField>(find.byType(RustTextInputField).last);
  Finder get pickerInput => find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
  Finder pickerRoot(Directory root) => find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.text(p.relative(root.path, from: directory.path)),
      );

  Future<void> mount({
    String? startup,
    String? initialFile,
    String mode = 'off',
  }) async {
    final session = SessionStore(path: p.join(directory.path, 'session.json'));
    session.save({
      'v': 1,
      'focused': 'editor',
      'workbench.editor.useModal': mode,
      'groups': [
        if (initialFile != null)
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': initialFile},
            ],
          },
      ],
    });
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: startup,
        useDesktopStartupEditor: true,
        sessionStore: session,
        layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(directory.path, 'keys.json')),
        recentHistoryPath: p.join(directory.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> run(String command) async {
    await commands.execute(command);
    await tester.pumpAndSettle();
  }

  Future<void> edit(String contents) async {
    tester.testTextInput.enterText(contents);
    await tester.pumpAndSettle();
  }

  Future<void> pickRoot(Directory root) async {
    final command = commands.execute(_folder);
    await tester.pumpAndSettle();
    await tester.tap(pickerRoot(root));
    await tester.pumpAndSettle();
    await command;
  }
}
