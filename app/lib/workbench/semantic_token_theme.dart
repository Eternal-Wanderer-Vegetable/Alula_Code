import 'package:flutter/painting.dart';

import '../editor/editor_highlight_tokens.dart';
import 'bundled_color_themes.dart';
import 'semantic_token_scopes.g.dart';
import 'textmate_theme.dart';
import 'workbench_color_customizations.dart';

const semanticTokenCustomizationsKey =
    'editor.semanticTokenColorCustomizations';
const semanticHighlightingEnabledKey = 'editor.semanticHighlighting.enabled';

typedef _Style = ({
  Color? foreground,
  bool? bold,
  bool? italic,
  bool? underline,
  bool? strikethrough,
});

/// Resolves the provider's already decoded token classifications. The wire kind
/// uses the same dot-separated type and modifier syntax as theme selectors.
class SemanticTokenTheme {
  factory SemanticTokenTheme(
    BundledColorTheme theme,
    TextMateTheme textMate, {
    Map<String, Object?> customizations = const {},
    bool? legacyEnabled,
  }) {
    final scoped = themeScopedCustomizations(theme.entry.id, customizations);
    final enabled = scoped['enabled'] ?? customizations['enabled'];
    return SemanticTokenTheme._(
      enabled is bool ? enabled : legacyEnabled ?? theme.semanticHighlighting,
      textMate,
      [
        ...theme.semanticTokenColors.map(
          (rule) => _SemanticRule(rule, 'Color theme'),
        ),
        ..._readRules(customizations['rules']),
        ..._readRules(scoped['rules']),
      ],
    );
  }

  SemanticTokenTheme._(this.enabled, this._textMate, this._rules);

  final bool enabled;
  final TextMateTheme _textMate;
  final List<_SemanticRule> _rules;
  final _styles = <(String, String), _Style>{};
  final _tokenStylers =
      <(String, bool), TextStyle Function(Map<String, Object?>)>{};

  TextStyle Function(Map<String, Object?>) styleForLanguage(
    String language, {
    bool layered = false,
  }) {
    final key = (language, layered);
    final cached = _tokenStylers[key];
    if (cached != null) return cached;
    TextStyle styleForToken(Map<String, Object?> token) {
      if (layered && !token.containsKey(semanticSyntaxFallbackKey)) {
        return _textMate.styleForToken(token) ?? const TextStyle();
      }
      final lexical = token[semanticSyntaxFallbackKey] as Map<String, Object?>?;
      final syntax = lexical == null ? null : _textMate.styleForToken(lexical);
      return _toTextStyle(_resolve(token['kind'] as String? ?? '', language),
          fallback: syntax);
    }

    if (_tokenStylers.length < 16) _tokenStylers[key] = styleForToken;
    return styleForToken;
  }

  TextStyle resolve(String kind, String language) =>
      _toTextStyle(_resolve(kind, language));

  /// Semantic style contributors in the inspector's property order.
  Map<String, List<String>> matchedRules(String kind, String language) {
    final properties = <String, String>{};
    final style = _resolve(kind, language, definitions: properties);
    final rules = <String, List<String>>{};
    for (final (property, value) in [
      (
        'foreground',
        style.foreground == null
            ? null
            : formatThemeTokenColor(style.foreground!).toLowerCase()
      ),
      ('bold', style.bold),
      ('italic', style.italic),
      ('underline', style.underline),
      ('strikethrough', style.strikethrough),
    ]) {
      final selector = properties[property];
      if (selector != null) (rules['$selector - $value'] ??= []).add(property);
    }
    return rules;
  }

  _Style _resolve(String kind, String language,
      {Map<String, String>? definitions}) {
    final key = (kind, language);
    if (_styles[key] case final cached? when definitions == null) return cached;
    final parts = kind.split('.');
    final type = parts.first;
    final modifiers = parts.skip(1).toSet();
    final explicit = _Cascade();
    for (final rule in _rules) {
      final score = rule.selector.match(type, modifiers, language);
      if (score >= 0) {
        explicit.add(
            rule.style, score, definitions == null ? null : rule.source);
      }
    }

    final fallback = _Cascade();
    if (!explicit.complete) {
      for (final (selector, probes) in _defaultProbes) {
        final score = selector.match(type, modifiers, language);
        if (score < 0) continue;
        for (final scopes in probes) {
          final match = _textMate.resolve(scopes);
          if (match.foregroundRule == null && match.fontStyleRule == null) {
            continue;
          }
          final style = match.style;
          final decoration = style.decoration;
          fallback.add((
            foreground: style.color,
            bold: style.fontWeight == null
                ? null
                : style.fontWeight == FontWeight.bold,
            italic: style.fontStyle == null
                ? null
                : style.fontStyle == FontStyle.italic,
            underline: decoration?.contains(TextDecoration.underline),
            strikethrough: decoration?.contains(TextDecoration.lineThrough),
          ), score, definitions == null ? null : scopes.join(' '));
          break;
        }
      }
    }

    final result = (
      foreground: explicit.foreground.value ?? fallback.foreground.value,
      bold: explicit.bold.value ?? fallback.bold.value,
      italic: explicit.italic.value ?? fallback.italic.value,
      underline: explicit.underline.value ?? fallback.underline.value,
      strikethrough:
          explicit.strikethrough.value ?? fallback.strikethrough.value,
    );
    if (definitions != null) {
      for (final (property, source) in [
        (
          'foreground',
          explicit.foreground.source ?? fallback.foreground.source
        ),
        ('bold', explicit.bold.source ?? fallback.bold.source),
        ('italic', explicit.italic.source ?? fallback.italic.source),
        ('underline', explicit.underline.source ?? fallback.underline.source),
        (
          'strikethrough',
          explicit.strikethrough.source ?? fallback.strikethrough.source
        ),
      ]) {
        if (source != null) definitions[property] = source;
      }
    } else if (_styles.length < 256) {
      _styles[key] = result;
    }
    return result;
  }
}

