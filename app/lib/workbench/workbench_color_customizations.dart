import 'dart:math' as math;

import 'generated_theme_color_registry.g.dart';
import 'workbench_color_recipes.g.dart';
import 'workbench_color_values.g.dart';

const _defaultValue = 'default';
final _themeScope = RegExp(r'\[(.+?)\]');

/// Resolves the window's custom colors and returns the changes to the
/// packaged palette, including changes to registry defaults and aliases.
Map<String, int?> resolveWorkbenchColorOverrides(
  String theme,
  Map<String, Object?> rules,
) {
  if (rules.isEmpty) return const {};
  final overrides = _colorOverrides(theme, rules, workbenchColorRecipes);
  if (overrides.isEmpty) return const {};

  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    workbenchExplicitColors[theme]!,
    workbenchColorRecipes,
    overrides,
  );
  final base = workbenchColorValues[theme]!;
  final changed = <String, int?>{};
  for (final (index, id) in workbenchColorIds.indexed) {
    final argb = resolver.color(id)?.argb;
    if (argb != base[index]) changed[id] = argb;
  }
  return changed;
}

/// Resolve Git's extension colors from the full registry, including scoped
/// overrides that are outside the smaller workbench chrome palette.
Map<String,int?> resolveGitDecorationColors(String theme,Map<String,Object?> rules) {
  final resolver=_ColorResolver(workbenchThemeSchemes[theme]!,
      workbenchExplicitColors[theme]!,themeColorRecipes,
      _colorOverrides(theme,rules,themeColorRecipes));
  return Map.unmodifiable({
    for(final id in themeColorRecipes.keys)
      if (id == 'git.blame.editorDecorationForeground' ||
          id.startsWith('gitDecoration.') ||
          id.startsWith('merge.') ||
          id == 'editorOverviewRuler.currentContentForeground' ||
          id == 'editorOverviewRuler.commonContentForeground' ||
          id == 'editorOverviewRuler.incomingContentForeground' ||
          id.startsWith('scmGraph.') ||
          id.startsWith('editorGutter.added') ||
          id.startsWith('editorGutter.modified') ||
          id.startsWith('editorGutter.deleted'))
        id: resolver.color(id)?.argb,
  });
}

Map<String, int?> resolveTerminalGridColors(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules,
) {
  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    colors.isEmpty ? workbenchExplicitColors[theme]! : colors,
    themeColorRecipes,
    _colorOverrides(theme, rules, themeColorRecipes),
  );
  return {
    for (final id in themeColorRecipes.keys)
      if (id.startsWith('terminal.') || id.startsWith('terminalCursor.') ||
          id.startsWith('terminalCommandDecoration.') ||
          id == 'terminalCommandGuide.foreground' ||
          id.startsWith('terminalStickyScroll.') ||
          id == 'terminalStickyScrollHover.background' ||
          id == 'focusBorder' || id == 'panel.background' || id == 'editor.background')
        id: resolver.color(id)?.argb,
  };
}

Map<String, int?> resolveTerminalProfileColors(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules,
) {
  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    colors.isEmpty ? workbenchExplicitColors[theme]! : colors,
    themeColorRecipes,
    _colorOverrides(theme, rules, themeColorRecipes),
  );
  return {
    for (final id in themeColorRecipes.keys)
      if (id.startsWith('terminal.ansi') || id.startsWith('editorWidget.'))
        id: resolver.color(id)?.argb,
  };
}

typedef ModernActivityBarColors = ({
  int? background,
  int? border,
  int? activeBackground,
  int? activeForeground,
  int? hoverBackground,
  int? hoverForeground,
});

typedef ModernFrameColors = ({
  int? shell,
  int? border,
  int? surfaceBorder,
  ModernActivityBarColors activityBar,
});

/// Floating parts share a shell and have independent border tokens.
ModernFrameColors resolveModernFrameColors(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules, {
  required bool focused,
}) {
  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    colors.isEmpty ? workbenchExplicitColors[theme]! : colors,
    themeColorRecipes,
    _colorOverrides(theme, rules, themeColorRecipes),
  );
  final inactive =
      focused ? null : resolver.color('modernUI.inactiveShellBackground');
  final rail = resolver.color(focused
      ? 'modernActivityBar.background'
      : 'modernActivityBar.inactiveBackground');
  // Use the registry's channel rounding for translucent fills on opaque rails.
  int? itemFill(String id) => resolver.color(id)?.makeOpaque(rail).argb;
  return (
    shell: (inactive ?? resolver.color('modernUI.shellBackground'))?.argb,
    border: resolver.color('editor.border')?.argb,
    surfaceBorder: resolver.color('surface.border')?.argb,
    activityBar: (
      background: rail?.argb,
      border: resolver.color('modernActivityBar.border')?.argb,
      activeBackground: itemFill('modernActivityBarItem.activeBackground'),
      activeForeground: resolver.color('modernActivityBarItem.activeForeground')?.argb,
      hoverBackground: itemFill('modernActivityBarItem.hoverBackground'),
      hoverForeground: resolver.color('modernActivityBarItem.hoverForeground')?.argb,
    ),
  );
}

