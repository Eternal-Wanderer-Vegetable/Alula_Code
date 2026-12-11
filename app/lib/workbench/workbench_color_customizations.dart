import 'dart:math' as math;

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
  final scoped = themeScopedCustomizations(theme, rules);
  final overrides = <String, String>{
    for (final entries in [rules.entries, scoped.entries])
      for (final MapEntry(:key, :value) in entries)
        if (value is String && workbenchColorRecipes.containsKey(key))
          key: value,
  };
  if (overrides.isEmpty) return const {};

  final resolver = _ColorResolver(theme, overrides);
  final base = workbenchColorValues[theme]!;
  final changed = <String, int?>{};
  for (final (index, id) in workbenchColorIds.indexed) {
    final argb = resolver.color(id)?.argb;
    if (argb != base[index]) changed[id] = argb;
  }
  return changed;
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
  _ColorResolver(String theme, this._overrides)
      : _scheme = workbenchThemeSchemes[theme]!,
        _explicit = workbenchExplicitColors[theme]!;

  final int _scheme;
  final Map<String, List<num>> _explicit;
  final Map<String, String> _overrides;
  final _resolved = <String, _Rgba?>{};
  final _resolving = <String>{};

  _Rgba? color(String id) {
    if (_resolved.containsKey(id)) return _resolved[id];
    if (!_resolving.add(id)) return null;
    final override = _overrides[id];
    final value = switch (override) {
      _defaultValue => _expression(workbenchColorRecipes[id]?[_scheme]),
      final String literal => _Rgba.fromHex(literal),
      null => _expression(_explicit[id] ?? workbenchColorRecipes[id]?[_scheme]),
    };
    _resolving.remove(id);
    return _resolved[id] = value;
  }

  _Rgba? _expression(Object? value) => switch (value) {
        [final int rgb, final num alpha] => _Rgba(rgb, alpha.toDouble()),
        final String id => color(id),
        ['alpha', final source, final num factor] =>
          _expression(source)?.withAlphaFactor(factor.toDouble()),
        ['lightness', final source, final num factor] =>
          _expression(source)?.withLightnessFactor(factor.toDouble()),
        ['oneOf', final List<Object?> choices] =>
          choices.map(_expression).whereType<_Rgba>().firstOrNull,
        ['defined', final String id, final yes, final no] =>
          _expression(_defined(id) ? yes : no),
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
