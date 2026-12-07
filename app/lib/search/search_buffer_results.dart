import '../bridge/alula_core.dart';
import '../editor/find_replace.dart';
import 'search_service.dart';

/// Converts a version-checked match list into the same lines as the disk search.
List<SearchResultLine> searchBufferResults({
  required AlulaDoc document,
  required String text,
  required String root,
  required String path,
  required Iterable<TextMatch> matches,
  required int contextLines,
}) {
  final first = document.lineOffset(0);
  final starts = <int, int>{0: first.offsetUtf16};
  int lineStart(int line) => starts.putIfAbsent(
        line,
        () => line >= first.lineCount
            ? text.length
            : document.lineOffset(line).offsetUtf16,
      );

  final spans = <(int, int)>[];
  final previews = <(int, int), String>{};
  final context = <int>{};
  final results = <SearchResultLine>[];
  for (final match in matches) {
    final start = document.positionAt(match.start);
    final end = document.positionAt(match.end);
    final firstLine = start.line;
    final lastLine =
        end.line > firstLine && end.character == 0 ? end.line - 1 : end.line;
    final previewStart = lineStart(firstLine);
    var previewEnd = lineStart(lastLine + 1);
    if (previewEnd > match.end &&
        previewEnd > previewStart &&
        text.codeUnitAt(previewEnd - 1) == 0x0a) {
      previewEnd--;
    }
    results.add(SearchHit(
      root: root,
      path: path,
      line: firstLine + 1,
      lineText: previews.putIfAbsent(
        (previewStart, previewEnd),
        () => text.substring(previewStart, previewEnd),
      ),
      matchRanges: [
        SearchHitRange(
          startUtf16: match.start - previewStart,
          endUtf16: match.end - previewStart,
        ),
      ],
    ));
    if (contextLines == 0) continue;
    spans.add((firstLine, lastLine));
    for (var offset = 1; offset <= contextLines; offset++) {
      if (firstLine >= offset) context.add(firstLine - offset);
      if (lastLine + offset < first.lineCount) context.add(lastLine + offset);
    }
  }
  for (final line in context) {
    if (spans.any((span) => span.$1 <= line && line <= span.$2)) continue;
    final start = lineStart(line);
    var end = lineStart(line + 1);
    if (end > start && text.codeUnitAt(end - 1) == 0x0a) end--;
    results.add(SearchContextLine(
      root: root,
      path: path,
      line: line + 1,
      lineText: text.substring(start, end),
    ));
  }
  results.sort((left, right) {
    final byLine = left.line.compareTo(right.line);
    if (byLine != 0 || left is! SearchHit || right is! SearchHit) return byLine;
    return left.matchRanges.single.startUtf16
        .compareTo(right.matchRanges.single.startUtf16);
  });
  return results;
}