/// The connected strip has its own theme token, separate from the classic
/// strip. Resolve it from the loaded theme, including scoped customizations.
int? resolveConnectedTabsBackground(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules,
) {
  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    colors,
    themeColorRecipes,
    _colorOverrides(theme, rules, themeColorRecipes),
  );
  return resolver.color('editorGroupHeader.connectedTabsBackground')?.argb;
}

/// Modern tabs share one active foreground across groups. A legacy user
/// color takes precedence only when neither modern token was customized.
int? resolveConnectedTabForeground(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules, {
  required bool focused,
}) {
  final overrides = _colorOverrides(theme, rules, themeColorRecipes);
  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    colors.isEmpty ? workbenchExplicitColors[theme]! : colors,
    themeColorRecipes,
    overrides,
  );
  bool customized(String id) => overrides[id]?.startsWith('#') ?? false;
  const modern = 'modernEditorTab.activeForeground';
  const active = 'tab.activeForeground';
  const unfocused = 'tab.unfocusedActiveForeground';
  if (!customized(modern) &&
      !customized('modernTab.activeForeground') &&
      (customized(active) || (!focused && customized(unfocused)))) {
    return resolver.color(focused ? active : unfocused)?.argb;
  }
  return resolver.color(modern)?.argb;
}

/// A theme-provided fill suppresses the default outline, but not a border
/// explicitly set in the theme or in a scoped color customization.
({
  int? number,
  int? background,
  int? inactiveBackground,
  int? border,
  int? overviewBorder,
  int? scrollbarSlider,
  bool highContrast,
}) resolveCurrentLineColors(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules,
) {
  final scheme = workbenchThemeSchemes[theme]!;
  final resolver = _ColorResolver(
    scheme,
    colors,
    themeColorRecipes,
    _colorOverrides(theme, rules, themeColorRecipes),
  );
  final background = resolver.color('editor.lineHighlightBackground');
  const border = 'editor.lineHighlightBorder';
  return (
    number: resolver.color('editorLineNumber.activeForeground')?.argb,
    overviewBorder: resolver.color('editorOverviewRuler.border')?.argb,
    scrollbarSlider: resolver.color('scrollbarSlider.background')?.argb,
    background: background?.argb,
    inactiveBackground:
        resolver.color('editor.inactiveLineHighlightBackground')?.argb,
    border: background == null || background.alpha == 0 || resolver._defined(border)
        ? resolver.color(border)?.argb
        : null,
    highContrast: scheme >= 2,
  );
}

/// Resolve editor and overview ruler occurrences from the same theme.
Map<String, int?> resolveWordHighlightColors(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules,
) {
  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    colors,
    themeColorRecipes,
    _colorOverrides(theme, rules, themeColorRecipes),
  );
  return {
    for (final prefix in const [
      'wordHighlightText',
      'wordHighlight',
      'wordHighlightStrong',
    ]) ...{
      for (final suffix in const ['Background', 'Border'])
        '$prefix$suffix': resolver.color('editor.$prefix$suffix')?.argb,
      '${prefix}Foreground':
          resolver.color('editorOverviewRuler.${prefix}Foreground')?.argb,
    },
  };
}

/// Resolves all registered colors for the export. The first map contains
/// explicit values. The second contains registry defaults displayed as comments.
(Map<String, String>, Map<String, String?>) resolveThemeExportColors(
  String theme,
  Map<String, String> colors,
  Map<String, Object?> rules,
) {
  final resolver = _ColorResolver(
    workbenchThemeSchemes[theme]!,
    colors,
    themeColorRecipes,
    _colorOverrides(theme, rules, themeColorRecipes),
  );
  final explicit = <String, String>{};
  final inherited = <String, String?>{};
  final withoutDefaults = <String>[];
  for (final id in themeColorRecipes.keys) {
    if (themeDeprecatedColors.contains(id)) continue;
    final literal = resolver.explicitColor(id);
    if (literal != null) {
      explicit[id] = literal.hex;
    } else if (resolver.color(id) case final fallback?) {
      inherited[id] = fallback.hex;
    } else {
      withoutDefaults.add(id);
    }
  }
  inherited.addEntries(withoutDefaults.map((id) => MapEntry(id, null)));
  return (explicit, inherited);
}

