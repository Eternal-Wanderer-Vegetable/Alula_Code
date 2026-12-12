import 'dart:math' as math;

/// Whether the file has a built-in local syntax provider for its editor view.
bool supportsLocalEditorSyntax(String? path) {
  final name = path?.toLowerCase() ?? '';
  final dot = name.lastIndexOf('.');
  return dot >= 0 && _localSyntaxExtensions.contains(name.substring(dot + 1));
}

// Pinned HTML and Markdown filename extensions plus the existing local roots.
const _localSyntaxExtensions = {
  'rs', 'jsonc',
  'html', 'htm', 'shtml', 'xhtml', 'xht', 'mdoc', 'jsp', 'asp', 'aspx',
  'jshtm', 'volt', 'ejs', 'rhtml',
  'md', 'mkd', 'mkdn', 'mdwn', 'mdown', 'markdown', 'markdn', 'mdtxt', 'mdtext',
  'litcoffee', 'ron', 'ronn', 'workbook',
};

/// Picks current LSP semantic tokens when their snapshot matches the Rust
/// document and bounded input window, otherwise retaining the local parser's
/// syntax tokens as the fallback.
({List<Map<String, Object?>> tokens, int version}) selectEditorHighlightTokens({
  required List<Map<String, Object?>> semanticTokens,
  required int semanticVersion,
  required int documentVersion,
  required int inputWindowVersion,
  required bool hasPendingInput,
  required List<Map<String, Object?>> fallbackTokens,
  required int fallbackVersion,
}) {
  if (semanticTokens.isEmpty ||
      semanticVersion != documentVersion ||
      semanticVersion != inputWindowVersion ||
      hasPendingInput) {
    return (tokens: fallbackTokens, version: fallbackVersion);
  }
  return (tokens: semanticTokens, version: semanticVersion);
}

/// Present on each semantic fragment, with its lexical token when it overlaps.
const semanticSyntaxFallbackKey = 'semanticSyntaxFallback';

typedef _Tokens = List<Map<String, Object?>>;

/// Reuses the overlay while both versioned input lists are unchanged. The
/// weak key follows the life of the semantic document snapshot.
class EditorHighlightLayers {
  final _overlays = Expando<({_Tokens syntax, _Tokens tokens})>();

  List<Map<String, Object?>> combine(
    List<Map<String, Object?>> semantic,
    List<Map<String, Object?>> syntax,
  ) {
    if (semantic.isEmpty) return syntax;
    if (_overlays[semantic] case final cached?
        when identical(cached.syntax, syntax)) {
      return cached.tokens;
    }
    final tokens = _merge(semantic, syntax);
    _overlays[semantic] = (syntax: syntax, tokens: tokens);
    return tokens;
  }

  _Tokens _merge(_Tokens semantic, _Tokens syntax) {
    final merged = <Map<String, Object?>>[];
    var semanticIndex = 0;
    var syntaxIndex = 0;
    var offset = 0;
    while (true) {
      while (semanticIndex < semantic.length &&
          (semantic[semanticIndex]['end_utf16'] as int) <= offset) {
        semanticIndex++;
      }
      while (syntaxIndex < syntax.length &&
          (syntax[syntaxIndex]['end_utf16'] as int) <= offset) {
        syntaxIndex++;
      }
      final meaning =
          semanticIndex < semantic.length ? semantic[semanticIndex] : null;
      final lexical = syntaxIndex < syntax.length ? syntax[syntaxIndex] : null;
      if (meaning == null && lexical == null) break;

      final meaningStart = meaning?['start_utf16'] as int?;
      final lexicalStart = lexical?['start_utf16'] as int?;
      final start = math.max(offset, _earlier(meaningStart, lexicalStart));
      final hasMeaning = meaningStart != null && meaningStart <= start;
      final hasLexical = lexicalStart != null && lexicalStart <= start;
      final end = _earlier(
        hasMeaning ? meaning!['end_utf16'] as int : meaningStart,
        hasLexical ? lexical!['end_utf16'] as int : lexicalStart,
      );
      offset = end;
      if (end <= start) continue;

      if (hasMeaning) {
        merged.add({
          ...meaning!,
          'start_utf16': start,
          'end_utf16': end,
          semanticSyntaxFallbackKey: hasLexical ? lexical : null,
        });
      } else if (start == lexicalStart && end == lexical!['end_utf16']) {
        merged.add(lexical);
      } else {
        merged.add({...lexical!, 'start_utf16': start, 'end_utf16': end});
      }
    }
    return merged;
  }
}

int _earlier(int? first, int? second) => first == null
    ? second!
    : (second == null ? first : math.min(first, second));
