import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _control(String key) => _key('settings-control-$key');
Finder _validation(String key) => _key('settings-validation-$key');

void main() {
  late Directory fixture;
  File file(String name) => File(p.join(fixture.path, name));

  void write(String name, String content) {
    file(name)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  Map<String, dynamic> readSettings(String name) =>
      jsonDecode(maskJsonc(file(name).readAsStringSync()))
          as Map<String, dynamic>;

  Future<void> open(WidgetTester tester, {String? workspace}) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: WorkbenchPage(
        autoFolder: workspace == null ? null : file(workspace).path,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: SessionStore(path: file('session.json').path),
        keybindingsStore: KeybindingsStore(path: file('keybindings.json').path),
        recentHistoryPath: file('recent.json').path,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byMaterialTooltip('Manage'));
    await tester.pumpAndSettle();
    await tester.tap(_key('activity-bar-manage-settings'));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 550));
  }

  void setUpWindow(WidgetTester tester) {
    fixture = Directory.systemTemp.createTempSync('parity-cfg-02-controls-');
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await close(tester);
      fixture.deleteSync(recursive: true);
    });
  }

  void expectValue(
      WidgetTester tester, String key, Object? value, String source) {
    expect(tester.widget<Text>(_key('settings-value-$key')).data,
        '有效值 · ${jsonEncode(value)}');
    expect(
        tester.widget<Text>(_key('settings-source-$key')).data, '来源 · $source');
  }

  Future<void> changeText(WidgetTester tester, String key, String value) async {
    final field = _control(key);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, value);
    expect(tester.widget<TextField>(field).controller!.text, value);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
  }

  Future<void> chooseEnum(WidgetTester tester, String key, String value) async {
    await tester.tap(_control(key));
    await tester.pumpAndSettle();
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  testWidgets('parity-cfg-02 all four controls persist and reload user JSONC',
      (tester) async {
    setUpWindow(tester);
    const before = '{\r\n'
        '  // retained comment 🧪\r\n'
        '  "editor.fontSize": 16,\r\n'
        '  "editor.formatOnSave": false,\r\n'
        '  "editor.fontFamily": "Original Mono",\r\n'
        '  "files.autoSave": "off",\r\n'
        '}\r\n';
    write('settings.json', '\uFEFF$before');
    await open(tester);

    await tester.tap(_control('editor.formatOnSave'));
    await tester.pumpAndSettle();
    await changeText(tester, 'editor.fontFamily', 'Example Mono 🎨');
    await tester.enterText(_control('editor.fontSize'), '24.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await chooseEnum(tester, 'files.autoSave', 'afterDelay');

    void verify() {
      expectValue(tester, 'editor.formatOnSave', true, '用户');
      expectValue(tester, 'editor.fontFamily', 'Example Mono 🎨', '用户');
      expectValue(tester, 'editor.fontSize', 24.5, '用户');
      expectValue(tester, 'files.autoSave', 'afterDelay', '用户');
      expect(tester.widget<Checkbox>(_control('editor.formatOnSave')).value,
          isTrue);
      expect(
          tester
              .widget<TextField>(_control('editor.fontFamily'))
              .controller!
              .text,
          'Example Mono 🎨');
      expect(
          tester
              .widget<TextField>(_control('editor.fontSize'))
              .controller!
              .text,
          '24.5');
    }

    verify();
    final after = before
        .replaceFirst('16', '24.5')
        .replaceFirst('false', 'true')
        .replaceFirst('Original Mono', 'Example Mono 🎨')
        .replaceFirst('"off"', '"afterDelay"');
    expect(
        file('settings.json').readAsBytesSync(), utf8.encode('\uFEFF$after'));
    await close(tester);
    await open(tester);
    verify();

    // In User settings, choosing the registered default removes the override.
    await chooseEnum(tester, 'files.autoSave', 'off');
    expectValue(tester, 'files.autoSave', 'off', '默认');
    expect(readSettings('settings.json'), isNot(contains('files.autoSave')));
  });

  testWidgets('parity-cfg-02 validates input and isolates same-named roots',
      (tester) async {
    setUpWindow(tester);
    const left = 'left/same/.vscode/settings.json';
    const right = 'right/same/.vscode/settings.json';
    const workspace = 'test.code-workspace';
    const leftBefore =
        '{\n  "editor.fontSize": 22,\n  "files.autoSave": "typo"\n}';
    const rightBefore = '{"editor.fontSize":26,"files.autoSave":"off"}';
    const workspaceBefore = '{\n'
        '  "folders": [{"path":"left/same"},{"path":"right/same"}],\n'
        '  "settings": {"editor.fontSize":19}\n'
        '}\n';
    write(left, leftBefore);
    write(right, rightBefore);
    write(workspace, workspaceBefore);
    write('settings.json', '{"editor.fontSize":16}');
    await open(tester, workspace: workspace);

    Future<void> root(String side) async {
      await tester.tap(_key('settings-target-folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('same · ${p.join(side, 'same')}'));
      await tester.pumpAndSettle();
    }

    await root('left');
    await tester.tap(_key('settings-value-editor.fontSize'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextField>(_control('editor.fontSize'))
            .focusNode!
            .hasFocus,
        isTrue);
    await changeText(tester, 'editor.fontSize', '101');
    expect(tester.widget<Text>(_validation('editor.fontSize')).data,
        contains('100'));
    expect(
        tester
            .widget<TextField>(_control('editor.fontSize'))
            .focusNode!
            .hasFocus,
        isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expectValue(tester, 'editor.fontSize', 22, '文件夹');
    expect(file(left).readAsStringSync(), leftBefore);
    expect(file(right).readAsStringSync(), rightBefore);

    final dropdown = _control('files.autoSave');
    expect(tester.widget<Text>(_validation('files.autoSave')).data,
        contains('afterDelay'));
    expect(tester.widget<DropdownButton<int>>(dropdown).value, isNull);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    expect(find.text('typo'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<int>>(dropdown).focusNode!.hasFocus,
        isTrue);
    expect(file(left).readAsStringSync(), leftBefore);

    await changeText(tester, 'editor.fontSize', '30');
    expectValue(tester, 'editor.fontSize', 30, '文件夹');
    expect(_validation('editor.fontSize'), findsNothing);
    await chooseEnum(tester, 'files.autoSave', 'onFocusChange');
    expectValue(tester, 'files.autoSave', 'onFocusChange', '文件夹');
    expect(readSettings(left), {
      'editor.fontSize': 30,
      'files.autoSave': 'onFocusChange',
    });
    expect(file(right).readAsStringSync(), rightBefore);
    expect(file(workspace).readAsStringSync(), workspaceBefore);

    await root('right');
    expectValue(tester, 'editor.fontSize', 26, '文件夹');
    await changeText(tester, 'editor.fontSize', '27');
    expect(readSettings(right)['editor.fontSize'], 27);
    expect(readSettings(left)['editor.fontSize'], 30);

    await tester.tap(_key('settings-target-workspace'));
    await tester.pumpAndSettle();
    expectValue(tester, 'editor.fontSize', 19, '工作区');
    await changeText(tester, 'editor.fontSize', '21');
    expectValue(tester, 'editor.fontSize', 21, '工作区');
    expect(file(workspace).readAsStringSync(),
        workspaceBefore.replaceFirst('19', '21'));
    expect(readSettings('settings.json')['editor.fontSize'], 16);

    await close(tester);
    await open(tester, workspace: workspace);
    await root('left');
    expectValue(tester, 'editor.fontSize', 30, '文件夹');
    expectValue(tester, 'files.autoSave', 'onFocusChange', '文件夹');
    await root('right');
    expectValue(tester, 'editor.fontSize', 27, '文件夹');
  });

  testWidgets('parity-cfg-02 surfaces a JSONC write refusal in the edited row',
      (tester) async {
    setUpWindow(tester);
    const invalid = '{"editor.fontSize": 16,';
    write('settings.json', invalid);
    await open(tester);
    expect(find.byType(SettingsEditor), findsOneWidget);
    await changeText(tester, 'editor.fontSize', '24');
    expect(_validation('editor.fontSize'), findsOneWidget);
    expect(
        tester
            .widget<TextField>(_control('editor.fontSize'))
            .focusNode!
            .hasFocus,
        isTrue);
    expect(file('settings.json').readAsStringSync(), invalid);
  });
}
