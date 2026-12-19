import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/product_icons.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _windows = TargetPlatformVariant({TargetPlatform.windows});
const _fontAsset = 'assets/outline_symbols/codicon.ttf';
const _registryFixture = String.fromEnvironment(
  'PRODUCT_ICON_REGISTRY_FIXTURE',
  defaultValue: 'test/fixtures/product_icons.json',
);

void main() => defaultProductIconTests();

void defaultProductIconTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  test('parity-thm-08 resolves the fixed desktop registry and aliases',
      () async {
    final fixture =
        jsonDecode(File(_registryFixture).readAsStringSync()) as Map;
    expect(fixture['sourceRef'], '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
    final references = {
      for (final [id as String, definition] in fixture['registrations'] as List)
        id: definition,
    };
    expect(ProductIcons.registeredIds.toSet(), references.keys.toSet());
    expect(references.length, 1161);
    for (final MapEntry(:key, :value) in references.entries) {
      Object? resolved = value;
      while (resolved is String) {
        resolved = references[resolved];
      }
      expect(resolved, isA<int>(), reason: key);
      final icon = ProductIcons.resolve(key);
      expect(icon.codePoint, resolved, reason: key);
      expect(icon.fontFamily, ProductIcons.fontFamily, reason: key);
    }
    expect(ProductIcons.resolve('explorer-view-icon'),
        ProductIcons.resolve('files'));
    expect(ProductIcons.resolve('dialog-error'), ProductIcons.resolve('error'));
    expect(
        ProductIcons.resolve('unregistered-icon-for-test').codePoint, 0xea87);
    expect(ProductIcons.resolve('unregistered-icon-for-test'),
        ProductIcons.resolve('error'));

    final fonts =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final codicon = fonts
        .cast<Map>()
        .singleWhere((font) => font['family'] == ProductIcons.fontFamily);
    expect((codicon['fonts'] as List).single['asset'], _fontAsset);
    expect((await rootBundle.load(_fontAsset)).lengthInBytes, 154012);
  });

  testWidgets(
      'parity-thm-08 renders workbench icons and keeps Outline semantics',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('thm08-');
    String path(String name) => p.join(temp.path, name);
    final document = File(path('outline.rs'))
      ..writeAsStringSync('fn inspect_native_glyph() { }\nstruct Glyph;\n');
    final original = document.readAsBytesSync();
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await temp.delete(recursive: true);
      });
    });

    await tester.pumpWidget(AlulaApp(
      autoFolder: temp.path,
      startupFile: document.path,
      keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      recentHistoryPath: path('recent.json'),
      sessionStore: SessionStore(path: path('session.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
    ));
    await _wait(tester, () => find.byMaterialTooltip('新建文件').evaluate().isNotEmpty);
    void expectIcon(Finder match, int point) {
      final icon = tester.widget<Icon>(match).icon!;
      expect(icon.fontFamily, ProductIcons.fontFamily);
      expect(icon.codePoint, point);
    }

    void action(String tooltip, int point) {
      expectIcon(
          find
              .descendant(
                of: find.byMaterialTooltip(tooltip),
                matching: find.byType(Icon),
              )
              .first,
          point);
    }

    action('新建文件', 0xea7f);
    action('新建文件夹', 0xea80);
    action('刷新资源管理器', 0xeb37);
    action('拆分编辑器', 0xeb56);
    for (final (anchor, id, point) in const [
      ('item-menu-anchor-explorer', 'explorer-view-icon', 0xeaf0),
      ('item-menu-anchor-search', 'search-view-icon', 0xec70),
      ('item-menu-anchor-git', 'source-control-view-icon', 0xea68),
      ('accounts-menu-anchor', 'accounts-view-bar-icon', 0xeb99),
      ('manage-menu-anchor', 'settings-view-bar-icon', 0xeb51),
    ]) {
      final bar = find.byKey(ValueKey('activity-bar-$anchor'));
      expect(bar, findsOneWidget);
      expectIcon(
          find.descendant(
            of: bar,
            matching: find.byIcon(ProductIcons.resolve(id)),
          ),
          point);
    }

    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('activity-bar-item-menu-anchor-outline')),
      matching: find.byIcon(ProductIcons.resolve('outline-view-icon')),
    ));
    final symbol = find.widgetWithText(ListTile, 'inspect_native_glyph');
    await _wait(tester, () => symbol.evaluate().isNotEmpty);
    final row = find.ancestor(
      of: symbol,
      matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.hint == '第 1 行'),
    );
    expect(row, findsOneWidget);
    expect(tester.getSemantics(row).label, contains('inspect_native_glyph'));
    expect(tester.getSemantics(row).hint, '第 1 行');
    final glyph = find.descendant(
      of: symbol,
      matching: find.byIcon(ProductIcons.resolve('symbol-function')),
    );
    expectIcon(glyph, 0xea8c);
    expect(document.readAsBytesSync(), original);
  }, variant: _windows);

  testWidgets('parity-thm-08 paints distinct offline Codicons', (tester) async {
    final key = GlobalKey();
    const ids = [
      'explorer-view-icon',
      'search-view-icon',
      'source-control-view-icon',
      'new-file',
      'refresh',
      'symbol-function',
      'symbol-struct',
      'error',
    ];
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: Colors.black,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final id in ids)
                  SizedBox.square(
                    dimension: 32,
                    child: Center(
                      child: Icon(ProductIcons.resolve(id),
                          size: 28, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final samples = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final rgba =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        return [
          for (var index = 0; index < ids.length; index++)
            [
              for (var y = 0; y < image.height; y++)
                for (var x = 0; x < 32; x++)
                  if (rgba.getUint8(
                          ((y * image.width) + (index * 32) + x) * 4) >
                      160)
                    y * 32 + x,
            ],
        ];
      } finally {
        image.dispose();
      }
    });
    expect(samples, isNotNull);
    expect(samples!.map((sample) => sample.join(',')).toSet(),
        hasLength(ids.length));
    expect(samples.every((sample) => sample.length >= 5), isTrue);
    debugPrint('parity-thm-08 raster pixels over threshold: '
        '${[
      for (var i = 0; i < ids.length; i++) '${ids[i]}=${samples[i].length}'
    ].join(', ')}');
  }, variant: _windows, skip: !native);
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 80 && !ready(); attempt++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 35));
  }
  expect(ready(), isTrue);
}
