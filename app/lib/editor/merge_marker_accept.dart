import 'merge_markers.dart';

enum MergeMarkerChoice { current, incoming, both }

enum MergeMarkerLocation { current, incoming, ancestor, splitter, outside }

extension MergeMarkerAcceptance on MergeMarker {
  /// Classifies the active UTF-16 caret. The splitter includes the position
  /// after its last '=', and the incoming side includes the end of the block.
  MergeMarkerLocation locationAt(int offset) {
    if (!contains(offset)) return MergeMarkerLocation.outside;
    // The current content ends at the first ancestor header or the splitter.
    if (offset < current.contentEnd) return MergeMarkerLocation.current;
    if (offset < splitterStart) return MergeMarkerLocation.ancestor;
    if (offset <= splitterEnd) return MergeMarkerLocation.splitter;
    return MergeMarkerLocation.incoming;
  }

  /// Replacement for this block in the full snapshot it was parsed from.
  String acceptedText(String source, MergeMarkerChoice choice) {
    String read(MergeMarkerSide side) =>
        source.substring(side.contentStart, side.contentEnd);

    // Only single-side acceptance treats one empty line as a deletion.
    if (choice == MergeMarkerChoice.both) {
      return '${read(current)}${read(incoming)}';
    }
    final content =
        read(choice == MergeMarkerChoice.current ? current : incoming);
    return content == '\n' || content == '\r\n' ? '' : content;
  }
}
