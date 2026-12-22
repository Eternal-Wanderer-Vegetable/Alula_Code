import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';

import '../editor/diff_view_model.dart';
import 'git_quick_diff.dart';

/// Line starts use editor LF coordinates. UTF-16 columns survive changes in
/// earlier lines and clip to the new content, never into a surrogate pair.
class _Lines {
  _Lines(String text) : lines = text.split('\n') {
    var offset = 0;
    for (final line in lines) {
      starts.add(offset);
      offset += line.length + 1;
    }
  }

  final List<String> lines;
  final starts = <int>[];
  int end(int row) => starts[row] + lines[row].length;

  int project(int offset, _Lines next) {
    final row = starts.lastIndexWhere((s) => s <= offset);
    if (row >= next.lines.length) return next.end(next.lines.length - 1);
    final text = next.lines[row];
    var column = (offset - starts[row]).clamp(0, text.length);
    if (column > 0 &&
        column < text.length &&
        text.codeUnitAt(column) & 0xfc00 == 0xdc00) {
      column--;
    }
    return next.starts[row] + column;
  }
}

/// Git intersects inclusive ranges, even when the selection is a caret.
/// A deleted region occupies the gap between its two remaining neighbours.
List<int> gitRevertHunks(
    DiffViewModelResult diff, List<TextSelection> selections) {
  if (diff.isApproximate || selections.isEmpty) return const [];
  final lines = _Lines(diff.modifiedText);
  final result = <int>[];
  for (final (i, h) in diff.lineDiff.hunks.indexed) {
    final row = h.modifiedStartLine - 1;
    final int start, end;
    if (h.modifiedLineCount != 0) {
      start = lines.starts[row];
      end = lines.end(h.modifiedEndLineExclusive - 2);
    } else if (row == 0) {
      start = 0;
      end = lines.end(0);
    } else {
      start = lines.end(row - 1);
      end = row == lines.starts.length ? start : lines.starts[row];
    }
    if (selections.any((s) => s.start <= end && s.end >= start)) result.add(i);
  }
  return result;
}

/// A gutter decoration may have been computed with different whitespace
/// settings. Require a unique match instead of guessing by line number.
int? gitRevertPeekIndex(DiffViewModelResult diff, GitQuickDiffBlock block) {
  if (block.secondary || block.indexText != diff.originalText) return null;
  final before = diff.originalText.split('\n'),
      after = diff.modifiedText.split('\n');
  int? match;
  for (final (i, h) in diff.lineDiff.hunks.indexed) {
    final line = h.modifiedStartLine;
    final anchor = h.modifiedLineCount == 0 && line > 1 ? line - 1 : line;
    if (anchor != block.start ||
        block.before.length != h.originalLineCount ||
        block.after.length != h.modifiedLineCount ||
        !listEquals(
            block.before,
            before.sublist(
                h.originalStartLine - 1, h.originalEndLineExclusive - 1)) ||
        !listEquals(block.after,
            after.sublist(line - 1, h.modifiedEndLineExclusive - 1))) {
      continue;
    }
    if (match != null) return null;
    match = i;
  }
  return match;
}

List<TextSelection> gitRevertSelections(
    DiffViewModelResult diff, String result, List<TextSelection> selections,
    {int? block}) {
  final next = _Lines(result);
  if (block != null) {
    final h = diff.lineDiff.hunks[block];
    final row = h.modifiedStartLine - (h.modifiedLineCount == 0 ? 1 : 0);
    final offset = row >= next.lines.length
        ? next.end(next.lines.length - 1)
        : next.starts[row];
    return [TextSelection.collapsed(offset: offset)];
  }
  final old = _Lines(diff.modifiedText);
  return [
    for (final s in selections)
      s.copyWith(
          baseOffset: old.project(s.baseOffset, next),
          extentOffset: old.project(s.extentOffset, next)),
  ];
}
