import '../bridge/alula_core.dart';
import 'merge_markers.dart';

/// The Rust projection starts unresolved ranges at the common ancestor.
/// A Git work file instead contains labeled marker blocks. Bind those blocks
/// once, then reinsert only the still-unresolved ones on each projection.
final class MergeMarkerProjection {
  MergeMarkerProjection._(this._raw);

  final Map<int, String> _raw;

  static final _markerLine = RegExp(
    r'^[ \t]*(?:<{7}|\|{7}|={7}|>{7})',
    multiLine: true,
  );

  /// Count a manual resolution only when the frozen text outside one
  /// unresolved block still matches. This never supplies editable ranges.
  int manualUnresolvedCount(AlulaMergeProjection projection, String current) {
    final remaining = projection.unresolvedConflictCount;
    if (remaining == 0) return _markerLine.hasMatch(current) ? 1 : 0;

    final before = projection.result;
    var firstChange = 0;
    while (firstChange < before.length &&
        firstChange < current.length &&
        before.codeUnitAt(firstChange) == current.codeUnitAt(firstChange)) {
      firstChange++;
    }
    for (final conflict in projection.conflicts) {
      if (conflict.resolution != null || conflict.isCombination) continue;
      final start = conflict.resultStartUtf16;
      final end = conflict.resultEndUtf16;
      if (firstChange < start || firstChange >= end) continue;

      final newEnd = end + current.length - before.length;
      if (newEnd < start) return remaining;
      for (var i = end; i < before.length; i++) {
        if (before.codeUnitAt(i) != current.codeUnitAt(newEnd + i - end)) {
          return remaining;
        }
      }
      // Reject orphan headers, diff3 ancestors, separators and footers too.
      if (_markerLine.hasMatch(current.substring(start, newEnd))) {
        return remaining;
      }
      return remaining - 1;
    }
    return remaining;
  }

  static MergeMarkerProjection? bind(
    AlulaMergeProjection initial,
    String result,
    AlulaMergeSide current,
  ) {
    final blocks = MergeMarkers.parse(result).blocks;
    if (blocks.isEmpty || blocks.length != initial.conflicts.length) {
      return null;
    }
    final raw = <int, String>{};
    for (final (index, block) in blocks.indexed) {
      final conflict = initial.conflicts[index];
      final leftIsCurrent = current == AlulaMergeSide.input1;
      // Git adds a line break before the separator/footer even if a stage
      // ended without one. Use the actual stage (including final EOL) on accept.
      bool matches(MergeMarkerSide side, String expected) {
        final actual = result.substring(side.contentStart, side.contentEnd);
        return actual == expected ||
            (expected.isNotEmpty &&
                !expected.endsWith('\n') &&
                actual == '$expected\n');
      }

      if (!matches(block.current,
              leftIsCurrent ? conflict.input1Text : conflict.input2Text) ||
          !matches(block.incoming,
              leftIsCurrent ? conflict.input2Text : conflict.input1Text) ||
          block.ancestors.any((side) => !matches(side, conflict.baseText))) {
        return null;
      }
      raw[conflict.id] = result.substring(block.start, block.end);
    }
    final mapping = MergeMarkerProjection._(raw);
    // Also verify every non-conflicting span, including the final newline.
    return mapping.apply(initial).result == result ? mapping : null;
  }

  AlulaMergeProjection apply(AlulaMergeProjection projection) {
    final text = StringBuffer();
    final conflicts = <AlulaMergeConflict>[];
    var cursor = 0;
    for (final conflict in projection.conflicts) {
      text.write(
          projection.result.substring(cursor, conflict.resultStartUtf16));
      final start = text.length;
      cursor = conflict.resultEndUtf16;
      if (conflict.resolution == null && !conflict.isCombination) {
        text.write(_raw[conflict.id]!);
      } else {
        text.write(
            projection.result.substring(conflict.resultStartUtf16, cursor));
      }
      conflicts.add(AlulaMergeConflict(
        id: conflict.id,
        baseStartLine: conflict.baseStartLine,
        baseEndLineExclusive: conflict.baseEndLineExclusive,
        resultStartUtf16: start,
        resultEndUtf16: text.length,
        baseText: conflict.baseText,
        input1Text: conflict.input1Text,
        input2Text: conflict.input2Text,
        resolution: conflict.resolution,
        isCombination: conflict.isCombination,
      ));
    }
    text.write(projection.result.substring(cursor));
    return AlulaMergeProjection(
      result: text.toString(),
      conflictCount: projection.conflictCount,
      unresolvedConflictCount: projection.unresolvedConflictCount,
      conflicts: conflicts,
    );
  }
}
