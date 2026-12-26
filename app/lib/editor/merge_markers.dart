typedef _Line = ({int number, int start, int end, int next, int previousEnd});

/// UTF-16 offsets into the original snapshot. Headers exclude the line break.
/// Content includes its last line break, decoration stops before that break.
final class MergeMarkerSide {
  MergeMarkerSide._(String text, _Line header, this.contentStart, _Line limit)
      : name = header.end - header.start > 8
            ? text.substring(header.start + 8, header.end)
            : '',
        headerLine = header.number,
        headerStart = header.start,
        headerEnd = header.end,
        contentEnd = limit.start,
        decorationEnd =
            contentStart == limit.start ? limit.start : limit.previousEnd;

  final String name;
  final int headerLine, headerStart, headerEnd;
  final int contentStart, contentEnd, decorationEnd;
}

final class MergeMarker {
  MergeMarker._(
      String text, _Line header, List<_Line> bases, _Line split, _Line footer)
      : current = MergeMarkerSide._(
            text, header, header.next, bases.firstOrNull ?? split),
        ancestors = List.unmodifiable([
          for (final (i, base) in bases.indexed)
            MergeMarkerSide._(text, base, base.next,
                i + 1 < bases.length ? bases[i + 1] : split),
        ]),
        incoming = MergeMarkerSide._(text, footer, split.next, footer),
        splitterLine = split.number,
        splitterStart = split.start,
        splitterEnd = split.end,
        end = footer.next;

  final MergeMarkerSide current, incoming;
  final List<MergeMarkerSide> ancestors;
  final int splitterLine, splitterStart, splitterEnd;
  int get startLine => current.headerLine;
  int get endLine => incoming.headerLine;
  int get start => current.headerStart;
  final int end;

  // VS Code Range.contains includes both caret positions, even the one
  // immediately after the footer line break.
  bool contains(int offset) => start <= offset && offset <= end;
}

/// Immutable conflict ranges for one editor snapshot. Line numbers are zero based.
final class MergeMarkers {
  const MergeMarkers._(this.blocks);
  static const empty = MergeMarkers._([]);
  static const _limit = 4096;
  final List<MergeMarker> blocks;

  static MergeMarkers parse(String text) {
    if (!text.contains('<<<<<<<') || !text.contains('>>>>>>>')) return empty;
    final found = <MergeMarker>[];
    final bases = <_Line>[];
    _Line? header, split;
    var ancestorCount = 0;
    var number = 0, previousEnd = 0;
    // Scan without splitting the document or normalizing its line endings.
    for (var start = 0; start < text.length; number++) {
      var end = start;
      while (end < text.length) {
        final unit = text.codeUnitAt(end);
        if (unit == 10 || unit == 13) break;
        end++;
      }
      var next = end;
      if (next < text.length && text.codeUnitAt(next) == 13) next++;
      if (next < text.length && text.codeUnitAt(next) == 10) next++;
      if (end - start >= 7) {
        final line = (
          number: number,
          start: start,
          end: end,
          next: next,
          previousEnd: previousEnd
        );
        if (text.startsWith('<<<<<<<', start)) {
          // Nested starts terminate scanning, keeping only earlier complete blocks.
          if (header != null) break;
          header = line;
        } else if (header != null) {
          if (split == null && text.startsWith('|||||||', start)) {
            if (++ancestorCount > _limit) return empty;
            bases.add(line);
          } else if (split == null &&
              end - start == 7 &&
              text.startsWith('=======', start)) {
            split = line;
          } else if (text.startsWith('>>>>>>>', start)) {
            if (split != null) {
              if (found.length == _limit) return empty;
              found.add(MergeMarker._(text, header, bases, split, line));
            }
            header = split = null;
            bases.clear();
          }
        }
      }
      previousEnd = end;
      start = next;
    }
    return found.isEmpty ? empty : MergeMarkers._(List.unmodifiable(found));
  }

  // First block containing or following the caret. At a shared endpoint
  // the earlier block wins, but forward navigation skips both blocks.
  int _index(int offset, {bool skipContaining = false}) {
    var low = 0, high = blocks.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      final block = blocks[mid];
      if (skipContaining ? block.start <= offset : block.end < offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  MergeMarker? at(int offset) {
    final index = _index(offset);
    return index < blocks.length && blocks[index].contains(offset)
        ? blocks[index]
        : null;
  }

  /// Null means no conflicts, or that the only conflict already contains the caret.
  MergeMarker? navigate(int offset, {required bool forward}) {
    if (blocks.isEmpty || blocks.length == 1 && blocks.first.contains(offset)) {
      return null;
    }
    final index = _index(offset, skipContaining: forward);
    if (forward) return index == blocks.length ? blocks.first : blocks[index];
    return index == 0 ? blocks.last : blocks[index - 1];
  }
}
