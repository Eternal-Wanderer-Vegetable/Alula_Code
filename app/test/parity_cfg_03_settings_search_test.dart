import 'dart:io';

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

void main() {
  late Directory temp;

  Future<void> launch(WidgetTester tester) async {
    temp = Directory.systemTemp.createTempSync('parity-cfg-03-');
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      temp.deleteSync(recursive: true);
    });
    String path(String relative) => p.join(temp.path, relative);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: WorkbenchPage(
        layoutStore: LayoutStore(path: path('layout.json')),
        sessionStore: SessionStore(path: path('session.json')),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
        recentHistoryPath: path('recent.json'),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byMaterialTooltip('Manage'));
    await tester.pumpAndSettle();
    await tester.tap(_key('activity-bar-manage-settings'));
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(_key('settings-search'), query);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'parity-cfg-03 exact setting ID is unique and category counts reflect matches',
      (tester) async {
    await launch(tester);
    await search(tester, 'editor.fontSize');

    expect(find.byType(SettingsEditor), findsOneWidget);
    expect(_key('settings-row-editor.fontSize'), findsOneWidget);
    expect(
        tester.widget<Text>(_key('settings-category-count-common')).data, '1');
    expect(
        tester.widget<Text>(_key('settings-category-count-editor')).data, '4');

    await tester.tap(_key('settings-category-editor'));
    await tester.pumpAndSettle();
    expect(_key('settings-row-editor.fontSize'), findsOneWidget);
    final exactTop = tester.getTopLeft(_key('settings-row-editor.fontSize')).dy;
    for (final key in [
      'editor.codeLensFontSize',
      'editor.inlayHints.fontSize',
      'editor.suggestFontSize',
    ]) {
      expect(tester.getTopLeft(_key('settings-row-$key')).dy,
          greaterThan(exactTop));
    }
  });

  testWidgets(
      'parity-cfg-03 offline description search requires all query words',
      (tester) async {
    await launch(tester);
    await search(tester, 'add multiple cursors with the mouse');

    expect(_key('settings-row-editor.multiCursorModifier'), findsOneWidget);
    expect(_key('settings-search-empty'), findsNothing);
    expect(
        tester.widget<Text>(_key('settings-category-count-editor')).data, '1');
  });

  testWidgets('parity-cfg-03 rapid input replaces the current result set',
      (tester) async {
    await launch(tester);
    await search(tester, 'editor.fontSize');
    expect(_key('settings-row-editor.fontSize'), findsOneWidget);

    await search(tester, 'window.zoomLevel');
    expect(_key('settings-row-editor.fontSize'), findsNothing);
    expect(_key('settings-row-window.zoomLevel'), findsOneWidget);
  });

  testWidgets(
      'parity-cfg-03 no-match and keyboard clear restore category focus',
      (tester) async {
    await launch(tester);
    await tester.tap(_key('settings-category-editor'));
    await tester.pumpAndSettle();
    await tester.tap(_key('settings-category-font'));
    await tester.pumpAndSettle();
    await search(tester, 'editor.fontSize');
    expect(_key('settings-row-editor.fontSize'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_key('settings-search')).controller!.text,
        isEmpty);
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Settings category font');

    await search(tester, 'qzxv-no-such-local-setting');
    expect(_key('settings-search-empty'), findsOneWidget);
    expect(_key('settings-row-editor.fontSize'), findsNothing);
    await tester.tap(_key('settings-search-clear'));
    await tester.pumpAndSettle();
    expect(_key('settings-search-empty'), findsNothing);
    expect(_key('settings-row-editor.fontSize'), findsOneWidget);
  });
}
