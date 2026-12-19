import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'parity_thm_03_system_color_theme_test.dart' show SystemThemeTestWindow;

const _desktop = TargetPlatformVariant({
  TargetPlatform.windows,
  TargetPlatform.macOS,
  TargetPlatform.linux,
});

Finder _key(String value) => find.byKey(ValueKey(value));

void _prepareSignals(WidgetTester tester) {
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

Future<void> _setSystemTheme(
    WidgetTester tester, Brightness brightness, bool highContrast) async {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(highContrast: highContrast);
  await tester.pumpAndSettle();
}

void main() => highContrastThemeTests();

void highContrastThemeTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  testWidgets('parity-thm-03 resolves both detection switches independently',
      (tester) async {
    _prepareSignals(tester);
    final window = SystemThemeTestWindow(tester);
    final linux = defaultTargetPlatform == TargetPlatform.linux;
    for (final (followBrightness, followContrast) in [
      (false, false),
      (false, true),
      (true, false),
      (true, true),
    ]) {
      window.write({
        ...window.themeSettings,
        detectColorSchemeSettingKey: followBrightness,
        detectHighContrastSettingKey: followContrast,
        'workbench.preferredHighContrastColorTheme': 'Default High Contrast',
        'workbench.preferredHighContrastLightColorTheme':
            'Default High Contrast Light',
      });
      await _setSystemTheme(tester, Brightness.dark, false);
      await window.open();
      window.expectTheme(followBrightness ? 'Abyss' : 'Dark 2026');
      final original = window.settings.readAsBytesSync();

      await _setSystemTheme(tester, Brightness.light, true);
      window.expectTheme(followContrast
          ? (linux ? 'Default High Contrast' : 'Default High Contrast Light')
          : (followBrightness
              ? (linux ? 'Abyss' : 'Quiet Light')
              : 'Dark 2026'));
      await _setSystemTheme(tester, Brightness.dark, true);
      window.expectTheme(followContrast
          ? 'Default High Contrast'
          : (followBrightness ? 'Abyss' : 'Dark 2026'));
      await _setSystemTheme(tester, Brightness.light, false);
      window.expectTheme(followBrightness ? 'Quiet Light' : 'Dark 2026');
      await _setSystemTheme(tester, Brightness.dark, false);
      window.expectTheme(followBrightness ? 'Abyss' : 'Dark 2026');
      expect(window.settings.readAsBytesSync(), original);
      await window.close();
    }
  },
      variant: native
          ? const TargetPlatformVariant({TargetPlatform.windows})
          : _desktop);

  testWidgets('parity-thm-03 restores editor focus, text and picker outline',
      (tester) async {
    _prepareSignals(tester);
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    final temp = Directory.systemTemp.createTempSync('thm03-hc-');
    String path(String name) => p.join(temp.path, name);
    const text = 'high contrast fixture\n';
    final file = File(path('sample.txt'))..writeAsStringSync(text);
    final settings = File(path('settings.json'))
      ..writeAsStringSync('{"workbench.colorTheme":"Dark 2026"}\n');
    final original = settings.readAsBytesSync();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.runAsync(() => temp.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _setSystemTheme(tester, Brightness.dark, false);
    await tester.pumpWidget(AlulaApp(
      autoFolder: temp.path,
      startupFile: file.path,
      keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      recentHistoryPath: path('recent.json'),
    ));
    await tester.pumpAndSettle();

    final editor = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText));
    final editorState = tester.state<RustTextInputFieldState>(editor);
    editorState.requestFocus();
    await tester.pumpAndSettle();
    final focus = tester.widget<EditableText>(editable).focusNode;
    final title = _key('workbench-title-surface');
    void verify(String id) {
      final colors = WorkbenchColors.of(tester.element(title));
      expect(colors.id, id);
      expect(tester.widget<RustTextInputField>(editor).style!.color,
          colors['editor.foreground']);
      expect(tester.widget<EditableText>(editable).focusNode, same(focus));
      expect(focus.hasPrimaryFocus, isTrue);
      expect(tester.state<RustTextInputFieldState>(editor), same(editorState));
      expect(tester.widget<EditableText>(editable).controller.text, text);
    }

    verify('Dark 2026');
    await _setSystemTheme(tester, Brightness.dark, true);
    verify('Default High Contrast');

    if (native) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 250));
    final picker = _key('quick-input');
    final field = find.descendant(of: picker, matching: find.byType(TextField));
    await tester.enterText(field, 'sample');
    final row = _key('qi-sample.txt');
    for (var i = 0; i < 20 && row.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 60),
          ));
      await tester.pump(const Duration(milliseconds: 75));
    }
    expect(tester.widget<TextField>(field).focusNode!.hasPrimaryFocus, isTrue);
    final decoration =
        tester.widget<Container>(row).foregroundDecoration as BoxDecoration;
    expect((decoration.border as Border).top.color, const Color(0xfff38518));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    verify('Default High Contrast');
    await _setSystemTheme(tester, Brightness.dark, false);
    verify('Dark 2026');
    expect(settings.readAsBytesSync(), original);
    expect(file.readAsStringSync(), text);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
