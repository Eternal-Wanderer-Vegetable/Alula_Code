import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/bundled_color_themes.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _defaults = {
  ColorThemeKind.light: 'Light 2026',
  ColorThemeKind.dark: 'Dark 2026',
  ColorThemeKind.highContrastDark: 'Default High Contrast',
  ColorThemeKind.highContrastLight: 'Default High Contrast Light',
};

const _ids = {
  'Abyss',
  'Light 2026',
  'Dark 2026',
  'Dark+',
  'Dark Modern',
  'Light+',
  'Light Modern',
  'Visual Studio Dark',
  'Visual Studio Light',
  'Default High Contrast',
  'Default High Contrast Light',
  'Kimbie Dark',
  'Monokai',
  'Monokai Dimmed',
  'Quiet Light',
  'Red',
  'Solarized Dark',
  'Solarized Light',
  'Tomorrow Night Blue',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  bundledColorThemeTests();
}

void bundledColorThemeTests({bool packagedOnly = false}) {
  testWidgets('parity-thm-01 all fixed color themes load from bundled assets',
      (tester) async {
    await tester.runAsync(() async {
      final catalog = await ColorThemeCatalog.read();
      expect(catalog.sourceRef, '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
      expect(catalog.themes.keys.toSet(), _ids);
      expect(catalog.defaults, _defaults);
      expect(
          catalog.themes['Visual Studio Dark']?.label, 'Dark (Visual Studio)');
      expect(catalog.themes['Default High Contrast Light']?.label,
          'Light High Contrast');
      for (final id in catalog.themes.keys) {
        final theme = await catalog.loadTheme(id);
        expect(theme.entry, catalog.themes[id]);
        expect(theme.colors, isNotEmpty, reason: id);
        expect(theme.tokenColors, isNotEmpty, reason: id);
      }
      final dark = await catalog.loadTheme('Dark 2026');
      expect(dark.sourcePaths, [
        'theme-defaults/themes/2026-dark.json',
        'theme-defaults/themes/dark_modern.json',
        'theme-defaults/themes/dark_plus.json',
        'theme-defaults/themes/dark_vs.json',
      ]);
      expect(dark.colors, hasLength(324));
      expect(dark.colors['editor.background'], '#121314');
      expect(dark.colors['editor.foreground'], '#bbbebf');
      expect(dark.tokenColors, hasLength(118));
      expect(dark.tokenColors.last['scope'], 'token.debug-token');
      expect(dark.semanticHighlighting, isTrue);
      expect(
        dark.semanticTokenColors
            .where((rule) => rule.selector == 'newOperator')
            .map((rule) => rule.foreground),
        ['#d4d4d4', '#c586c0'],
      );
    });
  });

  if (packagedOnly) return;

  test('parity-thm-01 reports a bad asset with its theme ID and source path',
      () async {
    final catalog = await ColorThemeCatalog.read(
        assets: _TestThemeBundle({
      'missing': '{"include": "./not-found.json"}',
      'broken': '{"include": "./invalid.json"}',
      'invalid': '{ "colors": [ }',
      'cycle': '{"include": "./cycle.json"}',
      'dark': '{"colors": {"editor.background": "#123"}}',
    }));
    await expectLater(
      catalog.loadTheme('missing'),
      _loadError('missing', 'theme/themes/not-found.json'),
    );
    await expectLater(
      catalog.loadTheme('broken'),
      _loadError('broken', 'theme/themes/invalid.json'),
    );
    await expectLater(
      catalog.loadTheme('cycle'),
      _loadError('cycle', 'theme/themes/cycle.json'),
    );
    final valid = await catalog.loadTheme('dark');
    expect(valid.colors['editor.background'], '#112233');
  });

  test(
      'parity-thm-01 applies base then child rules and can restore a default color',
      () async {
    final catalog = await ColorThemeCatalog.read(
        assets: _TestThemeBundle({
      'dark': '''
        {
          "include": "./base.json",
          "colors": {"editor.background": "#fff", "editor.foreground": "default",},
          "tokenColors": [{"scope": "entity.name", "settings": {"fontStyle": "italic"}}],
          "semanticTokenColors": {"class.static.declaration:dart": {"italic": true}},
        }
        ''',
      'base': '''
        {
          "colors": {"editor.background": "#222", "editor.foreground": "#ddd"},
          "tokenColors": [{"scope": "entity.name", "settings": {"foreground": "#555"}}],
          "semanticHighlighting": true,
          "semanticTokenColors": {"class.declaration.static:dart": {"foreground": "#fff8", "fontStyle": "bold"}}
        }
        ''',
    }));
    final theme = await catalog.loadTheme('dark');
    expect(theme.colors, {'editor.background': '#ffffff'});
    expect(theme.tokenColors.map((rule) => rule['settings']), [
      {'foreground': '#555'},
      {'fontStyle': 'italic'},
    ]);
    expect(theme.semanticTokenColors.map((rule) => rule.selector),
        ['class.declaration.static:dart', 'class.declaration.static:dart']);
    expect(theme.semanticTokenColors.first.foreground, '#ffffff88');
    expect(theme.semanticTokenColors.first.bold, isTrue);
    expect(theme.semanticTokenColors.last.foreground, isNull);
    expect(theme.semanticTokenColors.last.italic, isTrue);
    expect(theme.semanticHighlighting, isTrue);
  });

  final materialized = Platform.environment['ALULA_THM01_MATERIALIZED'];
  final packaged = Platform.environment['ALULA_THM01_PACKAGED'];
  if (materialized != null && packaged != null) {
    testWidgets('parity-thm-01 matches packaged catalog and every pinned rule',
        (tester) async {
      await tester.runAsync(() async {
        final runtime = jsonDecode(await File(packaged).readAsString())
            as Map<String, Object?>;
        final pinned = jsonDecode(await File(materialized).readAsString())
            as Map<String, Object?>;
        final catalog = await ColorThemeCatalog.read();
        final metadata = {
          for (final row in runtime['themes'] as List)
            (row as Map)['id'] as String: row,
        };
        final built = {
          for (final row in pinned['themes'] as List)
            (row as Map)['id'] as String: row,
        };
        final resolved = {
          for (final row in pinned['snapshots'] as List)
            (row as Map)['id'] as String: row,
        };
        expect(
          catalog.themes.keys.toSet().difference(metadata.keys.toSet()),
          isEmpty,
        );
        expect(metadata.keys.toSet().difference(catalog.themes.keys.toSet()),
            isEmpty);
        expect({
          for (final entry in catalog.defaults.entries)
            entry.key.id: entry.value
        }, runtime['defaults']);
        expect(
            runtime['selectedDefault'], catalog.defaults[ColorThemeKind.dark]);
        for (final id in catalog.themes.keys) {
          final theme = await catalog.loadTheme(id);
          final row = theme.entry;
          expect({
            'id': row.id,
            'label': row.label,
            'path': row.path,
            'uiTheme': row.kind.id,
          }, metadata[id], reason: id);
          expect(row.runtimeId, built[id]!['runtimeId'], reason: id);
          final snapshot = resolved[id]!;
          expect(theme.sourcePaths, snapshot['paths'], reason: id);
          expect(theme.colors, snapshot['colors'], reason: id);
          expect(theme.tokenColors, snapshot['tokenColors'], reason: id);
          expect(
            theme.semanticTokenColors
                .map((rule) => {
                      'selector': rule.selector,
                      'foreground': rule.foreground,
                      'bold': rule.bold,
                      'underline': rule.underline,
                      'strikethrough': rule.strikethrough,
                      'italic': rule.italic,
                    })
                .toList(),
            snapshot['semanticTokenColors'],
            reason: id,
          );
          expect(theme.semanticHighlighting, snapshot['semanticHighlighting'],
              reason: id);
        }
      });
    });
  }
}

Matcher _loadError(String id, String path) =>
    throwsA(isA<ColorThemeLoadException>()
        .having((error) => error.themeId, 'theme ID', id)
        .having((error) => error.path, 'source path', path));

class _TestThemeBundle extends CachingAssetBundle {
  _TestThemeBundle(this.themeFiles);

  final Map<String, String> themeFiles;

  @override
  Future<ByteData> load(String key) async {
    if (key == bundledColorThemeCatalog) {
      return _data(jsonEncode({
        'sourceRef': 'fixture',
        'defaults': {
          'vs': 'light',
          'vs-dark': 'dark',
          'hc-black': 'hc-dark',
          'hc-light': 'hc-light',
        },
        'themes': [
          for (final (id, uiTheme) in [
            ('light', 'vs'),
            ('dark', 'vs-dark'),
            ('hc-dark', 'hc-black'),
            ('hc-light', 'hc-light'),
            ('missing', 'vs-dark'),
            ('broken', 'vs-dark'),
            ('cycle', 'vs-dark'),
          ])
            {
              'id': id,
              'runtimeId': '$uiTheme fixture-$id',
              'label': id,
              'uiTheme': uiTheme,
              'path': 'theme/themes/$id.json',
            },
        ],
      }));
    }

    for (final entry in themeFiles.entries) {
      if (key ==
          '$bundledColorThemeDirectory/theme--themes--${entry.key}.json') {
        return _data(entry.value);
      }
    }
    throw FlutterError('Missing asset $key');
  }

  ByteData _data(String text) =>
      ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
}
