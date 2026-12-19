import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/modal_editor.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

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
    await tester.tap(find.byMaterialTooltip('下一个匹配'));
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
        await tester.tap(find.byMaterialTooltip('移回编辑器标签'));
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
  testWidgets('parity-cfg-04-write updates an open workspace editor and disk',
      (tester) async {
    final fixture = _Fixture(tester);
    const source = '\uFEFF{\r\n'
        '  "folders": [{"path":"left/same"},{"path":"right/same"}],\r\n'
        '  "settings": {"[dart]": {"editor.tabSize": 2,}},\r\n'
        '  "tasks": {"settings": "😀"},\n'
        '  "launch": {}, // retain\r\n'
        '}\r\n';
    fixture.config.writeAsBytesSync(utf8.encode(source));
    await fixture.mount(
        startup: fixture.config.path, initialFile: fixture.config.path);
    await fixture.run('workbench.action.splitEditorRight');
    await fixture.run(focusActiveEditorGroupCommandId);
    final original = fixture.editor.inputWindow.document;
    final before = original.resync().content;
    final emoji = before.indexOf('😀');
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: before,
      selection: TextSelection(baseOffset: emoji, extentOffset: emoji + 2),
    ));
    await tester.pumpAndSettle();

    await fixture.commands.execute(writeSettingsJsonCommandId,
        arguments: const SettingsJsonWrite(
          SettingsJsonScope.workspace,
          JsoncPropertyEdit.set(['[dart]', 'editor.tabSize'], 600),
        ));
    await tester.pumpAndSettle();
    final updated = source.replaceFirst('Size": 2', 'Size": 600');
    expect(fixture.config.readAsBytesSync(), utf8.encode(updated));
    final views =
        tester.widgetList<RustTextInputField>(find.byType(RustTextInputField));
    expect(views, hasLength(2));
    for (final view in views) {
      expect(view.inputWindow.document, same(original));
      expect(view.inputWindow.initialValue.text,
          before.replaceFirst('Size": 2', 'Size": 600'));
    }
    final selection = fixture.editor.inputWindow.initialValue.selection;
    expect(selection,
        TextSelection(baseOffset: emoji + 2, extentOffset: emoji + 4));
    expect(original.isDirty, isFalse);

    await fixture.run(focusActiveEditorGroupCommandId);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(original.resync().content, before);
    expect(original.isDirty, isTrue);
    expect(fixture.config.readAsBytesSync(), utf8.encode(updated));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(original.isDirty, isFalse);

    await fixture.commands.execute(writeSettingsJsonCommandId,
        arguments: const SettingsJsonWrite(
          SettingsJsonScope.workspace,
          JsoncPropertyEdit.remove(['[dart]', 'editor.tabSize']),
        ));
    await tester.pumpAndSettle();
    expect(fixture.config.readAsBytesSync(),
        utf8.encode(updated.replaceFirst('"editor.tabSize": 600,', '')));
    await fixture.run(_workspace);
    expect(fixture.editor.inputWindow.document, same(original));
    expect(original.resync().content,
        before.replaceFirst('"editor.tabSize": 2,', ''));
    expect(original.isDirty, isFalse);
  });

  testWidgets(
      'parity-cfg-04-write targets user and folder settings independently',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.userSettings.createSync();
    await fixture.mount(startup: fixture.first.path);
    await fixture.run(_user);
    final original = fixture.editor.inputWindow.document;

    const edit = JsoncPropertyEdit.set(['editor.tabSize'], 7);
    await fixture.commands.execute(writeSettingsJsonCommandId,
        arguments: const SettingsJsonWrite(SettingsJsonScope.user, edit));
    await tester.pumpAndSettle();
    const expected = '{\n  "editor.tabSize": 7\n}\n';
    expect(fixture.userSettings.readAsBytesSync(), utf8.encode(expected));
    expect(fixture.editor.inputWindow.document, same(original));
    expect(original.resync().content, expected);
    expect(original.isDirty, isFalse);

    await fixture.commands.execute(writeSettingsJsonCommandId,
        arguments: SettingsJsonWrite(SettingsJsonScope.folder, edit,
            folder: fixture.first.path));
    await tester.pumpAndSettle();
    expect(fixture.settings(fixture.first).readAsBytesSync(),
        utf8.encode(expected));
    expect(fixture.settings(fixture.second).existsSync(), isFalse);
  });

  testWidgets('parity-cfg-04-write preserves invalid bytes and dirty editors',
      (tester) async {
    final fixture = _Fixture(tester);
    const source = '\uFEFF{\r\n  "editor.tabSize": 4,\r\n  "😀": [1,,]\r\n}';
    fixture.userSettings.writeAsBytesSync(utf8.encode(source));
    await fixture.mount();
    await fixture.run(_user);
    final original = fixture.editor.inputWindow.document;
    final opened = original.resync().content;
    Future<void> write() async {
      await fixture.commands.execute(writeSettingsJsonCommandId,
          arguments: const SettingsJsonWrite(
            SettingsJsonScope.user,
            JsoncPropertyEdit.set(['editor.tabSize'], 3),
          ));
    }

    await expectLater(
        write(),
        throwsA(isA<FormatException>().having(
            (error) => error.message, 'position', contains('第 3 行，第 12 列'))));
    expect(fixture.userSettings.readAsBytesSync(), utf8.encode(source));
    expect(original.resync().content, opened);
    expect(original.isDirty, isFalse);

    const baseline = '{"editor.tabSize":4}\n';
    await fixture.edit(baseline);
    await fixture.run(saveFileCommandId);
    final saved = fixture.userSettings.readAsBytesSync();
    const draft = '{"editor.tabSize":9} // unsaved 😀';
    await fixture.edit(draft);
    await expectLater(
        write(),
        throwsA(isA<FormatException>()
            .having((error) => error.message, 'dirty', contains('现有更改'))));
    expect(fixture.userSettings.readAsBytesSync(), saved);
    expect(fixture.editor.inputWindow.document, same(original));
    expect(original.resync().content, draft);
    expect(original.isDirty, isTrue);

    const binaryComment =
        '\uFEFF{\r\n  // 😀\u0000\r\n  "editor.tabSize": 4\r\n}';
    fixture.userSettings.writeAsBytesSync(utf8.encode(binaryComment));
    await expectLater(
        write(),
        throwsA(isA<FormatException>().having(
            (error) => error.message, 'position', contains('第 2 行，第 8 列'))));
    expect(fixture.userSettings.readAsBytesSync(), utf8.encode(binaryComment));
    expect(original.resync().content, draft);
  });
  testWidgets(
      'parity-cfg-04-workbench applies settings keys and enum values without LSP',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount();
    await fixture.run(_user);

    Future<void> complete(String source, String label) async {
      final caret = source.indexOf('¦');
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: source.replaceFirst('¦', ''),
        selection: TextSelection.collapsed(offset: caret),
      ));
      await tester.pumpAndSettle();
      final pending = fixture.commands.execute('editor.completion');
      await tester.pumpAndSettle();
      final choice = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.text(label),
      );
      expect(choice, findsOneWidget);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      await pending;
    }

    await complete(
        '{\r\n  // 😀\r\n  "editor.wordW¦",\r\n}', 'editor.wordWrap');
    final doc = fixture.editor.inputWindow.document;
    expect(decodeJsonc(doc.resync().content), {'editor.wordWrap': 'off'});
    await complete('{\r\n  // 😀\r\n  "editor.wordWrap": "o¦",\r\n}', '"on"');
    expect(decodeJsonc(doc.resync().content), {'editor.wordWrap': 'on'});
    await fixture.run(saveFileCommandId);
    expect(decodeJsonc(fixture.userSettings.readAsStringSync()),
        {'editor.wordWrap': 'on'});
  });

  testWidgets(
      'parity-cfg-04-workbench updates settings diagnostics by version and range',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.config.writeAsStringSync('{"folders":[{"path":"left/same"}]}');
    await fixture.mount(startup: fixture.config.path);
    await fixture.run(_workspace);
    const text = '{\r\n'
        '  "folders": [{"path":"left/same"}],\r\n'
        '  "tasks": {"editor.tabSize":"wide"},\r\n'
        '  "settings": {/*😀*/"editor.tabSize":"wide",},\r\n'
        '}';
    await fixture.edit(text);
    final snapshot = fixture.editor.inputWindow.document.resync();
    final marker = fixture.editor.rangeDecorations
        .singleWhere((marker) => marker.underlineColor != null);
    expect(marker.documentVersion, snapshot.version);
    expect(marker.startUtf16, snapshot.content.lastIndexOf('"wide"'));
    expect(snapshot.content.substring(marker.startUtf16, marker.endUtf16),
        '"wide"');
    await fixture.run('workbench.actions.view.toggleProblems');
    expect(find.textContaining('类型错误，应为 number'), findsOneWidget);
    final corrected =
        snapshot.content.replaceRange(marker.startUtf16, marker.endUtf16, '4');
    await fixture.run(focusActiveEditorGroupCommandId);
    await fixture.edit(corrected);
    expect(
        fixture.editor.rangeDecorations.where((m) => m.underlineColor != null),
        isEmpty);
    expect(find.textContaining('类型错误，应为 number'), findsNothing);
  });

  testWidgets(
      'parity-cfg-04-modal folder settings support keyboard completion and diagnostics',
      (tester) async {
    final fixture = _Fixture(tester);
    fixture.config.writeAsStringSync(
        '{"folders":[{"path":"left/same"},{"path":"right/same"}]}');
    await fixture.mount(startup: fixture.config.path, mode: 'some');
    final pending = fixture.commands.execute(_folder);
    await tester.pumpAndSettle();
    await tester.tap(fixture.pickerRoot(fixture.first));
    await tester.pumpAndSettle();
    expect(find.byType(ModalEditorDialog), findsOneWidget);
    const text =
        '{"workbench.colorTheme":"Dark 2026","[markdown]":{"editor.wordWrap":"o"}}';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length - 3),
    ));
    await tester.pumpAndSettle();
    expect(find.text('设置诊断 (2)'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.tap(find.text('"on"'));
    await tester.pumpAndSettle();
    expect(fixture.editor.inputWindow.document.resync().content,
        text.replaceFirst('"o"', '"on"'));
    expect(find.text('设置诊断 (1)'), findsOneWidget);
    await tester.tap(find.byMaterialTooltip('移回编辑器标签'));
    await tester.pumpAndSettle();
    await pending;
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
      await tester.runAsync(() => deleteWatchedFixture(directory));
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
