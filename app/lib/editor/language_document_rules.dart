import 'dart:math' as math;

import '../bridge/alula_core.dart';
import 'bundled_language_editing.dart';
import 'configured_indentation.dart';
import 'find_replace.dart';
import 'indentation.dart';

const maxConfiguredLanguageLines = 4096;
const _maxLineUtf16 = 2048;
const _maxPlanningUtf16 = 256 * 1024;

TextMatch? configuredWordMatch(
  LanguageEditingRules rules,
  String text,
  int caret,
) {
  if (caret < 0 || caret > text.length) return null;
  final pattern = rules.wordPattern?.expression;
  if (pattern == null) return defaultFindWordMatchAtPosition(text, caret);
  for (final match in pattern.allMatches(text)) {
    if (match.start > caret) break;
    if (match.start < match.end && caret <= match.end) {
      return TextMatch(match.start, match.end);
    }
  }
  return null;
}

TextMatch? configuredDocumentWord(
  AlulaDoc document,
  LanguageEditingRules rules,
  int caret,
) {
  final line = document.lineBoundary(caret);
  const half = maxFindWordContextUtf16 ~/ 2;
  var start = math.max(line.startUtf16, caret - half);
  final end = math.min(line.endUtf16, caret + half);
  if (start >= end) return null;
  TextRangeRead read() => document.readRange(start, maxLenUtf16: end - start);
  TextRangeRead result;
  try {
    result = read();
  } on AlulaException catch (error) {
    if (error.code != 'InvalidUtf16Offset' || start == line.startUtf16) rethrow;
    start++;
    result = read();
  }
  if (result.version != line.version) return null;
  final match = configuredWordMatch(rules, result.text, caret - start);
  return match == null
      ? null
      : TextMatch(start + match.start, start + match.end);
}

({String text, int caret}) configuredEnter(
  LanguageEditingRules rules,
  EditorIndentation indentation,
  Object? strategy, {
  required String before,
  required String after,
  required String previous,
  String? inheritedFrom,
}) {
  if (strategy == 'none') return (text: '\n', caret: 1);
  var prefix = before.substring(0, leadingIndentLength(before));
  String normalize(String value) {
    final indentLength = leadingIndentLength(value);
    return configuredIndentPrefix(
          indentationVisibleColumn(
            value.substring(0, indentLength),
            tabSize: indentation.indentSize,
          ),
          indentation,
          tabSize: indentation.indentSize,
        ) +
        value.substring(indentLength);
  }

  String shift(String value, {bool outdent = false}) =>
      shiftLineIndentation(
        value,
        outdent: outdent,
        tabSize: indentation.tabSize,
        indentSize: indentation.indentSize,
        insertSpaces: indentation.insertSpaces,
      ) ??
      '';

  ({String text, int caret}) newline(String line) =>
      (text: '\n$line', caret: line.length + 1);

  if (strategy == 'keep') return newline(normalize(prefix));
  final supported = before.length <= _maxLineUtf16 &&
      after.length <= _maxLineUtf16 &&
      previous.length <= _maxLineUtf16;
  if (!supported) return newline(normalize(prefix));

  LanguageEnterRule? action;
  if (strategy != 'brackets') {
    action = rules.onEnter
        .where((rule) =>
            rule.before.matches(before) &&
            (rule.after?.matches(after) ?? true) &&
            (rule.previous?.matches(previous) ?? true))
        .firstOrNull;
  }

  if (action == null) {
    final preceding = before.trimRight();
    final following = after.trimLeft();
    final openers = rules.brackets
        .where((pair) => _endsAtBracket(preceding, pair.open))
        .toList();
    if (openers.any((pair) => _startsAtBracket(following, pair.close))) {
      final inner = shift(prefix);
      return (text: '\n$inner\n${normalize(prefix)}', caret: inner.length + 1);
    }
    if (openers.isNotEmpty) return newline(shift(prefix));

    final rulesForIndent = rules.indentation;
    if (strategy == 'full' && rulesForIndent != null) {
      final basis = rulesForIndent.ignore?.matches(before) == true ||
              (before.trim().isEmpty && after.trim().isEmpty)
          ? inheritedFrom ?? previous
          : before;
      if (basis != before) {
        prefix = basis.substring(0, leadingIndentLength(basis));
      }
      if (rulesForIndent.increase.matches(basis) ||
          rulesForIndent.nextLine?.matches(basis) == true) {
        prefix = shift(prefix);
      }
      if (rulesForIndent.decrease.matches(after)) {
        prefix = shift(prefix, outdent: true);
      }
    }
    return newline(normalize(prefix));
  }

  prefix = prefix.substring(0, math.max(0, prefix.length - action.remove));
  final append = action.indent == LanguageEnterIndent.indent ||
          (action.indent == LanguageEnterIndent.indentOutdent &&
              action.append.isEmpty)
      ? '\t${action.append}'
      : action.append;
  if (action.indent == LanguageEnterIndent.indentOutdent) {
    final inner = normalize('$prefix$append');
    return (text: '\n$inner\n${normalize(prefix)}', caret: inner.length + 1);
  }
  if (action.indent == LanguageEnterIndent.outdent) {
    prefix = shift(prefix, outdent: true);
  }
  return newline(normalize('$prefix$append'));
}

