import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_policy.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

Finder _key(String value) => find.byKey(ValueKey(value));

void main() => settingsRowActionsTests();

void settingsRowActionsTests({bool nativeClipboard = false}) {
  const size = 'editor.fontSize';
  late Directory fixture;
  File file(String path) => File(p.join(fixture.path, path));

  void write(String path, String contents) {
    file(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(contents);
  }

  void setUpFixture(WidgetTester tester) {
    fixture = Directory.systemTemp.createTempSync('parity-cfg-02-row-actions-');
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (!nativeClipboard) {
      String? clipboardText;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText = (call.arguments as Map)['text'] as String?;
        } else if (call.method == 'Clipboard.getData') {
          return <String, Object?>{'text': clipboardText};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      fixture.deleteSync(recursive: true);
    });
  }

  Future<void> launch(
    WidgetTester tester, {
    String? workspace,
    ConfigurationPolicyReader? policy,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace == null ? null : file(workspace).path,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: SessionStore(path: file('session.json').path),
        keybindingsStore: KeybindingsStore(path: file('keybindings.json').path),
        recentHistoryPath: file('recent.json').path,
        readConfigurationPolicy: policy ?? (_) => null,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byMaterialTooltip('Manage'));
    await tester.pumpAndSettle();
    await tester.tap(_key('activity-bar-manage-settings'));
    await tester.pumpAndSettle();
  }

  Future<void> menu(WidgetTester tester, String setting) async {
    final button = _key('settings-menu-$setting');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> invoke(WidgetTester tester, String action) async {
    await tester.tap(_key('settings-action-$action'));
    await tester.pumpAndSettle();
  }

  Future<String?> clipboard() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))
          ?.text
          ?.replaceAll('\r\n', '\n');

  void expectRow(
    WidgetTester tester,
    String setting, {
    required Object? value,
    required String source,
    required String status,
  }) {
    expect(tester.widget<Text>(_key('settings-value-$setting')).data,
        '有效值 · ${jsonEncode(value)}');
    expect(tester.widget<Text>(_key('settings-source-$setting')).data,
        '来源 · $source');
    expect(tester.widget<Text>(_key('settings-status-$setting')).data, status);
  }

  testWidgets('parity-cfg-02 row reset is local and restores inheritance',
      (tester) async {
    setUpFixture(tester);
    const workspace = 'fixture.code-workspace';
    const manifest = '{"folders":[{"path":"left"},{"path":"right"}]}';
    const user = '{"editor.fontSize":17}';
    const left = 'left/.vscode/settings.json';
    const right = 'right/.vscode/settings.json';
    const sibling = '{"editor.fontSize":31}';
    const prefix = '\uFEFF{\r\n  // 保留注释 🧪\r\n';
    const tail = '  "editor.formatOnSave": true,\r\n}\r\n';
    write('settings.json', user);
    write(workspace, manifest);
    write(left, '$prefix  "editor.fontSize": 22,\r\n$tail');
    write(right, sibling);
    await launch(tester, workspace: workspace);
    await tester.tap(_key('settings-target-folder'));
    await tester.pumpAndSettle();
    await tester.tap(_key('settings-root-${p.join(fixture.path, 'left')}'));
    await tester.pumpAndSettle();

    expectRow(tester, size, value: 22, source: '文件夹', status: '已修改');
    await menu(tester, size);
    await invoke(tester, 'copy-id');
    expect(await clipboard(), size);
    await menu(tester, size);
    await invoke(tester, 'copy-json');
    expect(await clipboard(), '"editor.fontSize": 22');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(_key('settings-action-reset'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('settings-action-reset'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Settings list');
    final row = find
        .ancestor(
          of: _key('settings-row-$size'),
          matching: find.byType(Semantics),
        )
        .first;
    expect(tester.widget<Semantics>(row).properties.selected, isTrue);

    await tester.tap(
      _key('settings-value-$size'),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await invoke(tester, 'reset');
    expectRow(tester, size, value: 17, source: '用户', status: '继承');
    expect(file(left).readAsBytesSync(), utf8.encode('$prefix  \r\n$tail'));
    expect(file('settings.json').readAsStringSync(), user);
    expect(file(right).readAsStringSync(), sibling);
    expect(file(workspace).readAsStringSync(), manifest);

    await menu(tester, size);
    await invoke(tester, 'copy-json');
    expect(await clipboard(), '"editor.fontSize": 14');
    await tester.tap(_key('settings-target-user'));
    await tester.pumpAndSettle();
    await menu(tester, size);
    await invoke(tester, 'reset');
    expectRow(tester, size, value: 14, source: '默认', status: '默认值');
    final after = file('settings.json').readAsBytesSync();
    await menu(tester, size);
    expect(tester.widget<PopupMenuItem>(_key('settings-action-reset')).enabled,
        isTrue);
    await invoke(tester, 'reset');
    expect(file('settings.json').readAsBytesSync(), after);
  });

  testWidgets('parity-cfg-02 row copies nested JSON and policy blocks reset',
      (tester) async {
    setUpFixture(tester);
    const setting = 'extensions.allowed';
    const original = '{"extensions.allowed":{"pub.local":false},'
        '"editor.fontFamily":"Terminal 🧪"}';
    write('settings.json', original);
    const managed = {
      'pub.allowed': ['1.0.0', '2.0.0']
    };
    await launch(
      tester,
      policy: (key) => key == setting
          ? (
              name: 'AllowedExtensions',
              location: 'fixture.json',
              value: managed
            )
          : null,
    );

    await menu(tester, 'editor.fontFamily');
    await invoke(tester, 'copy-json');
    expect(await clipboard(), '"editor.fontFamily": "Terminal 🧪"');
    await tester.tap(_key('settings-category-features'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('settings-category-extensions'));
    await tester.tap(_key('settings-category-extensions'));
    await tester.pumpAndSettle();
    expectRow(tester, setting, value: managed, source: '受管理策略', status: '已锁定');
    await menu(tester, setting);
    await invoke(tester, 'copy-json');
    expect(await clipboard(),
        '"extensions.allowed": {\n  "pub.allowed": [\n    "1.0.0",\n    "2.0.0"\n  ]\n}');
    await menu(tester, setting);
    expect(tester.widget<PopupMenuItem>(_key('settings-action-reset')).enabled,
        isTrue);
    await invoke(tester, 'reset');
    expect(
      find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining('AllowedExtensions')),
      findsOneWidget,
    );
    expect(file('settings.json').readAsStringSync(), original);
  });
}