Map<String, String> _colorOverrides(
  String theme,
  Map<String, Object?> rules,
  Map<String, List<Object?>> recipes,
) {
  final scoped = themeScopedCustomizations(theme, rules);
  return {
    for (final entries in [rules.entries, scoped.entries])
      for (final MapEntry(:key, :value) in entries)
        if (value is String && recipes.containsKey(key)) key: value,
  };
}

/// Resolves exact and wildcard theme groups in settings declaration order.
Map<String, Object?> themeScopedCustomizations(
  String theme,
  Map<String, Object?> rules,
) {
  final scoped = <String, Object?>{};
  for (final MapEntry(:key, :value) in rules.entries) {
    if (value is! Map || !key.startsWith('[') || !key.endsWith(']')) {
      continue;
    }
    for (final match in _themeScope.allMatches(key)) {
      if (!_matchesTheme(match.group(1)!, theme)) continue;
      for (final MapEntry(key: id, value: override) in value.entries) {
        if (id is! String || !_isTruthy(override)) continue;
        final previous = scoped[id];
        scoped[id] = previous is List && override is List
            ? <Object?>[...previous, ...override]
            : override;
      }
    }
  }
  return scoped;
}

bool _isTruthy(Object? value) => switch (value) {
      null || false || '' || 0 => false,
      final double number => !number.isNaN,
      _ => true,
    };

bool _matchesTheme(String pattern, String theme) {
  if (pattern == theme || pattern == '*') return true;
  final prefixWildcard = pattern.startsWith('*');
  final suffixWildcard = pattern.endsWith('*');
  if (prefixWildcard && suffixWildcard) {
    return theme.contains(pattern.substring(1, pattern.length - 1));
  }
  if (prefixWildcard) return theme.endsWith(pattern.substring(1));
  if (suffixWildcard) {
    return theme.startsWith(pattern.substring(0, pattern.length - 1));
  }
  return false;
}

class _ColorResolver {
  _ColorResolver(this._scheme, this._explicit, this._recipes, this._overrides);

  final int _scheme;
  final Map<String, Object?> _explicit;
  final Map<String, List<Object?>> _recipes;
  final Map<String, String> _overrides;
  final _resolved = <String, _Rgba?>{};
  final _resolving = <String>{};

  _Rgba? explicitColor(String id) => switch (_overrides[id]) {
        _defaultValue => null,
        final String literal => _Rgba.fromHex(literal),
        null => _expression(_explicit[id]),
      };

  _Rgba? color(String id) {
    if (_resolved.containsKey(id)) return _resolved[id];
    if (!_resolving.add(id)) return null;
    final value = explicitColor(id) ?? _expression(_recipes[id]?[_scheme]);
    _resolving.remove(id);
    return _resolved[id] = value;
  }

  _Rgba? _expression(Object? value) => switch (value) {
        [final int rgb, final num alpha] => _Rgba(rgb, alpha.toDouble()),
        final String literal when literal.startsWith('#') =>
          _Rgba.fromHex(literal),
        final String id => color(id),
        ['alpha', final source, final num factor] =>
          _expression(source)?.withAlphaFactor(factor.toDouble()),
        ['lightness', final source, final num factor] =>
          _expression(source)?.withLightnessFactor(factor.toDouble()),
        ['oneOf', final List<Object?> choices] =>
          choices.map(_expression).whereType<_Rgba>().firstOrNull,
        ['defined', final String id, final yes, final no] =>
          _expression(_defined(id) ? yes : no),
        ['opaque', final source, final background] =>
          _expression(source)?.makeOpaque(_expression(background)),
        [
          'lessProminent',
          final source,
          final background,
          final num factor,
          final num opacity
        ] =>
          _expression(source)?.lessProminent(
            _expression(background),
            factor.toDouble(),
            opacity.toDouble(),
          ),
        ['mix', final first, final second, final num factor] =>
          (_expression(first) ?? _Rgba.transparent).mix(
            _expression(second) ?? _Rgba.transparent,
            factor.toDouble(),
          ),
        _ => null,
      };

  bool _defined(String id) {
    final override = _overrides[id];
    return override == null
        ? _explicit.containsKey(id)
        : override != _defaultValue;
  }
}

typedef _Hsl = ({int hue, double saturation, double lightness});

double _roundUnit(double value) => (value.clamp(0, 1) * 1000).round() / 1000;

/// Code-OSS quantizes HSL and alpha before converting to display bytes.
class _Rgba {
  const _Rgba(this.rgb, this.alpha, [this._hsl]);

