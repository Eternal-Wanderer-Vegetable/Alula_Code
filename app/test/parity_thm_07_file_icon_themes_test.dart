import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/editor_tab_file_icon.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() => fileIconThemeTests();

const _fixturePath = String.fromEnvironment(
  'FILE_ICON_THEME_FIXTURE',
  defaultValue: 'test/fixtures/file_icon_themes.json',
);

List<Object?>? _style(EditorTabFileIconData? icon) {
  if (icon == null) return null;
  if (icon.imageAsset case final asset?) {
    return ['image', p.posix.basename(asset), icon.usesCurrentColor];
  }
  final color = icon.color;
  final hex = color == null
      ? null
      : '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
  return ['glyph', icon.glyph!.runes.first, hex];
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 80 && !ready(); i++) {
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 20),
        ));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(ready(), isTrue);
}

void fileIconThemeTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  test('parity-thm-07 matches the pinned CSS rules across three themes',
      () async {
    final catalog = await FileIconThemeCatalog.read();
    expect(catalog.entries.keys.toSet(), {
      'vs-seti',
      'vscode-modern-icons',
      'vs-minimal',
    });
    final fixture = jsonDecode(File(_fixturePath).readAsStringSync()) as Map;
    expect(catalog.sourceRef, fixture['sourceRef']);
    final themes = {
      for (final id in catalog.entries.keys) id: await catalog.load(id),
      'prototype': EditorTabFileIconTheme.fromJson(
        jsonEncode(fixture['synthetic']),
      ),
    };
    for (final [id, appearance, name, language, expected]
        in fixture['cases'] as List) {
      final scheme = switch (appearance) {
        'vs' => FileIconAppearance.light,
        'hc-black' || 'hc-light' => FileIconAppearance.highContrast,
        _ => FileIconAppearance.dark,
      };
      final actual = themes[id]!.lookup(
        fileName: name as String,
        languageId: language as String,
        appearance: scheme,
      );
      expect(_style(actual), expected,
          reason: '$id / $appearance / $name / $language');
    }
  });

  testWidgets('parity-thm-07 reloads file icon themes in an existing tab',
      (tester) async {
    final project = Directory.systemTemp.createTempSync('thm07-');
    String path(String name) => p.join(project.path, name);
    final file = File(path('Readme.MD'))
      ..writeAsStringSync('file icon theme\n');
    final settings = File(path('settings.json'));
    final frameKey = GlobalKey();
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      project.deleteSync(recursive: true);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    void write(String? theme, String colors) {
      settings.writeAsStringSync(
          jsonEncode({
            fileIconThemeSettingKey: theme,
            'workbench.colorTheme': colors,
          }),
          flush: true);
    }

    write('vs-seti', 'Dark+');
    await tester.pumpWidget(RepaintBoundary(
      key: frameKey,
      child: AlulaApp(
        startupFile: file.path,
        autoFolder: project.path,
        recentHistoryPath: path('recent.json'),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
        sessionStore: SessionStore(path: path('session.json')),
        layoutStore: LayoutStore(path: path('layout.json')),
      ),
    ));
    final tabIcon = find.byWidgetPredicate((widget) =>
        widget is EditorTabFileIcon &&
        p.basename(widget.fileName) == 'Readme.MD' &&
        widget.key.toString().contains('editor-tab-file-icon-'));
    final glyph = find.descendant(of: tabIcon, matching: find.byType(Text));
    final svg = find.descendant(of: tabIcon, matching: find.byType(SvgPicture));

    Future<void> verifyPixels(Color expected) async {
      if (!native) return;
      final area = tester.getRect(tabIcon);
      final boundary =
          frameKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      var count = 0;
      for (var attempt = 0; attempt < 12 && count == 0; attempt++) {
        await tester.pump(const Duration(milliseconds: 35));
        count = (await tester.runAsync(() async {
              final image = await boundary.toImage();
              try {
                final rgba = (await image.toByteData(
                    format: ui.ImageByteFormat.rawRgba))!;
                final argb = expected.toARGB32();
                var matching = 0;
                for (var y = area.top.ceil(); y < area.bottom.floor(); y++) {
                  for (var x = area.left.ceil(); x < area.right.floor(); x++) {
                    final index = (y * image.width + x) * 4;
                    if ((rgba.getUint8(index) - ((argb >> 16) & 255)).abs() <=
                            1 &&
                        (rgba.getUint8(index + 1) - ((argb >> 8) & 255))
                                .abs() <=
                            1 &&
                        (rgba.getUint8(index + 2) - (argb & 255)).abs() <= 1) {
                      matching++;
                    }
                  }
                }
                return matching;
              } finally {
                image.dispose();
              }
            })) ??
            0;
      }
      expect(count, greaterThan(0), reason: 'native icon color $expected');
      debugPrint('parity-thm-07 icon $expected matched $count pixels');
    }

    await _waitFor(tester, () => glyph.evaluate().isNotEmpty);
    final originalSize = tester.getSize(tabIcon);
    final originalKey = tester.widget<EditorTabFileIcon>(tabIcon).key;
    expect(tester.widget<Text>(glyph).style?.fontFamily, 'AlulaSeti');
    expect(tester.widget<Text>(glyph).style?.color, const Color(0xff519aba));
    await verifyPixels(const Color(0xff519aba));

    Future<SvgPicture> verifyAsset(String suffix) async {
      await _waitFor(
          tester,
          () =>
              svg.evaluate().isNotEmpty &&
              (tester.widget<SvgPicture>(svg).bytesLoader as SvgAssetLoader)
                  .assetName
                  .endsWith('/$suffix'));
      expect(tester.widget<EditorTabFileIcon>(tabIcon).key, originalKey);
      expect(tester.getSize(tabIcon), originalSize);
      return tester.widget<SvgPicture>(svg);
    }

    write('vscode-modern-icons', 'Dark+');
    final modern = await verifyAsset('info.svg');
    final vectorContext = tester.element(svg);
    final tint = DefaultTextStyle.of(vectorContext).style.color ??
        WorkbenchColors.of(vectorContext).foreground;
    expect(modern.colorFilter, ColorFilter.mode(tint, BlendMode.srcIn));
    await verifyPixels(tint);

    write('vs-minimal', 'Dark+');
    expect((await verifyAsset('document-dark.svg')).colorFilter, isNull);
    await verifyPixels(const Color(0xffc5c5c5));
    write('vs-minimal', 'Light+');
    expect((await verifyAsset('document-light.svg')).colorFilter, isNull);
    await verifyPixels(const Color(0xff424242));
    write('vs-minimal', 'Light High Contrast');
    await verifyAsset('document-dark.svg');

    write(null, 'Light+');
    await _waitFor(
        tester, () => svg.evaluate().isEmpty && glyph.evaluate().isEmpty);
    expect(tester.getSize(tabIcon), originalSize);
    expect(file.readAsStringSync(), 'file icon theme\n');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
