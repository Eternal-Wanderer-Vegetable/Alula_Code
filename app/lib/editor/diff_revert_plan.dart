import 'diff_view_model.dart';

/// One line hunk projected to absolute UTF-16 ranges on both diff sides.
class DiffRevertRange {
  const DiffRevertRange({
    required this.hunkIndex,
    required this.originalStartUtf16,
    required this.originalEndUtf16,
    required this.modifiedStartUtf16,
    required this.modifiedEndUtf16,
  });

  final int hunkIndex;
  final int originalStartUtf16;
  final int originalEndUtf16;
  final int modifiedStartUtf16;
  final int modifiedEndUtf16;
}

/// Returns one toolbar row for each exact changed hunk.
Map<int, int> diffRevertToolbarRows(DiffViewModelResult diff) {
  if (diff.isApproximate) return const {};
  final rows = <int, int>{};
  for (var hunkIndex = 0; hunkIndex < diff.lineDiff.hunks.length; hunkIndex++) {
    final hunk = diff.lineDiff.hunks[hunkIndex];
    for (final row in diff.rows) {
      final originalLine = row.originalLineNumber;
      final modifiedLine = row.modifiedLineNumber;
      final isHunkRow = (originalLine != null &&
              originalLine >= hunk.originalStartLine &&
              originalLine < hunk.originalEndLineExclusive) ||
          (modifiedLine != null &&
              modifiedLine >= hunk.modifiedStartLine &&
              modifiedLine < hunk.modifiedEndLineExclusive);
      if (isHunkRow) {
        rows[row.rowIndex] = hunkIndex;
        break;
      }
    }
  }
  return Map.unmodifiable(rows);
}

/// Converts selected exact line hunks into original/modified UTF-16 ranges.
///
/// An invalid hunk or approximate diff rejects the entire request. The caller
/// can then submit all returned edits in one version-checked Rust transaction.
List<DiffRevertRange> diffRevertRanges(
  DiffViewModelResult diff,
  Iterable<int> hunkIndices,
) {
  if (diff.isApproximate) return const [];
  final indices = hunkIndices.toSet().toList()..sort();
  if (indices.isEmpty ||
      indices.any((i) => i < 0 || i >= diff.lineDiff.hunks.length)) {
    return const [];
  }

  final original = _lineStarts(diff.originalText);
  final modified = _lineStarts(diff.modifiedText);
  final ranges = <DiffRevertRange>[];
  var previousOriginalEnd = -1;
  var previousModifiedEnd = -1;
  for (final hunkIndex in indices) {
    final hunk = diff.lineDiff.hunks[hunkIndex];
    var originalStart = original[hunk.originalStartLine - 1];
    final originalEnd = original[hunk.originalEndLineExclusive - 1];
    var modifiedStart = modified[hunk.modifiedStartLine - 1];
    final modifiedEnd = modified[hunk.modifiedEndLineExclusive - 1];
    // At EOF there is no following separator. Include the preceding LF
    // when only one side has a final line (even a final empty line).
    if (hunk.modifiedLineCount == 0 &&
        modifiedStart == diff.modifiedText.length &&
        originalStart > 0 &&
        hunk.modifiedStartLine > diff.lineDiff.modifiedLineCount) {
      originalStart--;
    }
    if (hunk.originalLineCount == 0 &&
        originalStart == diff.originalText.length &&
        modifiedStart > 0 &&
        hunk.originalStartLine > diff.lineDiff.originalLineCount) {
      modifiedStart--;
    }
    if (originalStart > originalEnd ||
        modifiedStart > modifiedEnd ||
        originalEnd > diff.originalText.length ||
        modifiedEnd > diff.modifiedText.length ||
        (previousOriginalEnd >= 0 && originalStart < previousOriginalEnd) ||
        (previousModifiedEnd >= 0 && modifiedStart < previousModifiedEnd)) {
      return const [];
    }
    previousOriginalEnd = originalEnd;
    previousModifiedEnd = modifiedEnd;

    ranges.add(DiffRevertRange(
      hunkIndex: hunkIndex,
      originalStartUtf16: originalStart,
      originalEndUtf16: originalEnd,
      modifiedStartUtf16: modifiedStart,
      modifiedEndUtf16: modifiedEnd,
    ));
  }
  return List.unmodifiable(ranges);
}

/// Finds changed line hunks intersecting a modified-side UTF-16 selection.
/// A collapsed selection represents the caret's logical line.
List<int> diffHunksIntersectingModifiedSelection(
  DiffViewModelResult diff, {
  required int selectionStartUtf16,
  required int selectionEndUtf16,
}) {
  if (diff.isApproximate) return const [];
  final text = diff.modifiedText;
  final start = selectionStartUtf16.clamp(0, text.length).toInt();
  final end = selectionEndUtf16.clamp(0, text.length).toInt();
  final lower = start < end ? start : end;
  final upper = start < end ? end : start;
  final startLine = _lineAtOffset(text, lower);
  final endLineExclusive = lower == upper
      ? startLine + 1
      : _isLineStart(text, upper)
          ? _lineAtOffset(text, upper)
          : _lineAtOffset(text, upper) + 1;

  final matches = <int>[];
  for (var i = 0; i < diff.lineDiff.hunks.length; i++) {
    final hunk = diff.lineDiff.hunks[i];
    final overlaps = hunk.modifiedLineCount == 0
        ? hunk.modifiedStartLine >= startLine &&
            hunk.modifiedStartLine < endLineExclusive
        : hunk.modifiedStartLine < endLineExclusive &&
            hunk.modifiedEndLineExclusive > startLine;
    if (overlaps) matches.add(i);
  }
  return List.unmodifiable(matches);
}

// Build one offset table per side. Rescanning both documents from the start
// for each selected hunk would make a large multi-range revert quadratic.
List<int> _lineStarts(String text) {
  final starts = <int>[0];
  for (var lf = text.indexOf('\n'); lf >= 0; lf = text.indexOf('\n', lf + 1)) {
    starts.add(lf + 1);
  }
  starts.add(text.length);
  return starts;
}

int _lineAtOffset(String text, int offset) {
  var line = 1;
  for (var i = 0; i < offset; i++) {
    if (text.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}

bool _isLineStart(String text, int offset) =>
    offset == 0 || text.codeUnitAt(offset - 1) == 0x0A;
