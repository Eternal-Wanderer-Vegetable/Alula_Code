import 'dart:convert';

import '../bridge/alula_core.dart';
import 'tree_fuzzy_score.dart' show splitsUtf16SurrogatePair;

const _maxWordLineUtf16 = 2048;
const _maxWordUtf16 = 64;

({int start, String prefix, String text})? suggestWordAtCaret(
  String input,
  int caret,
  RegExp pattern,
) {
  if (caret < 0 ||
      caret > input.length ||
      splitsUtf16SurrogatePair(input, caret)) {
    return null;
  }
  final start = caret == 0 ? 0 : input.lastIndexOf('\n', caret - 1) + 1;
  final lineBreak = input.indexOf('\n', caret);
  final end = lineBreak < 0 ? input.length : lineBreak;
  if (end - start > _maxWordLineUtf16) return null;
  for (final match in pattern.allMatches(input.substring(start, end))) {
    final from = start + match.start;
    final to = start + match.end;
    if (from > caret) break;
    if (from < to &&
        caret <= to &&
        !splitsUtf16SurrogatePair(input, from) &&
        !splitsUtf16SurrogatePair(input, to)) {
      return (
        start: from,
        prefix: input.substring(from, caret),
        text: input.substring(from, to),
      );
    }
  }
  return null;
}

/// Keeps only bounded word sets from the open documents participating in the
/// current Suggest session. A changed document is read again before publishing.
class SuggestWordIndex {
  static const maxDocuments = 12;
  static const maxDocumentUtf16 = 32 * 1024;
  static const maxWords = 512;

  final _entries = <AlulaDoc, ({int version, Set<String> words})>{};

  List<String> collect(
    List<AlulaDoc> documents,
    RegExp pattern, {
    required String? excluding,
  }) {
    final sources = documents.take(maxDocuments).toSet();
    _entries.removeWhere((document, _) => !sources.contains(document));
    final words = <String>{};
    for (final document in sources) {
      var entry = _entries[document];
      if (entry == null || entry.version != document.version) {
        final documentWords = _read(document, pattern);
        entry = _entries[document] =
            (version: document.version, words: documentWords);
      }
      for (final word in entry.words) {
        if (word == excluding) continue;
        words.add(word);
        if (words.length == maxWords) return words.toList(growable: false);
      }
    }
    return words.toList(growable: false);
  }

  Set<String> _read(AlulaDoc document, RegExp pattern) {
    if (document.lineOffset(0).totalUtf16Length > maxDocumentUtf16) {
      return const {};
    }
    final snapshot = document.readRange(0, maxLenUtf16: maxDocumentUtf16);
    if (snapshot.totalUtf16Length > snapshot.text.length) return const {};
    final words = <String>{};
    for (final line in const LineSplitter().convert(snapshot.text)) {
      if (line.length > _maxWordLineUtf16) continue;
      for (final match in pattern.allMatches(line)) {
        if (match.start == match.end ||
            match.end - match.start > _maxWordUtf16 ||
            splitsUtf16SurrogatePair(line, match.start) ||
            splitsUtf16SurrogatePair(line, match.end)) {
          continue;
        }
        final word = match.group(0)!;
        final number = num.tryParse(word);
        if (number != null && !number.isNaN) continue;
        words.add(word);
        if (words.length == maxWords) return words;
      }
    }
    return words;
  }
}
