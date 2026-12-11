import 'dart:convert';

import 'bundled_color_themes.dart';
import 'textmate_theme.dart';
import 'workbench_color_customizations.dart';

/// Serializes the pinned developer command's JSONC document.
String generateColorThemeDocument(
  BundledColorTheme theme,
  Map<String, Object?> colorCustomizations,
  Iterable<Map<String, Object?>> tokenRules,
) {
  final (explicit, inherited) = resolveThemeExportColors(
    theme.entry.id,
    theme.colors,
    colorCustomizations,
  );
  final type = switch (theme.entry.kind) {
    ColorThemeKind.light => 'light',
    ColorThemeKind.dark => 'dark',
    ColorThemeKind.highContrastDark => 'hcDark',
    ColorThemeKind.highContrastLight => 'hcLight',
  };

  final tokens = [
    for (final rule in tokenRules)
      if (_exportRule(rule) case final token?) token,
  ];
  if (!tokens.any((rule) => rule['scope'] == 'token.info-token')) {
    final isLight = theme.entry.kind == ColorThemeKind.light ||
        theme.entry.kind == ColorThemeKind.highContrastLight;
    final isContrastDark = theme.entry.kind == ColorThemeKind.highContrastDark;
    final defaultTokens = {
      'info': isLight ? '#316BCD' : '#6796E6',
      'warn': isContrastDark ? '#008000' : '#CD9731',
      'error': isContrastDark ? '#FF0000' : (isLight ? '#CD3131' : '#F44747'),
      'debug': isLight ? '#800080' : '#B267E6',
    };
    tokens.addAll([
      for (final MapEntry(:key, :value) in defaultTokens.entries)
        {
          'scope': 'token.$key-token',
          'settings': {'foreground': value},
        },
    ]);
  }

  final contents = const JsonEncoder.withIndent('\t').convert({
    r'$schema': 'vscode://schemas/color-theme',
    'type': type,
    'colors': {
      ...explicit,
      for (final MapEntry(:key, :value) in inherited.entries) '__$key': value,
    },
    // The fixed command exports TextMate rules. Semantic highlighting and
    // semantic rules stay in settings.
    'tokenColors': tokens,
  });
  return contents.replaceAll(RegExp(r'^\t\t"__', multiLine: true), '\t\t//"');
}

Map<String, Object?>? _exportRule(Map<String, Object?> rule) {
  final scope = rule['scope'];
  final style = rule['settings'];
  if (style is! Map ||
      (scope is! List && (scope is! String || scope.isEmpty))) {
    return null;
  }
  return {
    'scope': scope,
    'settings': {
      for (final key in ['foreground', 'background'])
        if (style[key] case final String value when isThemeHexColor(value))
          key: formatThemeTokenColor(parseThemeTokenColor(value)),
      for (final key in ['fontStyle', 'fontSize', 'fontFamily', 'lineHeight'])
        if (style[key] case final Object value) key: value,
    },
  };
}
