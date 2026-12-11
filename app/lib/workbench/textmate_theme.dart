import 'package:flutter/painting.dart';

typedef _ScopeMatcher = int Function(List<String> scopes);

/// The independently winning rules in the ordered tokenColors list.
typedef TextMateTokenStyle = ({
  TextStyle style,
  int? foregroundRule,
  int? fontStyleRule,
});

/// Standard Code-OSS scope resolution used for syntax capture stacks.
/// The cache belongs to one active theme and has a fixed maximum size.
class TextMateTheme {
  TextMateTheme(List<Map<String, Object?>> rules)
      : _rules = [
          for (final (index, rule) in rules.indexed)
            if (_ScopeRule.read(index, rule) case final compiled?) compiled,
        ];

  static const _maxCachedScopes = 256;
  final List<_ScopeRule> _rules;
  final _cache = <String, TextMateTokenStyle>{};

  late final TextStyle? Function(Map<String, Object?>) styleForToken =
      _styleForToken;

  TextStyle? _styleForToken(Map<String, Object?> token) {
    final scopes = token['scopes'];
    return scopes is List ? resolve(scopes.cast<String>()).style : null;
  }

  ({String selector, Color? foreground, String? fontStyle})? ruleAt(
    int? index,
    List<String> scopes,
  ) {
    if (index == null) return null;
    final rule = _rules.where((rule) => rule.index == index).firstOrNull;
    if (rule == null) return null;
    var selector = rule.selectors.first;
    var best = -1;
    for (final candidate in rule.selectors) {
      final parser = _SelectorParser(candidate);
      parser.parse(onMatch: (branch, matcher) {
        final score = matcher(scopes);
        if (score >= best) {
          selector = branch;
          best = score;
        }
      });
    }
    return (
      selector: selector,
      foreground: rule.foreground,
      fontStyle: rule.fontStyle,
    );
  }

  TextMateTokenStyle resolve(List<String> scopes) {
    final key = scopes.join(' ');
    final cached = _cache[key];
    if (cached != null) return cached;

    var foregroundScore = -1;
    var fontStyleScore = -1;
    _ScopeRule? foregroundRule;
    _ScopeRule? fontStyleRule;
    for (final rule in _rules) {
      final score = _bestScopeMatch(rule.matchers, scopes);
      if (score < 0) continue;
      if (score >= foregroundScore && rule.foreground != null) {
        foregroundScore = score;
        foregroundRule = rule;
      }
      if (score >= fontStyleScore && rule.fontStyle != null) {
        fontStyleScore = score;
        fontStyleRule = rule;
      }
    }

    final font = fontStyleRule?.fontStyle;
    final result = (
      style: TextStyle(
        color: foregroundRule?.foreground,
        fontWeight: font == null
            ? null
            : font.contains('bold')
                ? FontWeight.bold
                : FontWeight.normal,
        fontStyle: font == null
            ? null
            : font.contains('italic')
                ? FontStyle.italic
                : FontStyle.normal,
        decoration: font == null
            ? null
            : TextDecoration.combine([
                if (font.contains('underline')) TextDecoration.underline,
                if (font.contains('strikethrough')) TextDecoration.lineThrough,
              ]),
      ),
      foregroundRule: foregroundRule?.index,
      fontStyleRule: fontStyleRule?.index,
    );
    if (_cache.length < _maxCachedScopes) _cache[key] = result;
    return result;
  }
}

class _ScopeRule {
  const _ScopeRule(this.index, this.selectors, this.matchers, this.foreground,
      this.fontStyle);

  final int index;
  final List<String> selectors;
  final List<_ScopeMatcher> matchers;
  final Color? foreground;
  final String? fontStyle;

  static _ScopeRule? read(int index, Map<String, Object?> rule) {
    final selectors = switch (rule['scope']) {
      final String selector => [selector],
      final List<Object?> selectors => selectors.whereType<String>(),
      _ => const <String>[],
    };
    final settings = rule['settings'];
    if (settings is! Map) return null;
    final foreground = switch (settings['foreground']) {
      final String value when value.isNotEmpty => parseThemeTokenColor(value),
      _ => null,
    };
    final fontStyle = settings['fontStyle'];
    if (foreground == null && fontStyle is! String) return null;
    final matchers = [
      for (final selector in selectors) ..._SelectorParser(selector).parse(),
    ];
    if (matchers.isEmpty) return null;
    return _ScopeRule(
      index,
      selectors.toList(growable: false),
      matchers,
      foreground,
      fontStyle is String ? fontStyle : null,
    );
  }
}

