import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Workbench context values and shared when-clause evaluation for commands,
/// menus, and keybindings.
class ContextKeyService extends ChangeNotifier {
  ContextKeyService({Map<String, bool Function()> booleanReaders = const {}})
      : _booleanReaders = Map.of(booleanReaders);

  final Map<String, bool Function()> _booleanReaders;
  final Map<String, Object?> _values = {};
  final Map<String, _ContextPredicate?> _compiled = {};
  static const _maxCachedExpressions = 256;

  static FormatException? validationError(String expression) {
    if (expression.trim().isEmpty) return null;
    try {
      _ContextExpressionParser(expression).parse();
      return null;
    } on FormatException catch (error) {
      return error;
    }
  }

  /// Whether the default condition falls entirely within a removal condition.
  static bool isIncludedIn(
    String? condition,
    String? removal,
    TargetPlatform platform,
  ) {
    if (removal == null) return true;
    final constants = {
      'isMac': platform == TargetPlatform.macOS,
      'isMacNative': platform == TargetPlatform.macOS && !kIsWeb,
      'isWindows': platform == TargetPlatform.windows,
      'isLinux': platform == TargetPlatform.linux,
      'isWeb': kIsWeb,
    };
    try {
      final target = _normalizedCondition(removal, constants);
      if (target == null) return false;
      if (target.any((term) => term.isEmpty)) return true;
      final original = _normalizedCondition(condition, constants);
      if (original == null) return false;
      if (original.isEmpty) return true;
      if (original.length > 1) {
        // The fixed resolver requires each whole OR branch to be present.
        return target.length > 1 &&
            original
                .every((term) => target.any((other) => setEquals(term, other)));
      }
      final term = original.single;
      if (term.isEmpty) return false;
      return target.any(term.containsAll);
    } on FormatException {
      return false;
    }
  }

  static List<Set<_ContextAtom>>? _normalizedCondition(
    String? expression,
    Map<String, bool> constants,
  ) =>
      expression == null || expression.trim().isEmpty
          ? [<_ContextAtom>{}]
          : _ContextExpressionParser(expression).parse().disjunction(constants);

  Object? _readValue(String key) =>
      _booleanReaders[key]?.call() ??
      (_values.containsKey(key) ? _values[key] : _missing);

  Object? operator [](String key) =>
      _booleanReaders[key]?.call() ?? _values[key];

  void setValue(String key, Object? value) {
    if (_values.containsKey(key) && _values[key] == value) return;
    _values[key] = value;
    notifyListeners();
  }

