import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

Finder key(String id) => find.byKey(ValueKey(id));

void main() => registerWorkbenchThemeTests();

typedef WorkbenchThemeCapture = Future<void> Function(
  WidgetTester tester,
  GlobalKey boundary,
  String theme,
);

void registerWorkbenchThemeTests({WorkbenchThemeCapture? capture}) {
  if (capture == null) setUpAll(mockNativeDragDrop);

  test('parity-thm-01 resolves registry values and preserves absent fills', () {
    final dark = WorkbenchColors.forTheme('Dark 2026');
    final light = WorkbenchColors.forTheme('Light 2026');
    final contrast = WorkbenchColors.forTheme('Default High Contrast');
    final contrastLight =
        WorkbenchColors.forTheme('Default High Contrast Light');

    expect(dark['commandCenter.border'], const Color(0xff2e3031));
    expect(light['quickInputList.focusForeground'], Colors.white);
    expect(contrast['menu.selectionBorder'], const Color(0xfff38518));
    expect(contrast['quickInputList.focusBackground'], isNull);
    expect(contrastLight['statusBar.background'], isNull);
    expect(contrastLight.background, Colors.white);
    expect(WorkbenchColors.forTheme('missing').id, dark.id);

    final popup = light.popupItemStyle(const ButtonStyle());
    expect(popup.backgroundColor!.resolve({WidgetState.hovered}),
        light['menu.selectionBackground']);
    expect(popup.foregroundColor!.resolve({WidgetState.hovered}),
        light['menu.selectionForeground']);
    expect(popup.side!.resolve({WidgetState.focused})!.color,
        light['menu.selectionBorder']);
    final highContrast = contrast.popupItemStyle(const ButtonStyle());
    expect(highContrast.backgroundColor!.resolve({WidgetState.focused}),
        Colors.transparent);
    expect(highContrast.side!.resolve({WidgetState.focused})!.color,
        contrast['menu.selectionBorder']);
  });

  testWidgets(
      'parity-thm-01 theme changes retain focused picker, file and layout',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    final temp = Directory.systemTemp.createTempSync('thm01-');
    String path(String name) => p.join(temp.path, name);
    final root = Directory(path('project'))..createSync();
    final document = File(p.join(root.path, 'sample.txt'))
      ..writeAsStringSync('theme switch fixture\n');
    final settings = File(path('settings.json'));
    void selectTheme(String id) => settings.writeAsStringSync(
          jsonEncode({'workbench.colorTheme': id}),
          flush: true,
        );

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.runAsync(() => temp.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final boundary = GlobalKey();
    selectTheme('Dark 2026');
    if (capture != null) tester.testTextInput.register();
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: AlulaApp(
        autoFolder: root.path,
        startupFile: document.path,
        recentHistoryPath: path('recent.json'),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
        sessionStore: SessionStore(path: path('session.json')),
        layoutStore: LayoutStore(path: path('layout.json')),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 350),
        ));
    await tester.pumpAndSettle();
    final title = key('workbench-title-surface');
    final activity = key('workbench-activity-surface');
    final sidebar = key('primary-sidebar-surface');
    final panel = key('workbench-panel-surface');
    final status = key('workbench-status-surface');
    final quick = key('quick-input');
    final field = find.descendant(of: quick, matching: find.byType(TextField));
    final fileRow = key('explorer-node:${document.path}');
    if (panel.evaluate().isEmpty) {
      await tester.tap(key('status-panel'));
      await tester.pumpAndSettle();
    }

    Color? containerColor(Finder finder) =>
        (tester.widget<Container>(finder).decoration as BoxDecoration).color;
    Color? surfaceColor(Finder finder) => tester
        .widget<Material>(
          find.descendant(of: finder, matching: find.byType(Material)).first,
        )
        .color;
    void expectChrome(int argb) {
      final color = Color(argb);
      expect(containerColor(title), color);
      expect(containerColor(activity), color);
      expect(surfaceColor(sidebar), color);
      expect(surfaceColor(panel), color);
      expect(containerColor(status), color);
    }

    expectChrome(0xff191a1b);
    expect(tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).windowTitle,
        contains('sample.txt'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.enterText(field, 'sample');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 180),
        ));
    await tester.pump(const Duration(milliseconds: 250));
    final pickerFocus = tester.widget<TextField>(field).focusNode;
    expect(pickerFocus?.hasPrimaryFocus, isTrue);
    final regions = [title, activity, sidebar, panel, status];
    final rectangles = regions.map(tester.getRect).toList();

    Future<void> switchTo(
        String id, int chrome, int picker, int? fill, int outline) async {
      selectTheme(id);
      for (var attempt = 0; attempt < 24; attempt++) {
        await tester.runAsync(() => Future<void>.delayed(
              const Duration(milliseconds: 60),
            ));
        await tester.pump(const Duration(milliseconds: 75));
        if (WorkbenchColors.of(tester.element(title)).id == id) break;
      }
      expect(WorkbenchColors.of(tester.element(title)).id, id);
      expectChrome(chrome);
      expect(regions.map(tester.getRect), rectangles);
      expect(containerColor(quick), Color(picker));
      expect(tester.widget<TextField>(field).controller!.text, 'sample');
      expect(tester.widget<TextField>(field).focusNode, same(pickerFocus));
      expect(pickerFocus?.hasPrimaryFocus, isTrue);
      final row = tester.widget<Container>(key('qi-sample.txt'));
      expect((row.decoration as BoxDecoration).color,
          fill == null ? null : Color(fill));
      expect(
        ((row.foregroundDecoration as BoxDecoration).border as Border)
            .top
            .color,
        Color(outline),
      );
      expect(fileRow, findsOneWidget);
      await capture?.call(tester, boundary, id);
    }

    await switchTo(
        'Light 2026', 0xfffafafd, 0xfffafafd, 0xff0069cc, 0xff0069cc);
    await switchTo(
        'Default High Contrast', 0xff000000, 0xff0c141f, null, 0xfff38518);
    await switchTo('Dark 2026', 0xff191a1b, 0xff202122, 0xff297aa0, 0xb33994bc);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(quick, findsNothing);
    if (capture != null) tester.testTextInput.unregister();
    expect(tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).windowTitle,
        contains('sample.txt'));
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
