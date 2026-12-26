import '../bridge/alula_core.dart';
import 'merge_markers.dart';

/// The Rust projection starts unresolved ranges at the common ancestor.
/// A Git work file instead contains labeled marker blocks. Bind those blocks
/// once, then reinsert only the still-unresolved ones on each projection.
final class MergeMarkerProjection {
  MergeMarkerProjection._(this._raw);

  final Map<int, String> _raw;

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
