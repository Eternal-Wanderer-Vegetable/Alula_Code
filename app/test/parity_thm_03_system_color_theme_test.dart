import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:alula_app/workbench/command_history_store.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _desktop = TargetPlatformVariant({
  TargetPlatform.windows,
  TargetPlatform.macOS,
  TargetPlatform.linux,
});

Finder _key(String id) => find.byKey(ValueKey(id));

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets('parity-thm-03 startup, system changes and listener lifecycle',
      (tester) async {
    final window = SystemThemeTestWindow(tester);
    final settings = {
      ...window.themeSettings,
      detectColorSchemeSettingKey: true,
    };
    window.write(settings);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await window.open();
    window.expectTheme('Quiet Light');
    final original = window.settings.readAsBytesSync();

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    window.expectTheme('Abyss');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    window.expectTheme('Quiet Light');
    expect(window.settings.readAsBytesSync(), original);

    await window.close();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await window.open();
    window.expectTheme('Abyss');

    window.write({
      ...settings,
      'workbench.preferredDarkColorTheme': 'Dark+',
      'workbench.preferredLightColorTheme': 'Light 2026',
    });
    await window.waitForTheme('Dark+');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    window.expectTheme('Light 2026');

    window.write({...settings, detectColorSchemeSettingKey: false});
    await window.waitForTheme('Dark 2026');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    window.expectTheme('Dark 2026');
  }, variant: _desktop);

  testWidgets(
      'parity-thm-03 toggle, filtered settings and detected picker target',
      (tester) async {
    final window = SystemThemeTestWindow(tester);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    window.write(window.themeSettings);
    await window.open();
    window.expectTheme('Dark 2026');

    await _paletteCommand(tester, toggleLightDarkThemesCommandId);
    await window.waitForTheme('Quiet Light');
    expect(window.read()[colorThemeSettingKey], 'Quiet Light');
    await _paletteCommand(tester, toggleLightDarkThemesCommandId);
    await window.waitForTheme('Abyss');
    expect(window.read()[colorThemeSettingKey], 'Abyss');

    window.write({
      ...window.read(),
      detectColorSchemeSettingKey: true,
    });
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await window.waitForTheme('Quiet Light');
    final beforeToggle = window.settings.readAsBytesSync();
    await _paletteCommand(tester, toggleLightDarkThemesCommandId);
    await _waitUntil(tester, () => window.notifications.items.isNotEmpty);
    final notification = window.notifications.items.single;
    expect(notification.severity, WorkbenchNotificationSeverity.info);
    expect(notification.message, contains(detectColorSchemeSettingKey));
    expect(window.settings.readAsBytesSync(), beforeToggle);
    window.expectTheme('Quiet Light');
    await tester.tap(find.text('打开设置'));
    await tester.pumpAndSettle();
    final filter = tester.widget<TextField>(_key('settings-search'));
    expect(filter.controller!.text, '@id:$detectColorSchemeSettingKey');

    await _paletteCommand(tester, selectColorThemeCommandId);
    final input = find.descendant(
        of: _key('quick-input'), matching: find.byType(TextField));
    await _waitUntil(tester, () => input.evaluate().isNotEmpty);
    expect(
        tester.widget<TextField>(input).decoration!.hintText, '选择系统浅色模式的颜色主题');
    await tester.enterText(input, 'Light 2026');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await window.waitForTheme('Light 2026');
    expect(window.read()[colorThemeSettingKey], 'Abyss');
    expect(window.read()['workbench.preferredLightColorTheme'], 'Light 2026');
    expect(window.read()['workbench.preferredDarkColorTheme'], 'Abyss');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    window.expectTheme('Abyss');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

Future<void> _paletteCommand(WidgetTester tester, String id) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
  await tester.pumpAndSettle();
  final input = find.descendant(
      of: _key('quick-input'), matching: find.byType(TextField));
  await tester.enterText(input, id);
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

Future<void> _waitUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 40 && !ready(); i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 40));
  }
}

class SystemThemeTestWindow {
  SystemThemeTestWindow(this.tester) {
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await close();
      await tester.runAsync(() => temp.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  final WidgetTester tester;
  final temp = Directory.systemTemp.createTempSync('thm03-');
  late NotificationCenter notifications;
  int _window = 0;
  String _path(String name) => p.join(temp.path, name);
  File get settings => File(_path('settings.json'));

  Map<String, Object?> get themeSettings => {
        colorThemeSettingKey: 'Dark 2026',
        'workbench.preferredDarkColorTheme': 'Abyss',
        'workbench.preferredLightColorTheme': 'Quiet Light',
      };

  Map<String, Object?> read() =>
      jsonDecode(settings.readAsStringSync()) as Map<String, Object?>;

  void write(Map<String, Object?> values) =>
      settings.writeAsStringSync(jsonEncode(values), flush: true);

  Finder get _title => _key('workbench-title-surface');
  String get _theme => WorkbenchColors.of(tester.element(_title)).id;

  void expectTheme(String id) {
    expect(_theme, id);
    final title = tester.widget<Container>(_title).decoration as BoxDecoration;
    expect(
        title.color, WorkbenchColors.forTheme(id)['titleBar.activeBackground']);
  }

  Future<void> waitForTheme(String id) async {
    await _waitUntil(
        tester, () => _title.evaluate().isNotEmpty && _theme == id);
    await tester.pumpAndSettle();
    expectTheme(id);
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 550));
  }

  Future<void> open() async {
    notifications = NotificationCenter();
    await tester.pumpWidget(AlulaApp(
      commandHistoryStore:
          CommandHistoryStore(path: _path('command-history.json')),
      recentHistoryPath: _path('recent.json'),
      keybindingsStore: KeybindingsStore(path: _path('keybindings.json')),
      sessionStore: SessionStore(path: _path('session-${_window++}.json')),
      layoutStore: LayoutStore(path: _path('layout.json')),
      notificationCenter: notifications,
    ));
    await tester.pumpAndSettle();
  }
}