  void setValues(Map<String, Object?> values) {
    var changed = false;
    for (final entry in values.entries) {
      if (!_values.containsKey(entry.key) ||
          _values[entry.key] != entry.value) {
        _values[entry.key] = entry.value;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  bool matches(
    String? expression, {
    Map<String, Object?> overrides = const {},
  }) {
    if (expression == null || expression.trim().isEmpty) return true;
    if (!_compiled.containsKey(expression)) {
      if (_compiled.length == _maxCachedExpressions) {
        _compiled.remove(_compiled.keys.first);
      }
      try {
        _compiled[expression] = _ContextExpressionParser(expression).parse();
      } on FormatException {
        _compiled[expression] = null;
      }
    }
    final read = overrides.isEmpty
        ? _readValue
        : (String key) =>
            overrides.containsKey(key) ? overrides[key] : _readValue(key);
    return _compiled[expression]?.call(read) ?? false;
  }

  @override
  void dispose() {
    _booleanReaders.clear();
    _values.clear();
    _compiled.clear();
    super.dispose();
  }
}

const _missing = Object();
typedef _ReadContextValue = Object? Function(String);
typedef _ContextEvaluator = bool Function(_ReadContextValue);
typedef _ContextAtom = ({
  String key,
  String operation,
  Object? operand,
  bool negated,
});

sealed class _ContextPredicate {
  bool call(_ReadContextValue read);

  /// Expands only for removal comparison. An oversized expression is
  /// evaluated normally during dispatch and left in place during removal.
  List<Set<_ContextAtom>>? disjunction(Map<String, bool> constants);
}

class _ConstantPredicate extends _ContextPredicate {
  _ConstantPredicate(this.value);
  final bool value;

  @override
  bool call(_ReadContextValue read) => value;

  @override
  List<Set<_ContextAtom>> disjunction(Map<String, bool> constants) =>
      value ? [<_ContextAtom>{}] : [];
}

class _AtomicPredicate extends _ContextPredicate {
  _AtomicPredicate(String key, String operation, Object? operand, bool negated,
      this.evaluate)
      : atom = (
          key: key,
          operation: operation,
          operand: operand,
          negated: negated
        );

  final _ContextAtom atom;
  final _ContextEvaluator evaluate;

  @override
  bool call(_ReadContextValue read) => evaluate(read);

  @override
  List<Set<_ContextAtom>> disjunction(Map<String, bool> constants) {
    final constant = constants[atom.key];
    if (constant != null) {
      final value = switch (atom.operation) {
        'truthy' => constant,
        '==' => atom.operand == '$constant',
        _ => null,
      };
      if (value != null) return value != atom.negated ? [<_ContextAtom>{}] : [];
    }
    return [
      {atom}
    ];
  }
}

class _CompoundPredicate extends _ContextPredicate {
  _CompoundPredicate(this.terms, {required this.conjunction});
  final List<_ContextPredicate> terms;
  final bool conjunction;

  @override
  bool call(_ReadContextValue read) => conjunction
      ? terms.every((term) => term(read))
      : terms.any((term) => term(read));

  @override
  List<Set<_ContextAtom>>? disjunction(Map<String, bool> constants) {
    const maxTerms = 128;
    var result = conjunction ? [<_ContextAtom>{}] : <Set<_ContextAtom>>[];
    for (final term in terms) {
      final alternatives = term.disjunction(constants);
      if (alternatives == null) return null;
      if (conjunction) {
        if (alternatives.isEmpty) return [];
        if (result.length * alternatives.length > maxTerms) return null;
        result = [
          for (final left in result)
            for (final right in alternatives)
              if (!left.any((atom) => right.contains(_opposite(atom))))
                {...left, ...right},
        ];
      } else {
        if (alternatives.any((part) => part.isEmpty)) return [<_ContextAtom>{}];
        if (result.length + alternatives.length > maxTerms) return null;
        result.addAll(alternatives);
      }
    }
    final unique = <Set<_ContextAtom>>[];
    for (final term in result) {
      if (term.length == 1 &&
          unique.any((other) =>
              other.length == 1 && other.contains(_opposite(term.single)))) {
        return [<_ContextAtom>{}];
      }
      if (!unique.any((other) => setEquals(term, other))) unique.add(term);
    }
    return unique;
  }

  static _ContextAtom _opposite(_ContextAtom atom) => (
        key: atom.key,
        operation: atom.operation,
        operand: atom.operand,
        negated: !atom.negated,
      );
}

enum _TokenKind { word, quoted, regex, operator, end }

class _Token {
  const _Token(this.kind, this.text, this.offset);

  final _TokenKind kind;
  final String text;
  final int offset;
}

class _ContextExpressionParser {
  _ContextExpressionParser(this.source);

  final String source;
  int _offset = 0;
  int _depth = 0;
  late _Token _current = _nextToken();

  static final _space = RegExp(r'\s+');
  static final _operator = RegExp(r'===|!==|==|!=|=~|>=|<=|&&|\|\||[!()<>]');
  static final _word =
      RegExp(r'[a-zA-Z0-9_<>\-./\\:*?+\[\]^,#@;%"$\p{L}]+', unicode: true);
  static final _singleQuote = RegExp(r"'([^']*)'");
  static final _doubleQuote = RegExp(r'"(?:\\.|[^"\\])*"');
  static final _regex =
      RegExp(r'/(?:\\.|[^/\\\[]|\[(?:\\.|[^\\\]])*\])*/[a-zA-Z]*');

  _ContextPredicate parse() {
    final result = _parseOr(false);
    if (_current.kind != _TokenKind.end) _error('Unexpected token');
    return result;
  }

  _ContextPredicate _parseOr(bool negate) {
    final first = _parseAnd(negate);
    if (!_match('||')) return first;
    final terms = [first, _parseAnd(negate)];
    while (_match('||')) {
      terms.add(_parseAnd(negate));
    }
    return _CompoundPredicate(terms, conjunction: negate);
  }

  _ContextPredicate _parseAnd(bool negate) {
    final first = _parseTerm(negate);
    if (!_match('&&')) return first;
    final terms = [first, _parseTerm(negate)];
    while (_match('&&')) {
      terms.add(_parseTerm(negate));
    }
    return _CompoundPredicate(terms, conjunction: !negate);
  }

  _ContextPredicate _parseTerm(bool inheritedNegation) {
    final unary = _match('!');
    final negate = unary != inheritedNegation;
    if (_match('(')) {
      if (++_depth > 128) _error('Context expression nests too deeply');
      final predicate = _parseOr(negate);
      _depth--;
      if (!_match(')')) _error('Expected closing parenthesis');
      return predicate;
    }
    final token = _current;
    if (token.kind != _TokenKind.word ||
        token.text == 'in' ||
        token.text == 'not') {
      _error('Expected context key or expression');
    }
    _advance();
    if (token.text == 'true' || token.text == 'false') {
      return _ConstantPredicate((token.text == 'true') != negate);
    }
    if (unary) return _truthTest(token.text, negate);
    return _parseComparison(token.text, negate);
  }

  _ContextPredicate _truthTest(String key, bool negate) => _AtomicPredicate(
      key, 'truthy', null, negate, (read) => _truthy(read(key)) != negate);

  _ContextPredicate _parseComparison(String key, bool negate) {
    if (_match('=~')) {
      final token = _current;
      if (token.kind != _TokenKind.regex) {
        _error('Expected a regular expression');
      }
      final pattern = _parseRegex(token);
      _advance();
      return _AtomicPredicate(
        key,
        '=~',
        (
          pattern.pattern,
          pattern.isCaseSensitive,
          pattern.isMultiLine,
          pattern.isDotAll,
          pattern.isUnicode
        ),
        negate,
        (read) => pattern.hasMatch(_asString(read(key))) != negate,
      );
    }
    final op = _current.text;
    if (op == 'not' || op == 'in') {
      _advance();
      if (op == 'not' && !_match('in')) _error('Expected "in" after "not"');
      final collection = _value().text;
      final excluded = (op == 'not') != negate;
      return _AtomicPredicate(key, 'in', collection, excluded,
          (read) => _contains(read(collection), read(key)) != excluded);
    }
    switch (op) {
      case '==':
      case '===':
      case '!=':
      case '!==':
        _advance();
        final expected = _value();
        final unequal = op.startsWith('!') != negate;
        if (expected.kind == _TokenKind.word) {
          if (expected.text == 'true') return _truthTest(key, unequal);
          if (expected.text == 'false') return _truthTest(key, !unequal);
        }
        return _AtomicPredicate(key, '==', expected.text, unequal,
            (read) => _equals(read(key), expected) != unequal);
      case '<':
      case '<=':
      case '>':
      case '>=':
        _advance();
        final expected = _parseFloat(_value().text);
        // Code-OSS negates a numeric relation by using its opposite relation.
        // Both relations reject values that have no numeric prefix.
        final relation = negate
            ? const {'<': '>=', '<=': '>', '>': '<=', '>=': '<'}[op]!
            : op;
        final opposite = relation == '>' || relation == '>=';
        final comparison = relation == '<' || relation == '>=' ? '<' : '<=';
        return _AtomicPredicate(key, comparison, expected, opposite, (read) {
          final actual = _parseFloat(_asString(read(key)));
          return switch (relation) {
            '<' => actual < expected,
            '<=' => actual <= expected,
            '>' => actual > expected,
            _ => actual >= expected,
          };
        });
      default:
        return _truthTest(key, negate);
    }
  }

  _Token _value() {
    final result = _current;
    if (result.kind == _TokenKind.quoted ||
        (result.kind == _TokenKind.word && result.text != 'not')) {
      _advance();
      return result;
    }
    // Code-OSS treats an omitted comparison value as an empty string.
    return _Token(_TokenKind.word, '', result.offset);
  }

  bool _match(String text) {
    if ((_current.kind != _TokenKind.operator &&
            _current.kind != _TokenKind.word) ||
        _current.text != text) {
      return false;
    }
    _advance();
    return true;
  }

  void _advance() => _current = _nextToken();

  Never _error(String message) =>
      throw FormatException(message, source, _current.offset);

  _Token _nextToken() {
    _offset = _space.matchAsPrefix(source, _offset)?.end ?? _offset;
    final start = _offset;
    if (start == source.length) return _Token(_TokenKind.end, '', start);
    final character = source[start];
    final (matcher, kind) = switch (character) {
      "'" => (_singleQuote, _TokenKind.quoted),
      '"' => (_doubleQuote, _TokenKind.quoted),
      '/' => (_regex, _TokenKind.regex),
      _ => (_operator, _TokenKind.operator),
    };
    var match = matcher.matchAsPrefix(source, start);
    var tokenKind = kind;
    if (match == null && kind == _TokenKind.operator) {
      match = _word.matchAsPrefix(source, start);
      tokenKind = _TokenKind.word;
    }
    if (match == null) throw FormatException('Invalid token', source, start);
    _offset = match.end;
    final lexeme = match[0]!;
    if (character == '"') {
      // Continue accepting Alula's existing double-quoted conditions.
      try {
        return _Token(tokenKind, jsonDecode(lexeme) as String, start);
      } on FormatException catch (error) {
        throw FormatException(
          error.message,
          source,
          start + (error.offset ?? 0),
        );
      }
    }
    return _Token(tokenKind, character == "'" ? match[1]! : lexeme, start);
  }

  RegExp _parseRegex(_Token token) {
    final last = token.text.lastIndexOf('/');
    final flags = token.text.substring(last + 1).replaceAll(RegExp('[gy]'), '');
    if (flags.split('').toSet().length != flags.length ||
        flags.contains(RegExp('[^imsu]'))) {
      _error('Invalid regular expression flags');
    }
    try {
      return RegExp(
        token.text.substring(1, last),
        caseSensitive: !flags.contains('i'),
        multiLine: flags.contains('m'),
        dotAll: flags.contains('s'),
        unicode: flags.contains('u'),
      );
    } on FormatException {
      _error('Invalid regular expression');
    }
  }

  static bool _truthy(Object? value) => switch (value) {
        null => false,
        bool b => b,
        num n => n != 0 && !n.isNaN,
        String s => s.isNotEmpty,
        _ => !identical(value, _missing),
      };

  static bool _equals(Object? actual, _Token expected) {
    if (expected.kind == _TokenKind.word) {
      if (expected.text == 'true') return _truthy(actual);
      if (expected.text == 'false') return !_truthy(actual);
    }
    if (actual == null || identical(actual, _missing)) return false;
    if (actual is num || actual is bool) {
      final literal = expected.text.trim();
      final numeric = literal.isEmpty ? 0 : num.tryParse(literal);
      return numeric == (actual is bool ? (actual ? 1 : 0) : actual);
    }
    return _asString(actual) == expected.text;
  }

  static bool _contains(Object? collection, Object? item) {
    final windowsFileUri = defaultTargetPlatform == TargetPlatform.windows &&
        item is String &&
        item.startsWith('file:///');
    bool same(Object? element) {
      if (windowsFileUri && element is String) {
        return element.toLowerCase() == item.toLowerCase();
      }
      return identical(element, item) ||
          (element is num &&
              item is num &&
              (element == item || element.isNaN && item.isNaN)) ||
          (element is String && item is String && element == item);
    }

    return switch (collection) {
      final List<Object?> list => list.any(same),
      final Map<Object?, Object?> map when item is String => map.keys.any(same),
      _ => false,
    };
  }

  static String _asString(Object? value) {
    if (identical(value, _missing)) return 'undefined';
    return switch (value) {
      final List<Object?> list =>
        list.map((item) => item == null ? '' : _asString(item)).join(','),
      Map<Object?, Object?>() => '[object Object]',
      num number when number.isFinite && number == number.truncateToDouble() =>
        number.toInt().toString(),
      _ => value.toString(),
    };
  }

  static final _numericPrefix =
      RegExp(r'^[+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)');

  static double _parseFloat(String value) {
    final prefix = _numericPrefix.stringMatch(value.trimLeft());
    return prefix == null ? double.nan : double.tryParse(prefix) ?? double.nan;
  }
}

/// Names and types for configuration-editing. Never invoke a context reader
/// or expose its current value to an editable document.
extension ConfigurationContextKeys on ContextKeyService {
  Map<String, String> get completionTypes => {
        for (final key in _booleanReaders.keys) key: 'boolean',
        for (final entry in _values.entries)
          entry.key: switch (entry.value) {
            bool() => 'boolean',
            num() => 'number',
            String() => 'string',
            List() => 'array',
            _ => 'context key',
          },
      };
}
