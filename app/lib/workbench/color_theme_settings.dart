import '../configuration/configuration_defaults.dart';
import '../configuration/configuration_layers.dart';
import 'bundled_color_themes.dart';
import 'generate_color_theme.dart';
import 'semantic_token_theme.dart';
import 'textmate_theme.dart';
import 'workbench_color_customizations.dart';
import 'workbench_color_values.g.dart';
import 'workbench_colors.dart';

const colorThemeSettingKey = 'workbench.colorTheme';
const colorCustomizationsSettingKey = 'workbench.colorCustomizations';
const tokenColorCustomizationsSettingKey = 'editor.tokenColorCustomizations';
const detectColorSchemeSettingKey = 'window.autoDetectColorScheme';
const detectHighContrastSettingKey = 'window.autoDetectHighContrast';

String preferredThemeSettingKey(ColorThemeKind kind) => switch (kind) {
      ColorThemeKind.light => 'workbench.preferredLightColorTheme',
      ColorThemeKind.dark => 'workbench.preferredDarkColorTheme',
      ColorThemeKind.highContrastDark =>
        'workbench.preferredHighContrastColorTheme',
      ColorThemeKind.highContrastLight =>
        'workbench.preferredHighContrastLightColorTheme',
    };

/// Read once from the resolved window layers when configuration changes.
class ColorThemeSettings {
  ColorThemeSettings.read(ConfigurationLayers settings)
      : followSystem = settings.getValue(detectColorSchemeSettingKey) == true,
        followHighContrast =
            settings.getValue(detectHighContrastSettingKey) == true,
        _customizations =
            switch (settings.getValue(colorCustomizationsSettingKey)) {
          final Map<String, Object?> customizations => customizations,
          _ => const {},
        },
        _tokenCustomizations =
            switch (settings.getValue(tokenColorCustomizationsSettingKey)) {
          final Map<String, Object?> customizations => customizations,
          _ => const {},
        },
        _semanticCustomizations =
            switch (settings.getValue(semanticTokenCustomizationsKey)) {
          final Map<String, Object?> customizations => customizations,
          _ => const {},
        },
        _values = {
          for (final key in [
            colorThemeSettingKey,
            ...ColorThemeKind.values.map(preferredThemeSettingKey),
          ])
            if (settings.getValue(key) case final String id) key: id,
        };

  final bool followSystem;
  final bool followHighContrast;
  final Map<String, String> _values;
  final Map<String, Object?> _customizations;
  final Map<String, Object?> _tokenCustomizations;
  final Map<String, Object?> _semanticCustomizations;
  WorkbenchColors? _cachedPalette;
  ({String theme, Map<String,int?> values})? _gitColors;

  Map<String,int?> gitColorsFor(String theme) {
    final cached=_gitColors;
    if (cached != null && cached.theme==theme) return cached.values;
    final values=resolveGitDecorationColors(theme,_customizations);
    _gitColors=(theme:theme,values:values);
    return values;
  }

  ({BundledColorTheme source, TextMateTheme resolved})? _cachedTextMate;
  ({BundledColorTheme source, SemanticTokenTheme resolved})? _cachedSemantic;

  TextMateTheme textMateTokensFor(BundledColorTheme source) {
    if (_cachedTextMate case final current?
        when identical(current.source, source)) {
      return current.resolved;
    }
    final resolved = TextMateTheme([
      ...source.tokenColors,
      ..._tokenColorRules(_tokenCustomizations),
      ..._tokenColorRules(
        themeScopedCustomizations(source.entry.id, _tokenCustomizations),
      ),
    ]);
    _cachedTextMate = (source: source, resolved: resolved);
    return resolved;
  }

  SemanticTokenTheme semanticTokensFor(
      BundledColorTheme source, TextMateTheme textMate) {
    if (_cachedSemantic case final current?
        when identical(current.source, source)) {
      return current.resolved;
    }
    final scoped =
        themeScopedCustomizations(source.entry.id, _tokenCustomizations);
    final legacy = scoped['semanticHighlighting'] ??
        _tokenCustomizations['semanticHighlighting'];
    final resolved = SemanticTokenTheme(
      source,
      textMate,
      customizations: _semanticCustomizations,
      legacyEnabled: legacy is bool ? legacy : null,
    );
    _cachedSemantic = (source: source, resolved: resolved);
    return resolved;
  }

  String generateDocument(BundledColorTheme source) =>
      generateColorThemeDocument(
        source,
        _customizations,
        [
          ...source.tokenColors,
          ..._tokenColorRules(_tokenCustomizations, splitGroups: true),
          ..._tokenColorRules(
            themeScopedCustomizations(source.entry.id, _tokenCustomizations),
            splitGroups: true,
          ),
        ],
      );

  String? valueFor(String key) => _values[key];

  WorkbenchColors colorsFor(ColorThemeKind? systemKind) {
    final key = systemKind == null
        ? colorThemeSettingKey
        : preferredThemeSettingKey(systemKind);
    final selected = valueFor(key);
    final fallback = ConfigurationDefaults.current.lookup(key)?.value;
    return colorsForTheme(
      workbenchColorValues.containsKey(selected)
          ? selected
          : fallback is String
              ? fallback
              : null,
    );
  }

  WorkbenchColors colorsForTheme(String? requested) {
    final id = workbenchColorValues.containsKey(requested)
        ? requested!
        : defaultWorkbenchColorTheme;
    if (_cachedPalette case final current? when current.id == id) {
      return current;
    }
    return _cachedPalette = WorkbenchColors.forTheme(
      id,
      customizations: _customizations,
    );
  }
}

// The fixed Code OSS order places the shorthand groups before textMateRules.
const textMateTokenGroupScopes = <String, List<String>>{
  'comments': ['comment', 'punctuation.definition.comment'],
  'strings': ['string', 'meta.embedded.assembly'],
  'keywords': [
    'keyword - keyword.operator',
    'keyword.control',
    'storage',
    'storage.type',
  ],
  'numbers': ['constant.numeric'],
  'types': [
    'entity.name.type',
    'entity.name.class',
    'support.type',
    'support.class'
  ],
  'functions': ['entity.name.function', 'support.function'],
  'variables': ['variable', 'entity.name.variable'],
};

Iterable<Map<String, Object?>> _tokenColorRules(
  Map<String, Object?> customizations, {
  bool splitGroups = false,
}) sync* {
  for (final MapEntry(key: group, value: scopes)
      in textMateTokenGroupScopes.entries) {
    final settings = switch (customizations[group]) {
      final String foreground when foreground.isNotEmpty => {
          'foreground': foreground,
        },
      final Map<String, Object?> value => value,
      _ => null,
    };
    if (settings == null) continue;
    if (splitGroups) {
      for (final scope in scopes) {
        yield {'scope': scope, 'settings': settings};
      }
    } else {
      yield {'scope': scopes, 'settings': settings};
    }
  }
  if (customizations['textMateRules'] case final List rules) {
    yield* rules.whereType<Map<String, Object?>>();
  }
}
