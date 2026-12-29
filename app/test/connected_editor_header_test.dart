import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_color_customizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  test('floating surfaces follow window focus and scoped frame colors', () {
    const rules = {
      'modernUI.shellBackground': '#1c2834',
      'modernUI.inactiveShellBackground': '#445566',
      'editor.border': '#123456',
      'surface.border': '#654321',
      '[Dark Modern]': {
        'editor.border': '#abcdef',
        'modernActivityBar.border': '#fedcba',
      },
    };
    final dark =
        resolveModernFrameColors('Dark Modern', const {}, rules, focused: true);
    expect(dark.shell, 0xff1c2834);
    expect(dark.border, 0xffabcdef);
    expect(dark.surfaceBorder, 0xff654321);
    expect(dark.activityBar.border, 0xfffedcba);
    final light =
        resolveModernFrameColors('Light Modern', const {}, rules, focused: false);
    expect(light.shell, 0xff445566);
    expect(light.border, 0xff123456);
    expect(light.surfaceBorder, 0xff654321);
    expect(light.activityBar.border, light.surfaceBorder);
  });

  test('the connected strip honors the scoped theme override', () {
    const key = 'editorGroupHeader.connectedTabsBackground';
    const rules = {
      key: '#123456',
      '[Light Modern]': {key: '#abcdef'},
    };
    expect(resolveConnectedTabsBackground('Light Modern', const {}, rules),
        0xffabcdef);
    expect(resolveConnectedTabsBackground('Dark Modern', const {}, rules),
        0xff123456);
  });

  testWidgets('Modern tabs meet the editor and the status follows the caret',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('connected-tabs-');
    String path(String name) => p.join(root.path, name);
    final folder = Directory(path('project'))..createSync();
    final sample = File(p.join(folder.path, 'sample.txt'))
      ..writeAsStringSync('alpha\r\n😀beta\r\n\tlast');
    File(path('settings.json')).writeAsStringSync(
      jsonEncode({'workbench.colorTheme': 'Dark Modern'}),
    );
    tester.view.physicalSize = const Size(850, 750);
    tester.view.devicePixelRatio = 1.25;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.runAsync(() => root.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(AlulaApp(
      autoFolder: folder.path,
      startupFile: sample.path,
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      recentHistoryPath: path('recent.json'),
    ));
    Finder key(String value) => find.byKey(ValueKey(value));
    final strip = key('editor-tab-strip-editor');
    final editor = key('rust-bounded-text-input');
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 75));
      if (editor.evaluate().isNotEmpty &&
          tester.widget<Container>(strip).color == const Color(0xff2b2b2b)) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50),
          ));
    }
    expect(tester.widget<Container>(strip).color, const Color(0xff2b2b2b));
    expect(tester.widget<ColoredBox>(key('workbench-shell')).color,
        const Color(0xff181818));
    final outer = tester.getRect(key('connected-editor-frame'));
    final inner = tester.getRect(key('editor-group-surface-editor'));
    for (final inset in [
      inner.left - outer.left,
      inner.top - outer.top,
      outer.right - inner.right,
      outer.bottom - inner.bottom,
    ]) {
      expect(inset * tester.view.devicePixelRatio, closeTo(1, 0.001));
    }
    final tab = find.ancestor(
      of: find.descendant(of: strip, matching: find.text('sample.txt')),
      matching: find.byWidgetPredicate((w) {
        final key = w.key;
        return w is Container &&
            key is ValueKey<String> &&
            key.value.startsWith('tab-');
      }),
    );
    final bounds = tester.getRect(tab);
    expect(bounds.height, 32);
    final windows =
        Theme.of(tester.element(tab)).platform == TargetPlatform.windows;
    final label = find.descendant(of: tab, matching: find.text('sample.txt'));
    expect(tester.widget<Text>(label).style!.color, const Color(0xffcccccc));
    expect(tester.getCenter(label).dy,
        closeTo(bounds.top + (windows ? 15.5 : 16), 0.1));
    if (windows) {
      expect(tester.getTopLeft(label).dx - bounds.left, closeTo(28, 0.01));
      final title = find.descendant(
        of: key('command-center-control'),
        matching: find.byType(Text),
      );
      expect(tester.widget<Text>(title).style!.letterSpacing, 0);
    }
    final breadcrumb = key('breadcrumb-editor');
    expect(bounds.bottom, tester.getTopLeft(breadcrumb).dy);
    expect(tester.getSize(breadcrumb).height, 22);
    final padding = tester.widget<Container>(breadcrumb).padding! as EdgeInsets;
    expect(padding.bottom, closeTo(windows ? 0.4 : 0, .01));
    final segment = find.descendant(
      of: breadcrumb,
      matching: find.text('sample.txt'),
    );
    expect(tester.widget<Text>(segment).style!.letterSpacing, 0);
    final decoration =
        tester.widget<Container>(tab).decoration! as BoxDecoration;
    expect(decoration.border, isNull);
    expect(decoration.color, const Color(0xff1f1f1f));
    expect(find.text('行 1，列 1'), findsOneWidget);
    await tester.tap(key('editor-group-more-actions-editor'));
    await tester.pumpAndSettle();
    expect(find.text('补全    Ctrl+Space'), findsOneWidget);
    await tester.tap(find.text('校验一致性'));
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(editor).controller!;
    await tester.tap(editor);
    await tester.pumpAndSettle();
    tester.testTextInput.updateEditingValue(controller.value.copyWith(
      selection: const TextSelection.collapsed(offset: 8),
    ));
    await tester.pumpAndSettle();
    expect(controller.selection.extentOffset, 8);
    expect(find.text('行 2，列 2'), findsOneWidget);
    tester.testTextInput.updateEditingValue(controller.value.copyWith(
      selection: const TextSelection(baseOffset: 6, extentOffset: 8),
    ));
    await tester.pumpAndSettle();
    expect(find.text('行 2，列 2（已选择 1 个字符）'), findsOneWidget);
    tester.testTextInput.updateEditingValue(controller.value.copyWith(
      selection: const TextSelection(baseOffset: 5, extentOffset: 8),
    ));
    await tester.pumpAndSettle();
    expect(find.text('行 2，列 2（已选择 3 个字符）'), findsOneWidget);
    tester.testTextInput.updateEditingValue(controller.value.copyWith(
      selection: const TextSelection.collapsed(offset: 14),
    ));
    await tester.pumpAndSettle();
    expect(find.text('行 3，列 5'), findsOneWidget);
    await tester.tap(key('status-position'));
    await tester.pumpAndSettle();
    expect(key('quick-input'), findsOneWidget);
    expect(sample.readAsStringSync(), 'alpha\r\n😀beta\r\n\tlast');
  }, variant: const TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.windows,
  }));

  test('active connected tab colors preserve modern and legacy overrides', () {
    int? foreground(Map<String, Object?> rules, {bool focused = true}) =>
        resolveConnectedTabForeground(
          'Dark Modern',
          const {'foreground': '#cccccc', 'tab.activeForeground': '#ffffff'},
          rules,
          focused: focused,
        );
    const legacy = {'tab.activeForeground': '#123456'};
    expect(foreground(const {}, focused: false), 0xffcccccc);
    expect(foreground(legacy), 0xff123456);
    expect(foreground(legacy, focused: false), 0x80123456);
    const modern = {...legacy, 'modernTab.activeForeground': '#654321'};
    expect(foreground(modern), 0xff654321);
    expect(foreground(const {
      ...modern,
      '[Dark Modern]': {'modernEditorTab.activeForeground': '#9abcde'},
    }, focused: false), 0xff9abcde);
  });
}