TextStyle _toTextStyle(_Style semantic, {TextStyle? fallback}) {
  final decoration = fallback?.decoration;
  final underline =
      semantic.underline ?? decoration?.contains(TextDecoration.underline);
  final strike = semantic.strikethrough ??
      decoration?.contains(TextDecoration.lineThrough);
  return (fallback ?? const TextStyle()).copyWith(
    color: semantic.foreground,
    fontWeight: switch (semantic.bold) {
      true => FontWeight.bold,
      false => FontWeight.normal,
      null => null,
    },
    fontStyle: switch (semantic.italic) {
      true => FontStyle.italic,
      false => FontStyle.normal,
      null => null,
    },
    decoration: underline == null && strike == null
        ? null
        : TextDecoration.combine([
            if (underline == true) TextDecoration.underline,
            if (strike == true) TextDecoration.lineThrough,
          ]),
  );
}

Iterable<_SemanticRule> _readRules(Object? raw) sync* {
  if (raw is! Map<String, Object?>) return;
  for (final MapEntry(:key, :value) in raw.entries) {
    try {
      final rule = parseSemanticTokenColorRule(key, value, bundled: false);
      if (rule != null) yield _SemanticRule(rule, 'User settings');
    } on FormatException {
      // Ignore malformed selectors without removing other user rules.
    }
  }
}

class _SemanticRule {
  _SemanticRule(SemanticTokenColorRule rule, String origin)
      : source = '$origin: ${rule.selector}',
        selector = _Selector(rule.selector),
        style = (
          foreground: rule.foreground == null
              ? null
              : parseThemeTokenColor(rule.foreground!),
          bold: rule.bold,
          italic: rule.italic,
          underline: rule.underline,
          strikethrough: rule.strikethrough,
        );

  final String source;
  final _Selector selector;
  final _Style style;
}

class _Selector {
  factory _Selector(String value) {
    final qualified = value.split(':');
    final kind = qualified.first.split('.');
    return _Selector._(
      kind.first,
      kind.sublist(1),
      qualified.length == 2 ? qualified.last : null,
    );
  }

  const _Selector._(this.type, this.modifiers, this.language);

  final String type;
  final List<String> modifiers;
  final String? language;

  int match(
      String actualType, Set<String> actualModifiers, String actualLanguage) {
    if (language != null && language != actualLanguage) return -1;
    var score = language == null ? 0 : 10;
    if (type != '*') {
      var current = actualType;
      var typeScore = 100;
      while (current != type) {
        final supertype = semanticTokenSupertypes[current];
        if (supertype == null) return -1;
        current = supertype;
        typeScore--;
      }
      score += typeScore;
    }
    if (!modifiers.every(actualModifiers.contains)) return -1;
    return score + modifiers.length * 100;
  }
}

final _defaultProbes = [
  for (final (selector, scopes) in semanticTokenDefaultScopes)
    (_Selector(selector), scopes),
];

class _Cascade {
  final foreground = _StyleField<Color>();
  final bold = _StyleField<bool>();
  final italic = _StyleField<bool>();
  final underline = _StyleField<bool>();
  final strikethrough = _StyleField<bool>();

  bool get complete =>
      foreground.value != null &&
      bold.value != null &&
      italic.value != null &&
      underline.value != null &&
      strikethrough.value != null;

  void add(_Style style, int score, String? source) {
    foreground.apply(style.foreground, score, source);
    bold.apply(style.bold, score, source);
    italic.apply(style.italic, score, source);
    underline.apply(style.underline, score, source);
    strikethrough.apply(style.strikethrough, score, source);
  }
}

class _StyleField<T> {
  T? value;
  String? source;
  int _score = -1;

  void apply(T? candidate, int score, String? candidateSource) {
    if (candidate == null || score < _score) return;
    value = candidate;
    source = candidateSource;
    _score = score;
  }
}
