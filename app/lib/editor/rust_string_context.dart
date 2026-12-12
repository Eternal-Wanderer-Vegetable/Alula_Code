/// Whether a UTF-16 caret position is inside a Rust string token.
enum RustStringContext { outside, inside, unknown }

/// Checks a current syntax snapshot without scanning its token list.
///
/// Tokens are sorted and non-overlapping. A missing or stale snapshot returns
/// [RustStringContext.unknown], so callers can avoid applying token-sensitive
/// editing behavior to an unverified document version.
RustStringContext rustStringContextAt({
  required List<Map<String, Object?>> tokens,
  required int tokenVersion,
  required int documentVersion,
  required int offsetUtf16,
}) {
  if (tokenVersion != documentVersion || offsetUtf16 < 0) {
    return RustStringContext.unknown;
  }

  var low = 0;
  var high = tokens.length;
  while (low < high) {
    final middle = low + ((high - low) >> 1);
    final end = tokens[middle]['end_utf16'];
    if (end is! int) return RustStringContext.unknown;
    if (end <= offsetUtf16) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }

  if (low == tokens.length) return RustStringContext.outside;
  final token = tokens[low];
  final start = token['start_utf16'];
  final end = token['end_utf16'];
  final kind = token['kind'];
  if (start is! int || end is! int || kind is! String) {
    return RustStringContext.unknown;
  }
  if (kind == 'textmate') {
    if (offsetUtf16 < start) return RustStringContext.outside;
    final scopes = token['scopes'];
    if (scopes is! List) return RustStringContext.unknown;
    if (!_hasStringScope(scopes)) return RustStringContext.outside;
    // String contents and escape captures begin inside the string. At
    // delimiter boundaries, the preceding fragment identifies an opener.
    final delimiter = scopes.whereType<String>().any(
          (scope) => scope.startsWith('punctuation.definition.string.'),
        );
    if (delimiter && offsetUtf16 == start) {
      final previous = low == 0 ? null : tokens[low - 1]['scopes'];
      if (previous is! List || !_hasStringScope(previous)) {
        return RustStringContext.outside;
      }
    }
    return RustStringContext.inside;
  }
  if (start < offsetUtf16 && offsetUtf16 < end && kind.startsWith('string')) {
    return RustStringContext.inside;
  }
  return RustStringContext.outside;
}

bool _hasStringScope(List<Object?> scopes) =>
    scopes.whereType<String>().any((scope) => scope.startsWith('string.'));
