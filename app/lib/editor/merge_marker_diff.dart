import 'merge_markers.dart';

/// Full-document comparison of the two sides of a conflict-marker snapshot.
final class MergeMarkerDiff {
  const MergeMarkerDiff._(
      this.current, this.incoming, this.currentLine, this.incomingLine);

  final String current, incoming;

  /// Zero-based start of the selected side, or its insertion line if empty.
  final int currentLine, incomingLine;

  static MergeMarkerDiff project(
      String source, MergeMarkers markers, MergeMarker selected) {
    // Adjacent blocks share a caret position, so looking up the start offset
    // cannot establish which block or snapshot supplied the command.
    if (!markers.blocks.any((block) => identical(block, selected))) {
      throw ArgumentError('Conflict is not part of this snapshot', 'selected');
    }

    final left = StringBuffer(), right = StringBuffer();
    late final int leftOffset, rightOffset;
    var cursor = 0;
    for (final block in markers.blocks) {
      final common = source.substring(cursor, block.start);
      left.write(common);
      right.write(common);
      if (identical(block, selected)) {
        leftOffset = left.length;
        rightOffset = right.length;
      }
      // Comparison preserves even a single blank line on either side.
      final a = block.current, b = block.incoming;
      left.write(source.substring(a.contentStart, a.contentEnd));
      right.write(source.substring(b.contentStart, b.contentEnd));
      cursor = block.end;
    }
    final tail = source.substring(cursor);
    left.write(tail);
    right.write(tail);
    final current = left.toString(), incoming = right.toString();
    return MergeMarkerDiff._(current, incoming, _lineAt(current, leftOffset),
        _lineAt(incoming, rightOffset));
  }

  static int _lineAt(String text, int offset) {
    var line = 0;
    for (var i = 0; i < offset; i++) {
      final unit = text.codeUnitAt(i);
      if (unit == 13 ||
          unit == 10 && (i == 0 || text.codeUnitAt(i - 1) != 13)) {
        line++;
      }
    }
    return line;
  }
}