final _wordUnit = RegExp(r'[A-Za-z0-9_]');

bool _endsAtBracket(String text, String token) {
  if (token.isEmpty || !text.endsWith(token)) return false;
  final index = text.length - token.length;
  return index == 0 ||
      !_wordUnit.hasMatch(token[0]) ||
      !_wordUnit.hasMatch(text[index - 1]);
}

bool _startsAtBracket(String text, String token) {
  if (token.isEmpty || !text.startsWith(token)) return false;
  return text.length == token.length ||
      !_wordUnit.hasMatch(token[token.length - 1]) ||
      !_wordUnit.hasMatch(text[token.length]);
}

String configuredIndentPrefix(int width, EditorIndentation indentation,
    {int? tabSize}) {
  if (indentation.insertSpaces) return ' ' * width;
  final tab = tabSize ?? indentation.tabSize;
  return '\t' * (width ~/ tab) + ' ' * (width % tab);
}

List<DocumentLineWindow>? readConfiguredLanguageLines(
  AlulaDoc document,
  int version,
  int first,
  int end, {
  required bool allowClipped,
}) {
  if (end <= first || end - first > maxConfiguredLanguageLines) return null;
  final result = <DocumentLineWindow>[];
  var units = 0;
  var cursor = first;
  while (cursor < end) {
    final page = document.readLines(
      firstLine: cursor,
      maxLines: math.min(end - cursor, maxDocReadRangeUtf16 ~/ _maxLineUtf16),
      maxLineUtf16: _maxLineUtf16,
    );
    if (page.version != version || page.lines.isEmpty) return null;
    for (final line in page.lines) {
      if (line.line != cursor ||
          (!allowClipped && line.text.length >= _maxLineUtf16)) {
        return null;
      }
      units += line.text.length;
      if (units > _maxPlanningUtf16) return null;
      result.add(line);
      cursor++;
    }
  }
  return document.version == version ? result : null;
}

(int, int) classifyIndentation(
  String text,
  LanguageIndentationRules rules,
  int tabSize, {
  required bool startsInString,
}) {
  final prefix = text.substring(0, leadingIndentLength(text));
  final column = indentationVisibleColumn(prefix, tabSize: tabSize);
  return (
    column,
    (rules.increase.matches(text) ? 1 : 0) |
        (rules.decrease.matches(text) ? 2 : 0) |
        (rules.nextLine?.matches(text) == true ? 4 : 0) |
        (rules.ignore?.matches(text) == true ? 8 : 0) |
        (startsInString ? 128 : 0),
  );
}

(int, int) classifyFolding(
    String text, LanguageFoldingRules rules, int tabSize) {
  final prefix = text.substring(0, leadingIndentLength(text));
  final column = indentationVisibleColumn(prefix, tabSize: tabSize);
  if (prefix.length == text.length) return (column, 64);
  if (rules.start?.expression != null && rules.end?.expression != null) {
    if (rules.start!.matches(text)) return (column, 16);
    if (rules.end!.matches(text)) return (column, 32);
  }
  return (column, 0);
}
