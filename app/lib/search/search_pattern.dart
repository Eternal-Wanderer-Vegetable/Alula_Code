/// Builds the pattern and mode flags for workspace ripgrep searches.
({String pattern, bool isRegExp, bool multiline}) ripgrepPattern(
  String query, {
  required bool isRegExp,
  required bool wholeWord,
}) {
  final multiline = query.contains('\n') ||
      (isRegExp &&
          _regexTokens.allMatches(query).any((token) {
            final value = token[0]!;
            if (!value.startsWith('[')) return _multilineEscape(value);
            return _classTokens
                .allMatches(value)
                .any((element) => _multilineEscape(element[0]!));
          }));
  if (!isRegExp && !wholeWord && !multiline) {
    return (pattern: query, isRegExp: false, multiline: false);
  }

  var pattern =
      isRegExp ? query : RegExp.escape(query.replaceAll('\r\n', '\n'));
  if (wholeWord) {
    // Code-OSS adds assertions at ASCII word edges of the pattern.
    // ripgrep then evaluates the assertions using Unicode boundaries.
    final wordEdge = RegExp(r'[a-zA-Z0-9_]');
    final left = wordEdge.hasMatch(pattern[0]) ? r'\b' : '';
    final right = wordEdge.hasMatch(pattern[pattern.length - 1]) ? r'\b' : '';
    pattern = '$left$pattern$right'.replaceAll('\n', r'\n');
  }
  var groupDepth = 0;
  int? lookbehindDepth;
  pattern = pattern.replaceAllMapped(_regexTokens, (token) {
    final value = token[0]!;
    if (value.startsWith('(')) {
      groupDepth++;
      if (value.length > 1) lookbehindDepth ??= groupDepth;
    } else if (value == ')') {
      if (lookbehindDepth == groupDepth) lookbehindDepth = null;
      groupDepth--;
    }
    // Preserve escaped newlines inside lookbehind assertions.
    final normalizeNewline = !wholeWord && lookbehindDepth == null;
    if (value.startsWith('[')) {
      final quantified =
          token.end < pattern.length && '*+?{'.contains(pattern[token.end]);
      return _translateClass(value, normalizeNewline, quantified);
    }
    return _translateEscape(value, normalizeNewline: normalizeNewline);
  });
  return (pattern: pattern, isRegExp: true, multiline: multiline);
}

final _regexTokens = RegExp(
  r'\\(?:u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|[\s\S])'
  r'|\[(?:\\[\s\S]|[^\]\\])*\]|\(\?<[=!]|[()]|\n',
);
final _classTokens = RegExp(
  r'\\(?:u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|[\s\S])|\n',
);
final _unicodeEscape = RegExp(r'^\\u(?:\{([0-9a-fA-F]+)\}|([0-9a-fA-F]{4}))$');

bool _multilineEscape(String value) =>
    value == r'\n' || value == r'\r' || value == r'\W';

String _translateEscape(String value, {required bool normalizeNewline}) {
  if (normalizeNewline && (value == r'\n' || value == '\n')) {
    return r'(?:\r?\n)';
  }
  final unicode = _unicodeEscape.firstMatch(value);
  return unicode == null ? value : '\\x{${unicode[1] ?? unicode[2]}}';
}

String _translateClass(String value, bool normalizeNewline, bool quantified) {
  if (!normalizeNewline) {
    return value.replaceAllMapped(_classTokens,
        (token) => _translateEscape(token[0]!, normalizeNewline: false));
  }
  final negated = value.startsWith('[^');
  var hasNewline = false;
  final content = value
      .substring(negated ? 2 : 1, value.length - 1)
      .replaceAllMapped(_classTokens, (token) {
    final element = token[0]!;
    if (element == r'\n' || element == '\n') {
      hasNewline = true;
      return '';
    }
    return _translateEscape(element, normalizeNewline: false);
  });
  final charClass = '[${negated ? '^' : ''}$content]';
  if (!hasNewline) return charClass;
  if (!negated) {
    return content.isEmpty ? r'(?:\r?\n)' : '(?:$charClass|\\r?\\n)';
  }
  if (quantified) return content.isEmpty ? '.' : charClass;
  return '(?!\\r?\\n${content.isEmpty ? '' : '|[$content]'})';
}
