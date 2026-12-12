import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/product_icon_theme.dart';
import 'package:alula_app/workbench/product_icons.dart';
import 'package:alula_app/workbench/profile_extension_state.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _profilePath = String.fromEnvironment('PRODUCT_ICON_THEME_PROFILE');
const _phase = String.fromEnvironment('PRODUCT_ICON_THEME_PHASE');
const _fontAsset = 'assets/outline_symbols/codicon.ttf';
const _label = 'Alula Test Product Icons';
const _invalidLabel = 'Alula Test Broken Font';
const _themeId = 'alula-test-product-icons';
const _invalidId = 'alula-test-broken-font';
const _extensionId = 'alula-parity.product-icons-test';
const _windows = TargetPlatformVariant({TargetPlatform.windows});
final _picker = find.byKey(const ValueKey('quick-input'));
final _input = find.descendant(of: _picker, matching: find.byType(TextField));
final _themeInput = find.byWidgetPredicate(
  (widget) =>
      widget is TextField && widget.decoration?.hintText == '选择产品图标主题（上下键预览）',
);

void main() => productIconThemeTests();

void productIconThemeTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  if (_phase == 'restart') {
    testWidgets('parity-thm-08 reads the persisted theme in a new process',
        (tester) async {
      expect(_profilePath, isNotEmpty);
      final fixture = _Fixture(tester, Directory(_profilePath), preserve: true);
      expect(fixture.setting, _themeId);
      await fixture.openWindow();
      await fixture.expectExplorerOverride();
      fixture.expectDefaultSearch();
    }, variant: _windows);
    return;
  }

  test('parity-thm-08 resolves aliases, missing glyphs and font source order',
      () async {
    final root = Directory.systemTemp.createTempSync('thm08-font-');
    addTearDown(() => root.deleteSync(recursive: true));
    final path = p.join(root.path, 'test.json');
    final font = await rootBundle.load(_fontAsset);
    File(p.join(root.path, 'fixture.ttf')).writeAsBytesSync(
      font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes),
    );
    File(p.join(root.path, 'bad.ttf')).writeAsStringSync('invalid font');
    File(path).writeAsStringSync(jsonEncode({
      'fonts': [
        {
          'id': 'primary',
          'src': [
            {'path': 'bad.ttf', 'format': 'truetype'},
            {'path': 'fixture.ttf', 'format': 'truetype'},
          ]
        },
      ],
      'iconDefinitions': {
        'explorer-view-icon': {'fontCharacter': r'\10fffd'},
        'files': {'fontCharacter': r'\ea87'},
        'search-view-icon': {'fontId': 'missing', 'fontCharacter': r'\ea87'},
        'unregistered-test-icon': {'fontCharacter': r'\ea87'},
      },
    }));
    final theme = await ProductIconTheme.load((
      id: _themeId,
      label: _label,
      description: null,
      root: root.path,
      path: path,
    ));
    expect(theme.glyphFor('files')?.codePoint, 0xea87);
    expect(theme.glyphFor('explorer-view-icon'), theme.glyphFor('files'));
    expect(theme.glyphFor('search-view-icon'), isNull);
    expect(theme.glyphFor('unregistered-test-icon'), isNull);
  });

  testWidgets(
      'parity-thm-08 previews, saves and reloads a local product icon theme',
      (tester) async {
    final root = _profilePath.isEmpty
        ? Directory.systemTemp.createTempSync('thm08-product-')
        : Directory(_profilePath)
      ..createSync(recursive: true);
    final fixture = _Fixture(tester, root, preserve: _profilePath.isNotEmpty);
    fixture.settings.writeAsStringSync('''{
  // retained profile setting
  "editor.tabSize": 7,
}
''');
    final original = fixture.settings.readAsBytesSync();
    await fixture.openWindow();
    fixture.expectDefaultExplorer();
    fixture.expectDefaultSearch();
    final originalRaster = native ? await fixture.readActivityIcons() : null;

    await _openPicker(tester);
    expect(find.byKey(const ValueKey('qi-Default')), findsOneWidget);
    expect(find.byKey(const ValueKey('qi-$_label')), findsNothing);
    await _press(tester, LogicalKeyboardKey.escape);

    await tester.runAsync(fixture.installThemes);
    await _openPicker(tester);
    expect(find.byKey(const ValueKey('qi-$_label')), findsOneWidget);
    expect(find.byKey(const ValueKey('qi-$_invalidLabel')), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await fixture.expectExplorerOverride();
    fixture.expectDefaultSearch();
    expect(fixture.settings.readAsBytesSync(), original);
    await _press(tester, LogicalKeyboardKey.escape);
    fixture.expectDefaultExplorer();
    expect(fixture.settings.readAsBytesSync(), original);

    await _openPicker(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);
    await fixture.expectExplorerOverride();
    expect(fixture.setting, _themeId);
    if (originalRaster != null) {
      final current = await fixture.readActivityIcons();
      expect(current.explorer.length, originalRaster.explorer.length);
      expect(current.explorer, isNot(equals(originalRaster.explorer)));
      expect(current.search, originalRaster.search);
      debugPrint(
          'parity-thm-08 Explorer raster changed; Search raster matched byte for byte');
    }
    final saved = fixture.settings.readAsStringSync();
    expect(saved, contains('// retained profile setting'));
    expect(saved, contains('"editor.tabSize": 7'));

    await fixture.openWindow();
    await fixture.expectExplorerOverride();
    fixture.expectDefaultSearch();

    await _openPicker(tester);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _wait(tester, () => fixture._defaultExplorer.evaluate().isNotEmpty);
    expect(fixture.settings.readAsStringSync(), saved);
    await _press(tester, LogicalKeyboardKey.escape);
    await fixture.expectExplorerOverride();

    fixture.settings
        .writeAsStringSync(saved.replaceFirst(_themeId, _invalidId));
    await fixture.openWindow();
    fixture.expectDefaultExplorer();
    fixture.expectDefaultSearch();
    expect(fixture.setting, _invalidId);

    fixture.settings
        .writeAsStringSync(saved.replaceFirst(_themeId, 'not-installed'));
    await fixture.openWindow();
    fixture.expectDefaultExplorer();
    fixture.expectDefaultSearch();
    expect(fixture.setting, 'not-installed');

    await _openPicker(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);
    await fixture.expectExplorerOverride();
    expect(fixture.setting, _themeId);
  }, variant: _windows);
}