  factory _Rgba.fromHex(String value) {
    if (!value.startsWith('#') || !const {4, 5, 7, 9}.contains(value.length)) {
      return const _Rgba(0xff0000, 1);
    }
    final shorthand = value.length <= 5;
    int channel(int start) {
      final offset = 1 + (shorthand ? start : start * 2);
      final first = int.tryParse(value[offset], radix: 16) ?? 0;
      final second =
          shorthand ? first : int.tryParse(value[offset + 1], radix: 16) ?? 0;
      return (first << 4) | second;
    }

    final rgb = (channel(0) << 16) | (channel(1) << 8) | channel(2);
    final alpha = value.length == 5 || value.length == 9 ? channel(3) : 255;
    return _Rgba(rgb, _roundUnit(alpha / 255));
  }

  final int rgb;
  final double alpha;
  final _Hsl? _hsl;

  int get argb => ((alpha * 255).round() << 24) | rgb;
  static const transparent = _Rgba(0, 0);

  String get hex {
    final digits = rgb.toRadixString(16).padLeft(6, '0');
    final opacity = (alpha * 255).round();
    if (opacity == 255) return '#$digits';
    return '#$digits${opacity.toRadixString(16).padLeft(2, '0')}';
  }

  _Rgba mix(_Rgba other, double ratio) {
    final factor = ratio.clamp(0.0, 1.0);
    int channel(int shift) {
      final from = (rgb >> shift) & 0xff;
      final to = (other.rgb >> shift) & 0xff;
      return (from + (to - from) * factor).toInt();
    }

    return _Rgba(
      (channel(16) << 16) | (channel(8) << 8) | channel(0),
      _roundUnit(alpha + (other.alpha - alpha) * factor),
    );
  }

  _Rgba makeOpaque(_Rgba? background) {
    if (background == null || background.alpha != 1 || alpha == 1) {
      return this;
    }
    return _Rgba(background.mix(this, alpha).rgb, 1);
  }

  double _luminance() {
    double linear(int shift) {
      final value = ((rgb >> shift) & 0xff) / 255;
      return value <= .03928
          ? value / 12.92
          : math.pow((value + .055) / 1.055, 2.4).toDouble();
    }

    final sum = .2126 * linear(16) + .7152 * linear(8) + .0722 * linear(0);
    return (sum * 10000).roundToDouble() / 10000;
  }

  _Rgba lessProminent(_Rgba? background, double factor, double opacity) {
    if (background == null) return withAlphaFactor(factor * opacity);
    final source = _luminance();
    final target = background._luminance();
    if (source == target) return withAlphaFactor(opacity);
    final strength = factor == 0 ? .5 : factor;
    final lightness = source < target
        ? strength * (target - source) / target
        : -strength * (source - target) / source;
    return withLightnessFactor(lightness).withAlphaFactor(opacity);
  }

  _Rgba withAlphaFactor(double factor) =>
      _Rgba(rgb, _roundUnit(alpha * factor));

  _Rgba withLightnessFactor(double factor) {
    final (:hue, :saturation, :lightness) = _hsl ?? _toHsl();
    final light = _roundUnit(lightness + lightness * factor);
    final hsl = (hue: hue, saturation: saturation, lightness: light);
    if (saturation == 0) {
      return _Rgba((light * 255).round() * 0x010101, alpha, hsl);
    }
    final q = light < 0.5
        ? light * (1 + saturation)
        : light + saturation - light * saturation;
    final p = 2 * light - q;
    int channel(double t) {
      if (t < 0) t += 1;
      if (t > 1) t -= 1;
      final value = switch (t) {
        < 1 / 6 => p + (q - p) * 6 * t,
        < 1 / 2 => q,
        < 2 / 3 => p + (q - p) * (2 / 3 - t) * 6,
        _ => p,
      };
      return (value * 255).round();
    }

    final h = hue / 360;
    final color =
        (channel(h + 1 / 3) << 16) | (channel(h) << 8) | channel(h - 1 / 3);
    return _Rgba(color, alpha, hsl);
  }

  _Hsl _toHsl() {
    final r = ((rgb >> 16) & 0xff) / 255;
    final g = ((rgb >> 8) & 0xff) / 255;
    final b = (rgb & 0xff) / 255;
    final high = math.max(r, math.max(g, b));
    final low = math.min(r, math.min(g, b));
    final lightness = (low + high) / 2;
    final chroma = high - low;
    if (chroma == 0) {
      return (hue: 0, saturation: 0, lightness: _roundUnit(lightness));
    }
    final hue = high == r
        ? (g - b) / chroma + (g < b ? 6 : 0)
        : high == g
            ? (b - r) / chroma + 2
            : (r - g) / chroma + 4;
    final saturation =
        chroma / (lightness <= 0.5 ? 2 * lightness : 2 - 2 * lightness);
    return (
      hue: (hue * 60).round(),
      saturation: _roundUnit(saturation),
      lightness: _roundUnit(lightness),
    );
  }
}
