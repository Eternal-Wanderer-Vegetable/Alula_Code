import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/modal_editor.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  late Directory temp;
  const workspace = 'settings-test.code-workspace';
  const left = 'left/same/.vscode/settings.json';
  const right = 'right/same/.vscode/settings.json';
  const workspaceBefore = '{\r\n'
      '  "folders": [{"path":"left/same"},{"path":"right/same"}],\r\n'
      '  "settings": {\r\n'
      '    // workspace note 🧭\r\n'
      '    "files.associations": {"*.alpha":"plaintext"},\r\n'
      '    "editor.rulers": [{"column":80,"color":"#ffffff"}],\r\n'
      '    "editor.tabSize": 7,\r\n'
      '  },\r\n'
      '}\r\n';
  const leftBefore = '{\r\n'
      '  // folder note 🧭\r\n'
      '  "files.watcherInclude": ["seed/**"],\r\n'
      '  "editor.rulers": [96],\r\n'
      '  "editor.tabSize": 8,\r\n'
      '}\r\n';
  const rightBefore =
      '{"files.watcherInclude":["other/**"],"editor.rulers":[132]}';
  const userBefore =
      '{"files.watcherInclude":["user/**"],"editor.rulers":[72]}';
  File file(String relative) => File(p.join(temp.path, relative));

  void write(String relative, String text) {
    file(relative)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  Map<String, Object?> read(String relative) =>
      jsonDecode(maskJsonc(file(relative).readAsStringSync()))
          as Map<String, Object?>;

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(_key(key));
    await tester.pumpAndSettle();
  }

  Future<void> launch(WidgetTester tester,
      {String modal = 'some', String userSettings = userBefore}) async {
    temp = Directory.systemTemp.createTempSync('parity-cfg-02-complex-');
    write(
        'session.json',
        jsonEncode({
          'version': 1,
          'workbench.editor.useModal': modal,
        }));
    write('settings.json', userSettings);
    write(left, '\uFEFF$leftBefore');
    write(right, rightBefore);
    write(workspace, '\uFEFF$workspaceBefore');
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      temp.deleteSync(recursive: true);
    });
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: file(workspace).path,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: SessionStore(path: file('session.json').path),
        keybindingsStore: KeybindingsStore(path: file('keybindings.json').path),
        recentHistoryPath: file('recent.json').path,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byMaterialTooltip('Manage'));
    await tester.pumpAndSettle();
    await tap(tester, 'activity-bar-manage-settings');
  }

  Future<void> root(WidgetTester tester) async {
    await tap(tester, 'settings-target-folder');
    await tap(tester, 'settings-root-${p.join(temp.path, 'left', 'same')}');
  }

  Future<void> showRow(WidgetTester tester, String key) async {
    final list = find.byWidgetPredicate(
        (widget) => widget is ListView && widget.itemExtentBuilder != null);
    await tester.scrollUntilVisible(_key('settings-row-$key'), 110,
        maxScrolls: 160,
        scrollable:
            find.descendant(of: list, matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, {String? name, String? value}) async {
    if (name != null) await tester.enterText(_key('settings-entry-name'), name);
    if (value != null) {
      await tester.enterText(_key('settings-entry-value'), value);
    }
    await tap(tester, 'settings-entry-apply');
  }

  void expectSelected(WidgetTester tester, String key) {
    final row = _key('settings-row-$key');
    final selected = find.ancestor(
        of: row,
        matching: find.byWidgetPredicate((widget) =>
            widget is Semantics && widget.properties.selected == true));
    expect(selected, findsOneWidget);
    expect(row.hitTestable(), findsOneWidget);
  }

  testWidgets('parity-cfg-02-list writes each edit to one folder JSONC',
      (tester) async {
    await launch(tester);
    await root(tester);
    await tap(tester, 'settings-category-editor');
    await tap(tester, 'settings-category-files');
    const setting = 'files.watcherInclude';
    await showRow(tester, setting);

    void check(String encoded) {
      expect(read(left)[setting], jsonDecode(encoded));
      expect(
          file(left).readAsBytesSync(),
          utf8.encode(
              '\uFEFF${leftBefore.replaceFirst('["seed/**"]', encoded)}'));
      expect(file(right).readAsStringSync(), rightBefore);
      expect(file('settings.json').readAsStringSync(), userBefore);
    }

    await tap(tester, 'settings-add-$setting');
    await enter(tester, value: 'extra/🎨/**');
    check('["seed/**","extra/🎨/**"]');
    await tap(tester, 'settings-edit-$setting-0');
    await enter(tester, value: 'replaced/**');
    check('["replaced/**","extra/🎨/**"]');
    await tap(tester, 'settings-remove-$setting-1');
    check('["replaced/**"]');
  });

  testWidgets('parity-cfg-02-object edits the workspace settings object',
      (tester) async {
    await launch(tester);
    await tap(tester, 'settings-target-workspace');
    await tap(tester, 'settings-category-editor');
    await tap(tester, 'settings-category-files');
    const setting = 'files.associations';
    await showRow(tester, setting);
    final original = file(workspace).readAsBytesSync();

    void check(String encoded) {
      expect(
          (read(workspace)['settings'] as Map)[setting], jsonDecode(encoded));
      expect(
          file(workspace).readAsBytesSync(),
          utf8.encode(
              '\uFEFF${workspaceBefore.replaceFirst('{"*.alpha":"plaintext"}', encoded)}'));
      expect(file(left).readAsBytesSync(), utf8.encode('\uFEFF$leftBefore'));
    }

    await tap(tester, 'settings-add-$setting');
    await enter(tester, name: '*.alpha', value: 'dart');
    expect(_key('settings-entry-error'), findsOneWidget);
    expect(file(workspace).readAsBytesSync(), original);
    await enter(tester, name: '*.beta');
    check('{"*.alpha":"plaintext","*.beta":"dart"}');
    await tap(tester, 'settings-edit-$setting-*.alpha');
    await enter(tester, name: '*.renamed', value: 'jsonc');
    check('{"*.beta":"dart","*.renamed":"jsonc"}');
    await tap(tester, 'settings-remove-$setting-*.beta');
    check('{"*.renamed":"jsonc"}');
  });

  testWidgets(
      'parity-cfg-02-complex modal reveals one folder and returns to the row',
      (tester) async {
    await launch(tester);
    await root(tester);
    await tap(tester, 'settings-category-editor');
    const setting = 'editor.rulers';
    await showRow(tester, setting);
    await tap(tester, 'settings-json-$setting');
    expect(find.byType(ModalEditorDialog), findsOneWidget);
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    expect(editor.inputWindow.text, contains('"editor.rulers": [96]'));
    expect(editor.inputWindow.initialValue.selection.extentOffset,
        editor.inputWindow.text.indexOf('[96]') + 1);

    // Insert inside the array and save through the real editor.
    tester.testTextInput
        .enterText(editor.inputWindow.text.replaceFirst('[96]', '[96, 108]'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(file(left).readAsBytesSync(),
        utf8.encode('\uFEFF${leftBefore.replaceFirst('[96]', '[96, 108]')}'));
    expect(file(right).readAsStringSync(), rightBefore);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ModalEditorDialog), findsNothing);
    expectSelected(tester, setting);
  });

  testWidgets(
      'parity-cfg-02-complex workspace tab reveals the settings section',
      (tester) async {
    await launch(tester, modal: 'off');
    await tap(tester, 'settings-target-workspace');
    await tap(tester, 'settings-category-editor');
    const setting = 'editor.rulers';
    await showRow(tester, setting);
    final before = file(workspace).readAsBytesSync();
    await tap(tester, 'settings-json-$setting');
    expect(find.byType(ModalEditorDialog), findsNothing);
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    expect(editor.inputWindow.text, contains('"editor.rulers": [{"column":80'));
    expect(editor.inputWindow.initialValue.selection.extentOffset,
        editor.inputWindow.text.indexOf('[{"column":80') + 1);

    await tester.tap(find.text(settingsEditorName).first);
    await tester.pumpAndSettle();
    expectSelected(tester, setting);
    expect(
        tester.widget<ChoiceChip>(_key('settings-target-workspace')).selected,
        isTrue);
    expect(file(workspace).readAsBytesSync(), before);
  });

  testWidgets('parity-cfg-02-list validates the item enum before committing',
      (tester) async {
    await launch(tester);
    await tap(tester, 'settings-category-editor');
    await tap(tester, 'settings-category-files');
    const setting = 'files.candidateGuessEncodings';
    await showRow(tester, setting);
    await tap(tester, 'settings-add-$setting');
    await tap(tester, 'settings-entry-apply');
    expect(_key('settings-entry-error'), findsOneWidget);
    expect(file('settings.json').readAsStringSync(), userBefore);

    await tap(tester, 'settings-entry-choice');
    await tester.tap(find.text('"utf8"').last);
    await tester.pumpAndSettle();
    await tap(tester, 'settings-entry-apply');
    expect(read('settings.json')[setting], ['utf8']);
  });

  testWidgets('parity-cfg-02-complex a missing property stays in the draft',
      (tester) async {
    const original = '{\r\n  // Keep the adjacent setting 🧭\r\n'
        '  "editor.tabSize": 6,\r\n}\r\n';
    await launch(tester, userSettings: '\uFEFF$original');
    await tap(tester, 'settings-category-editor');
    const setting = 'editor.rulers';
    await showRow(tester, setting);
    await tap(tester, 'settings-json-$setting');
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    final draft = editor.inputWindow.text;
    expect(draft, contains('"editor.rulers": []'));
    expect(draft, contains('// Keep the adjacent setting 🧭'));
    expect(editor.inputWindow.initialValue.selection.extentOffset,
        draft.indexOf('[]') + 1);
    expect(file('settings.json').readAsBytesSync(),
        utf8.encode('\uFEFF$original'));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, 'editor-close-cancel');
    expect(find.byType(ModalEditorDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tap(tester, 'editor-close-discard');
    expect(find.byType(ModalEditorDialog), findsNothing);
    expectSelected(tester, setting);
    expect(file('settings.json').readAsBytesSync(),
        utf8.encode('\uFEFF$original'));
  });
}