Color parseThemeTokenColor(String value) {
  if (!value.startsWith('#') || !const {4, 5, 7, 9}.contains(value.length)) {
    return const Color(0xffff0000);
  }
  final short = value.length <= 5;
  int channel(int index) {
    final offset = 1 + (short ? index : index * 2);
    final high = int.tryParse(value[offset], radix: 16) ?? 0;
    final low = short ? high : int.tryParse(value[offset + 1], radix: 16) ?? 0;
    return high * 16 + low;
  }

  final alpha = value.length == 5 || value.length == 9 ? channel(3) : 255;
  return Color.fromARGB(alpha, channel(0), channel(1), channel(2));
}

String formatThemeTokenColor(Color color) {
  final argb = color.toARGB32();
  final alpha = argb >> 24;
  final rgb = argb & 0xffffff;
  final digits = alpha == 255
      ? rgb.toRadixString(16).padLeft(6, '0')
      : ((rgb << 8) | alpha).toRadixString(16).padLeft(8, '0');
  return '#${digits.toUpperCase()}';
}

int _bestScopeMatch(List<_ScopeMatcher> matchers, List<String> scopes) {
  var best = -1;
  for (final matcher in matchers) {
    final score = matcher(scopes);
    if (score > best) best = score;
  }
  return best;
}

int _matchScopeNames(List<String> names, List<String> scopes) {
  if (names.length > scopes.length) return -1;
  var score = -1;
  for (final name in names) {
    var index = scopes.length - 1;
    while (index >= 0 &&
        scopes[index] != name &&
        !scopes[index].startsWith('$name.')) {
      index--;
    }
    if (index < 0) return -1;
    // The pinned resolver requires every name and scores the last selector
    // name at its deepest matching scope. Dots delimit scope components.
    score = ((index + 1) << 16) + name.length;
  }
  return score;
}

class _SelectorParser {
  _SelectorParser(this._selector)
      : _tokens = _lexer.allMatches(_selector).toList(growable: false);

  static final _lexer = RegExp(r'[LR]:|[\w.:][\w.:\-]*|[,|()\-]');
  static final _name = RegExp(r'^[\w.:]');
  final String _selector;
  final List<RegExpMatch> _tokens;
  int _index = 0;

  String? get _current =>
      _index < _tokens.length ? _tokens[_index].group(0) : null;

  List<_ScopeMatcher> parse({
    void Function(String selector, _ScopeMatcher matcher)? onMatch,
  }) {
    final matchers = <_ScopeMatcher>[];
    do {
      final start = _index;
      // VS Code parses these priority markers but does not use them in
      // ColorThemeData's ordering of token theme rules.
      if (_current == 'L:' || _current == 'R:') _index++;
      if (_conjunction() case final matcher?) {
        matchers.add(matcher);
        onMatch?.call(
          _selector.substring(_tokens[start].start, _tokens[_index - 1].end),
          matcher,
        );
      }
      if (_current != ',') break;
      _index++;
    } while (_current != null);
    return matchers;
  }

  _ScopeMatcher? _conjunction() {
    final operands = <_ScopeMatcher>[];
    for (var operand = _operand(); operand != null; operand = _operand()) {
      operands.add(operand);
    }
    if (operands.isEmpty) return null;
    if (operands.length == 1) return operands.single;
    return (scopes) {
      var score = operands.first(scopes);
      for (final operand in operands.skip(1)) {
        if (score < 0) break;
        final candidate = operand(scopes);
        if (candidate < score) score = candidate;
      }
      return score;
    };
  }

  _ScopeMatcher? _operand() {
    if (_current == '-') {
      _index++;
      final matcher = _operand();
      return matcher == null ? null : (scopes) => matcher(scopes) < 0 ? 0 : -1;
    }
    if (_current == '(') {
      _index++;
      final alternatives = <_ScopeMatcher>[];
      for (var alternative = _conjunction();
          alternative != null;
          alternative = _conjunction()) {
        alternatives.add(alternative);
        if (_current != '|' && _current != ',') break;
        do {
          _index++;
        } while (_current == '|' || _current == ',');
      }
      if (_current == ')') _index++;
      return alternatives.isEmpty
          ? null
          : (scopes) => _bestScopeMatch(alternatives, scopes);
    }
    if (!_name.hasMatch(_current ?? '')) return null;
    final names = <String>[];
    do {
      names.add(_current!);
      _index++;
    } while (_name.hasMatch(_current ?? ''));
    return (scopes) => _matchScopeNames(names, scopes);
  }
}
