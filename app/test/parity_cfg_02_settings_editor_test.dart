import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_editor.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  late Directory temp;
  String path(String relative) => p.join(temp.path, relative);

  void write(String file, Object json) {
    final output = File(path(file));
    output.parent.createSync(recursive: true);
    output.writeAsStringSync(jsonEncode(json));
  }

  Future<void> launch(WidgetTester tester, {String? workspace}) async {
    temp = Directory.systemTemp.createTempSync('parity-cfg-02-');
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      temp.deleteSync(recursive: true);
    });
    if (workspace != null) {
      write('left/same/.vscode/settings.json', {'editor.fontSize': 22});
      write('settings.json', {'editor.fontSize': 16});
    }
    if (workspace == 'test.code-workspace') {
      write('right/same/.vscode/settings.json', {'editor.fontSize': 26});
      write('test.code-workspace', {
        'folders': [
          {'path': 'left/same'},
          {'path': 'right/same'}
        ],
        'settings': {'editor.fontSize': 19, 'editor.fontFamily': 'Example'},
      });
    }
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: WorkbenchPage(
        autoFolder: workspace == null ? null : path(workspace),
        layoutStore: LayoutStore(path: path('layout.json')),
        sessionStore: SessionStore(path: path('session.json')),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
        recentHistoryPath: path('recent.json'),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key,
      {LogicalKeyboardKey? withKey}) async {
    if (withKey != null) await tester.sendKeyDownEvent(withKey);
    await tester.sendKeyEvent(key);
    if (withKey != null) await tester.sendKeyUpEvent(withKey);
    await tester.pumpAndSettle();
  }

  void expectSetting(
      WidgetTester tester, String key, Object value, String source) {
    expect(tester.widget<Text>(_key('settings-value-$key')).data,
        '有效值 · ${jsonEncode(value)}');
    expect(
        tester.widget<Text>(_key('settings-source-$key')).data, '来源 · $source');
  }

  testWidgets('parity-cfg-02 Manage opens Commonly Used in an empty window',
      (tester) async {
    await launch(tester);
    await tester.tap(find.byMaterialTooltip('Manage'));
    await tester.pumpAndSettle();
    await tester.tap(_key('activity-bar-manage-settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsEditor), findsOneWidget);
    expect(_key('settings-category-common'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_key('settings-target-user')).selected,
        isTrue);
    expect(_key('settings-target-workspace'), findsNothing);
    expect(_key('settings-target-folder'), findsNothing);
    expectSetting(tester, 'editor.fontSize', 14, '默认');
    expect(File(path('settings.json')).existsSync(), isFalse);
  });

  testWidgets('parity-cfg-02 Ctrl+Comma opens direct-folder workspace settings',
      (tester) async {
    await launch(tester, workspace: 'left/same');
    await press(tester, LogicalKeyboardKey.comma,
        withKey: defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft);
    expect(_key('settings-target-folder'), findsNothing);
    expectSetting(tester, 'editor.fontSize', 16, '用户');
    await tester.tap(_key('settings-target-workspace'));
    await tester.pumpAndSettle();
    expectSetting(tester, 'editor.fontSize', 22, '工作区');
    await tester.tap(_key('settings-category-editor'));
    await tester.pumpAndSettle();
    await tester.tap(_key('settings-category-font'));
    await tester.pumpAndSettle();
    expectSetting(tester, 'editor.fontSize', 22, '工作区');
    await tester.tap(_key('settings-target-user'));
    await tester.pumpAndSettle();
    expectSetting(tester, 'editor.fontSize', 16, '用户');
    expect(_key('settings-row-files.autoSave'), findsNothing);
  });

  testWidgets(
      'parity-cfg-02 keyboard keeps selection when changing duplicate roots',
      (tester) async {
    await launch(tester, workspace: 'test.code-workspace');
    await press(tester, LogicalKeyboardKey.f1);
    final palette = _key('quick-input');
    await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '打开设置 (UI)');
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(SettingsEditor), findsOneWidget);
    expectSetting(tester, 'editor.fontSize', 16, '用户');

    await press(tester, LogicalKeyboardKey.tab); // User
    await press(tester, LogicalKeyboardKey.tab); // Workspace
    await press(tester, LogicalKeyboardKey.enter);
    expectSetting(tester, 'editor.fontSize', 19, '工作区');
    await press(tester, LogicalKeyboardKey.tab); // Folder
    await press(tester, LogicalKeyboardKey.tab); // Commonly Used
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Settings category common');
    await press(tester, LogicalKeyboardKey.arrowDown); // Text Editor
    await press(tester, LogicalKeyboardKey.arrowRight); // Expand Text Editor
    for (var index = 0; index < 3; index++) {
      await press(tester, LogicalKeyboardKey.arrowDown); // Cursor, Find, Font
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Settings category font');
    expectSetting(tester, 'editor.fontSize', 19, '工作区');
    await press(tester, LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Settings list');
    await press(tester, LogicalKeyboardKey.arrowDown); // First setting
    await press(tester, LogicalKeyboardKey.tab,
        withKey: LogicalKeyboardKey.shiftLeft);
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Settings category font');
    await press(tester, LogicalKeyboardKey.tab,
        withKey: LogicalKeyboardKey.shiftLeft);
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Settings folder target');
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('same · ${p.join('left', 'same')}'), findsOneWidget);
    expect(find.text('same · ${p.join('right', 'same')}'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expectSetting(tester, 'editor.fontSize', 22, '文件夹');
    expectSetting(tester, 'editor.fontFamily', 'Example', '工作区');

    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expectSetting(tester, 'editor.fontSize', 26, '文件夹');
    await press(tester, LogicalKeyboardKey.tab,
        withKey: LogicalKeyboardKey.shiftLeft);
    await press(tester, LogicalKeyboardKey.enter);
    expectSetting(tester, 'editor.fontSize', 19, '工作区');

    // Pointer changes the same scope without resetting the Font category.
    await tester.tap(_key('settings-target-folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('same · ${p.join('left', 'same')}'));
    await tester.pumpAndSettle();
    expectSetting(tester, 'editor.fontSize', 22, '文件夹');
    expect(find.text('文件夹 · same · ${p.join('left', 'same')}'), findsOneWidget);
  });
}