class _Fixture {
  _Fixture(this.tester, this.root, {required bool preserve}) {
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    final project = Directory(path('project'))..createSync(recursive: true);
    File(p.join(project.path, 'example.txt')).writeAsStringSync('fixture\n');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      if (!preserve) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          await root.delete(recursive: true);
        });
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }
  final WidgetTester tester;
  final Directory root;
  int _window = 0;
  final _frame = GlobalKey();
  String path(String name) => p.join(root.path, name);
  File get settings => File(path('settings.json'));
  Object? get setting => (decodeJsonc(settings.readAsStringSync())
      as Map)[productIconThemeSettingKey];

  final _explorer =
      find.byKey(const ValueKey('activity-bar-item-menu-anchor-explorer'));
  final _search =
      find.byKey(const ValueKey('activity-bar-item-menu-anchor-search'));
  Finder get _defaultExplorer => find.descendant(
        of: _explorer,
        matching: find.byIcon(ProductIcons.resolve('explorer-view-icon')),
      );

  Future<void> openWindow() async {
    if (_window > 0) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(RepaintBoundary(
      key: _frame,
      child: AlulaApp(
        autoFolder: path('project'),
        sessionStore: SessionStore(path: path('session-${_window++}.json')),
        layoutStore: LayoutStore(path: path('layout.json')),
        recentHistoryPath: path('recent.json'),
        keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      ),
    ));
    await _wait(tester, () => _explorer.evaluate().isNotEmpty);
  }

  Future<void> installThemes() async {
    final profile = UserDataProfile.defaultProfile(root.path);
    final store = UserDataProfileStore(profile);
    final package = Directory(p.join(store.localExtensionsDirectory,
        'alula-parity.product-icons-test-1.0.0'));
    final themes = Directory(p.join(package.path, 'themes'))
      ..createSync(recursive: true);
    File(p.join(package.path, 'package.json')).writeAsStringSync(jsonEncode({
      'publisher': 'alula-parity',
      'name': 'product-icons-test',
      'version': '1.0.0',
      'contributes': {
        'productIconThemes': [
          {'id': _themeId, 'label': _label, 'path': './themes/valid.json'},
          {
            'id': _invalidId,
            'label': _invalidLabel,
            'path': './themes/invalid.json'
          },
        ]
      },
    }));
    final font = await rootBundle.load(_fontAsset);
    File(p.join(themes.path, 'fixture.ttf')).writeAsBytesSync(
      font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes),
    );
    File(p.join(themes.path, 'invalid.ttf'))
        .writeAsStringSync('not an OpenType font');
    for (final (name, file) in [
      ('valid', 'fixture.ttf'),
      ('invalid', 'invalid.ttf')
    ]) {
      File(p.join(themes.path, '$name.json')).writeAsStringSync(jsonEncode({
        'fonts': [
          {
            'id': 'fixture',
            'src': [
              {'path': file, 'format': 'truetype'}
            ]
          }
        ],
        'iconDefinitions': {
          'explorer-view-icon': {'fontCharacter': r'\ea87'}
        },
      }));
    }
    await store.setExtensionEnabled(
      profile.id,
      const ProfileExtensionSelection(id: _extensionId, version: '1.0.0'),
      true,
    );
  }

  Future<({List<int> explorer, List<int> search})> readActivityIcons() async {
    await tester.pumpAndSettle();
    final boundary =
        _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;

    Rect bounds(Finder row) {
      final icon = find.descendant(of: row, matching: find.byType(ProductIcon));
      final box = tester.renderObject<RenderBox>(icon);
      return box.localToGlobal(Offset.zero, ancestor: boundary) & box.size;
    }

    final explorer = bounds(_explorer);
    final search = bounds(_search);
    final frame = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final rgba =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        List<int> crop(Rect rect) => [
              for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++)
                for (var x = rect.left.ceil(); x < rect.right.floor(); x++)
                  rgba.getUint32((y * image.width + x) * 4),
            ];
        return (explorer: crop(explorer), search: crop(search));
      } finally {
        image.dispose();
      }
    });
    return frame!;
  }

  void expectDefaultExplorer() => expect(_defaultExplorer, findsOneWidget);

  void expectDefaultSearch() => expect(
      find.descendant(
        of: _search,
        matching: find.byIcon(ProductIcons.resolve('search-view-icon')),
      ),
      findsOneWidget);

  Future<void> expectExplorerOverride() async {
    final custom = find.descendant(
      of: _explorer,
      matching: find.byWidgetPredicate((widget) =>
          widget is RichText &&
          widget.text.style?.fontFamily?.startsWith('AlulaProductIcon') ==
              true &&
          widget.text.toPlainText() == String.fromCharCode(0xea87)),
    );
    await _wait(tester, () => custom.evaluate().isNotEmpty);
    expect(custom, findsOneWidget);
    expect(_defaultExplorer, findsNothing);
  }
}

Future<void> _openPicker(WidgetTester tester) async {
  await _press(tester, LogicalKeyboardKey.f1);
  await _wait(tester, () => _input.evaluate().isNotEmpty);
  await tester.enterText(_input, selectProductIconThemeCommandId);
  await _press(tester, LogicalKeyboardKey.enter);
  await _wait(tester, () => _themeInput.evaluate().isNotEmpty);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 140 && !ready(); attempt++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(ready(), isTrue);
}
