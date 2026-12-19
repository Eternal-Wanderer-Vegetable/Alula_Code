import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybinding_editing.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/keybindings_table.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = (jsonDecode(
          File('test/fixtures/parity-cfg-11-keybinding-row-edits.json')
              .readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  for (final row in fixture) {
    test('parity-cfg-11: ${row['name']}', () {
      final edit = KeybindingEdit(
        kind: KeybindingEditKind.values.byName(row['kind'] as String),
        command: row['command'] as String,
        oldKey: row['oldKey'] as String?,
        oldWhen: row['oldWhen'] as String?,
        userIndex: row['userIndex'] as int?,
        newKey: row['newKey'] as String?,
        newWhen: row['newWhen'] as String?,
      );
      final edited = edit.apply(jsonEncode(row['source']));
      expect(decodeJsonc(edited!), row['expected']);
    });
  }

  test('parity-cfg-11: exact rule selection preserves comments and UTF-16', () {
    const text = '\uFEFF[\r\n'
        '  {"key":"F8","command":"fixture.a","args":"😀"}, // keep first\r\n'
        '  {"key":"F9","command":"fixture.a","args":"另一个","when":"flag"},\r\n'
        '  // preserve trailing comment\r\n]\r\n';
    const condition = KeybindingEdit(
      kind: KeybindingEditKind.condition,
      command: 'fixture.a',
      oldKey: 'f9',
      oldWhen: 'flag',
      userIndex: 1,
      newWhen: 'otherFlag',
    );
    final edited = condition.apply(text)!;
    expect(edited, text.replaceFirst('"flag"', '"otherFlag"'));
    expect(() => condition.apply(edited), throwsFormatException);
    expect(() => condition.apply(text.replaceFirst('"F9"', '"F10"')),
        throwsFormatException);
    const remove = KeybindingEdit(
      kind: KeybindingEditKind.remove,
      command: 'fixture.a',
      oldKey: 'f9',
      oldWhen: 'otherFlag',
      userIndex: 1,
    );
    final remaining = remove.apply(edited)!;
    expect(remaining, contains(' // keep first\r\n'));
    expect(remaining, contains('// preserve trailing comment\r\n]\r\n'));
    expect(remaining.startsWith('\uFEFF['), isTrue);
    expect(decodeJsonc(remaining), [
      {'key': 'F8', 'command': 'fixture.a', 'args': '😀'},
    ]);
    expect(() => remove.apply('[{"key":}]'), throwsFormatException);
  });

  test('parity-cfg-11: displayed physical rules retain the editable key code',
      () {
    final keys = KeybindingSet.load(
      platform: TargetPlatform.windows,
      userJson: '[{"key":"ctrl+[KeyY] f9","command":"fixture.edit"}]',
    );
    final row = keys.bindings
        .singleWhere((row) => row.binding.commandId == 'fixture.edit');
    expect(keys.editTarget('fixture.edit', row.label, null, true),
        (key: 'ctrl+[KeyY] f9', userIndex: 0));
  });

  setUp(mockNativeDragDrop);
  testWidgets('parity-cfg-11: row edits save, reload, dispatch and recover',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-cfg11-edits-');
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    Directory(p.join(workspace.path, 'other')).createSync();
    File(p.join(workspace.path, 'test.txt')).writeAsStringSync('Focus fixture');
    const note = '  // Preserve this 😀 comment\r\n';
    final keys = File(p.join(temp.path, 'keybindings.json'))
      ..writeAsStringSync('\uFEFF[\r\n$note'
          '  {"key":"f8","command":"fixture.other","args":true},\r\n]\r\n');
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: keys.path),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });
    await tester.pumpAndSettle();
    const custom = 'fixture.edit';
    final calls = <String>[];
    for (final id in [custom, togglePanelCommandId]) {
      commands.register(Command(
        id: id,
        title: id,
        category: '',
        run: () async => calls.add(id),
      ));
    }
    await tester.tap(find.text('test.txt').first);
    await tester.pumpAndSettle();
    final editor = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .focusNode!;
    editor.requestFocus();
    await tester.pumpAndSettle();

    var opened = Future<void>.value();
    final search = find.byKey(const ValueKey('keybindings-table-search'));
    final error = find.byKey(const ValueKey('keybinding-edit-error'));
    final navigation =
        find.byKey(const ValueKey('keybindings-table-navigation'));
    final define = find.byKey(const ValueKey('define-keybinding-capture'));
    Finder row(String command, String? displayedKey) =>
        find.byWidgetPredicate((widget) {
          final key = widget.key;
          return widget is Semantics &&
              key is ValueKey<KeybindingTableRow> &&
              key.value.command == command &&
              key.value.keybinding == displayedKey;
        });
    Future<void> press(LogicalKeyboardKey key, {bool ctrl = false}) async {
      if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    Future<void> query(String command) async {
      await tester.enterText(search, '@command:$command');
      await tester.pumpAndSettle();
    }

    Future<void> showTable(String command) async {
      opened = commands.execute(keybindingsTableCommandId).then((_) {});
      await tester.pumpAndSettle();
      await query(command);
    }

    Future<void> closeTable() async {
      await press(LogicalKeyboardKey.escape);
      await opened;
      expect(search, findsNothing);
    }

    Future<void> menu(Finder row, String option) async {
      await tester.tap(row, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
    }

    Future<void> reload() async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 320)));
      await tester.pumpAndSettle();
    }

    List<Map<String, dynamic>> entries(String id) =>
        (decodeJsonc(keys.readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
            .where((item) => item['command'] == id)
            .toList();
    Future<void> save(LogicalKeyboardKey key) async {
      await press(key);
      await press(LogicalKeyboardKey.enter);
      await reload();
    }

    await showTable(custom);
    final untouched = keys.readAsBytesSync();
    await menu(row(custom, null), '定义快捷键');
    await press(LogicalKeyboardKey.f8);
    expect(find.byKey(const ValueKey('recorded-keybinding-conflicts')),
        findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.escape);
    expect(define, findsNothing);
    expect(tester.widget<Focus>(navigation).focusNode!.hasPrimaryFocus, isTrue);
    expect(keys.readAsBytesSync(), untouched);

    await menu(row(custom, null), '定义快捷键');
    await save(LogicalKeyboardKey.f9);
    expect(row(custom, 'F9'), findsOneWidget);
    await menu(row(custom, 'F9'), '添加快捷键');
    await save(LogicalKeyboardKey.f10);
    expect(entries(custom).map((row) => row['key']), ['f9', 'f10']);
    await menu(row(custom, 'F10'), '更改快捷键');
    await save(LogicalKeyboardKey.f7);
    expect(entries(custom).map((row) => row['key']), ['f9', 'f7']);
    expect(tester.widget<Semantics>(row(custom, 'F7')).properties.selected,
        isTrue);
    await menu(row(custom, 'F7'), '编辑 When 条件');
    final condition = find.byKey(const ValueKey('keybinding-when-input'));
    await tester.enterText(condition, 'editorTextFocus &&');
    await tester.tap(find.text('保存条件'));
    await tester.pumpAndSettle();
    expect(condition, findsOneWidget);
    expect(entries(custom).last['when'], isNull);
    await tester.enterText(condition, 'editorTextFocus');
    await tester.tap(find.text('保存条件'));
    await tester.pumpAndSettle();
    await reload();
    expect(entries(custom).last['when'], 'editorTextFocus');
    await closeTable();
    editor.requestFocus();
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.f7);
    expect(calls, [custom]);
    await tester.tap(find.text('other').first);
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.f7);
    expect(calls, [custom]);

    await showTable(custom);
    await menu(row(custom, 'F7'), '移除快捷键');
    await reload();
    expect(row(custom, 'F7'), findsNothing);
    expect(entries(custom).map((row) => row['key']), ['f9']);
    await query(togglePanelCommandId);
    await menu(row(togglePanelCommandId, 'Ctrl+J'), '更改快捷键');
    await save(LogicalKeyboardKey.f10);
    expect(entries('-$togglePanelCommandId').single['key'], 'ctrl+j');
    expect(row(togglePanelCommandId, 'Ctrl+J'), findsNothing);
    await closeTable();
    editor.requestFocus();
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.keyJ, ctrl: true);
    expect(calls, [custom]);
    await press(LogicalKeyboardKey.f10);
    expect(calls, [custom, togglePanelCommandId]);

    await showTable(togglePanelCommandId);
    await menu(row(togglePanelCommandId, 'F10'), '重置快捷键');
    await reload();
    expect(row(togglePanelCommandId, 'Ctrl+J'), findsOneWidget);
    expect(entries('-$togglePanelCommandId'), isEmpty);
    await menu(row(togglePanelCommandId, 'Ctrl+J'), '移除快捷键');
    await reload();
    expect(row(togglePanelCommandId, null), findsOneWidget);
    await menu(row(togglePanelCommandId, null), '重置快捷键');
    await reload();
    expect(row(togglePanelCommandId, 'Ctrl+J'), findsOneWidget);

    await query(custom);
    await menu(row(custom, 'F9'), '更改快捷键');
    await press(LogicalKeyboardKey.f7);
    keys.writeAsStringSync('// 外部变更\r\n', mode: FileMode.append);
    final external = keys.readAsBytesSync();
    await press(LogicalKeyboardKey.enter);
    await reload();
    expect(tester.widget<Text>(error).data, contains('键位文件已被修改'));
    expect(keys.readAsBytesSync(), external);
    expect(tester.widget<Focus>(navigation).focusNode!.hasPrimaryFocus, isTrue);

    await menu(row(custom, 'F9'), '更改快捷键');
    await press(LogicalKeyboardKey.f7);
    final backup = keys.renameSync('${keys.path}.backup');
    Directory(keys.path).createSync();
    await press(LogicalKeyboardKey.enter);
    expect(tester.widget<Text>(error).data, contains('无法写入键位文件'));
    expect(backup.readAsBytesSync(), external);
    Directory(keys.path).deleteSync();
    backup.renameSync(keys.path);
    await reload();
    await menu(row(custom, 'F9'), '更改快捷键');
    await save(LogicalKeyboardKey.f7);
    expect(error, findsNothing);
    expect(entries(custom).single['key'], 'f7');
    expect(keys.readAsStringSync(), contains(note));
    expect(keys.readAsStringSync(), endsWith('// 外部变更\r\n'));
    expect(keys.readAsBytesSync().take(3), [0xef, 0xbb, 0xbf]);
    await closeTable();
    await showTable(custom);
    expect(row(custom, 'F7'), findsOneWidget);
    await closeTable();

    final openJson =
        commands.execute('workbench.action.openGlobalKeybindingsFile');
    await reload();
    await openJson;
    final jsonEditor = find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText));
    final before = tester.state<EditableTextState>(jsonEditor);
    final reference = before.currentTextEditingValue.text.indexOf('// 外部变更');
    expect(reference, greaterThan(0));
    before.userUpdateTextEditingValue(
      before.currentTextEditingValue
          .copyWith(selection: TextSelection.collapsed(offset: reference)),
      SelectionChangedCause.keyboard,
    );
    await tester.pumpAndSettle();
    await showTable(custom);
    await menu(row(custom, 'F7'), '更改快捷键');
    await save(LogicalKeyboardKey.f10);
    await closeTable();
    final after =
        tester.state<EditableTextState>(jsonEditor).currentTextEditingValue;
    expect(after.text.indexOf('// 外部变更'), reference + 1);
    expect(after.selection.baseOffset, reference + 1);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
