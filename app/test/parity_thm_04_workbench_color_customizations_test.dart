import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

typedef ThemeOverrideFrame = Future<int> Function(
  WidgetTester tester,
  GlobalKey boundary,
  String stage,
  int expectedTitle,
);

const _colorFixture = 'test/fixtures/workbench_color_customizations.json';

void main() => colorCustomizationTests();

void colorCustomizationTests({ThemeOverrideFrame? capture}) {
  if (capture == null) setUpAll(mockNativeDragDrop);

  test('parity-thm-04 matches the pinned customization resolver', () {
    final scenarios =
        (jsonDecode(File(_colorFixture).readAsStringSync()) as List)
            .cast<Map<String, Object?>>();
    for (final scenario in scenarios) {
      final rules = scenario['rules']! as Map<String, Object?>;
      final ids = (scenario['ids']! as List).cast<String>();
      final themes = scenario['themes']! as Map<String, Object?>;
      for (final MapEntry(key: id, value: expected) in themes.entries) {
        final palette = WorkbenchColors.forTheme(id, customizations: rules);
        expect(
          [for (final name in ids) palette[name]?.toARGB32()],
          expected,
          reason: '${scenario['name']} / $id',
        );
      }
    }
  }, skip: capture != null);

  test('parity-thm-04 transports same-theme resolved colors and absence', () {
    final palette = WorkbenchColors.forTheme('Dark 2026', customizations: {
      'editor.background': '#1234',
      'titleBar.border': 'default',
    });
    final serialized = AuxiliaryWindowPayload.forDocument(
      themeId: palette.id,
      themeOverrides: palette.overrides,
      name: 'sample.txt',
      text: '',
      dirty: false,
    ).toArguments();
    final payload = AuxiliaryWindowPayload.fromArguments(serialized);
    final fromWindow =
        WorkbenchColors.fromWindow(payload.themeId, payload.themeOverrides);
    expect(fromWindow.samePalette(palette), isTrue);
    expect(fromWindow['editor.background'], const Color(0x44112233));
    expect(
        fromWindow.samePalette(WorkbenchColors.forTheme(palette.id)), isFalse);
    expect(
        WorkbenchColors.decodeWindowOverrides({
          'titleBar.border': null,
          'foreground': 0x100000000,
          'irrelevant': 0xffffffff,
        }),
        {'titleBar.border': null});
  });

  testWidgets('parity-thm-04 hot reload scopes colors and restores defaults',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    final temp = Directory.systemTemp.createTempSync('thm04-');
    String path(String name) => p.join(temp.path, name);
    final settings = File(path('settings.json'));
    final sample = File(path('sample.txt'))
      ..writeAsStringSync('theme sample\n');
    final boundary = GlobalKey();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.runAsync(() => temp.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    void write(String id, Map<String, Object?> rules) {
      settings.writeAsStringSync(
          jsonEncode({
            colorThemeSettingKey: id,
            if (rules.isNotEmpty) colorCustomizationsSettingKey: rules,
          }),
          flush: true);
    }

    write('Dark 2026', const {'titleBar.activeBackground': '#0000'});
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: AlulaApp(
        startupFile: sample.path,
        autoFolder: temp.path,
        recentHistoryPath: path('recent.json'),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
        sessionStore: SessionStore(path: path('session.json')),
        layoutStore: LayoutStore(path: path('layout.json')),
      ),
    ));
    await tester.pumpAndSettle();
    final title = find.byKey(const ValueKey('workbench-title-surface'));
    final editor = find.byType(EditableText).first;
    final state = tester.state<EditableTextState>(editor);
    final titleBounds = tester.getRect(title);
    final originalText = tester.widget<EditableText>(editor).controller.text;

    WorkbenchColors colors() => WorkbenchColors.of(tester.element(title));
    Future<int?> verify(String stage, String id, int titleArgb) async {
      final expectedTitle = Color(titleArgb);
      for (var attempt = 0; attempt < 35; attempt++) {
        if (colors().id == id &&
            colors()['titleBar.activeBackground'] == expectedTitle) {
          break;
        }
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      final palette = colors();
      expect(palette.id, id);
      expect(palette['titleBar.activeBackground'], expectedTitle);
      final titleStyle =
          tester.widget<Container>(title).decoration as BoxDecoration;
      expect(titleStyle.color, expectedTitle);
      final stock = WorkbenchColors.forTheme(id);
      for (final id in [
        'statusBar.noFolderBackground',
        'activityBar.foreground',
        'editor.selectionBackground'
      ]) {
        expect(palette[id], stock[id], reason: id);
      }
      expect(tester.state<EditableTextState>(editor), same(state));
      expect(tester.widget<EditableText>(editor).controller.text, originalText);
      expect(tester.getRect(title), titleBounds);
      return capture?.call(tester, boundary, stage, titleArgb);
    }

    final underlay = await verify('transparent-dark', 'Dark 2026', 0x00000000);
    const rules = {
      'titleBar.activeBackground': '#11223380',
      '[Dark*]': {'titleBar.activeBackground': '#224466aa'},
      '[Dark 2026]': {'titleBar.activeBackground': '#13579bdf'},
      '[*2026]': {'titleBar.activeBackground': '#335577bb'},
    };
    write('Dark 2026', rules);
    final blended = await verify('scoped-dark', 'Dark 2026', 0xbb335577);
    if (underlay != null && blended != null) {
      final expected =
          Color.alphaBlend(const Color(0xbb335577), Color(underlay));
      final actual = Color(blended);
      for (final (a, b) in [
        (actual.r, expected.r),
        (actual.g, expected.g),
        (actual.b, expected.b),
      ]) {
        expect(a, closeTo(b, 1 / 255));
      }
    }

    write('Quiet Light', rules);
    await verify('unmatched-light', 'Quiet Light', 0x80112233);
    write('Quiet Light', const {});
    await verify(
        'reset-light',
        'Quiet Light',
        WorkbenchColors.forTheme('Quiet Light')['titleBar.activeBackground']!
            .toARGB32());
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
