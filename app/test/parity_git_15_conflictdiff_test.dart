import 'package:alula_app/editor/merge_marker_diff.dart';
import 'package:alula_app/editor/merge_markers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'the second conflict has independent line anchors in two full projections',
      () {
    const source = '\uFEFF开头 😀\r\n'
        '<<<<<<< ours\r\n甲\r\n乙\r\n||||||| base\r\n祖先\r\n'
        '||||||| older\r\n更早\r\n=======\r\n丙\r\n>>>>>>> theirs\r\n'
        '中间\n'
        '<<<<<<< ours\n本地 👩‍💻\n=======\n传入 🐙\n>>>>>>> theirs\n'
        '<<<<<<< ours\n末段\n=======\n>>>>>>> theirs\n'
        '无末换行';
    final markers = MergeMarkers.parse(source);
    final diff = MergeMarkerDiff.project(source, markers, markers.blocks[1]);
    expect(diff.current, '\uFEFF开头 😀\r\n甲\r\n乙\r\n中间\n本地 👩‍💻\n末段\n无末换行');
    expect(diff.incoming, '\uFEFF开头 😀\r\n丙\r\n中间\n传入 🐙\n无末换行');
    expect((diff.currentLine, diff.incomingLine), (4, 3));
    final first =
        MergeMarkerDiff.project(source, markers, markers.blocks.first);
    expect((first.currentLine, first.incomingLine), (1, 1));
    expect((first.current, first.incoming), (diff.current, diff.incoming));
  });

  for (final eol in ['\n', '\r\n']) {
    final kind = eol == '\n' ? 'LF' : 'CRLF';
    test('$kind adjacent blocks preserve blank lines and an empty side at EOF',
        () {
      final source = '<<<<<<< one$eol$eol$eol=======$eol>>>>>>> two$eol'
          '<<<<<<< one$eol=======$eol$eol>>>>>>> two';
      final markers = MergeMarkers.parse(source);
      final selected = markers.blocks.last;
      expect(selected.start, markers.blocks.first.end);
      final diff = MergeMarkerDiff.project(source, markers, selected);
      expect(diff.current, '$eol$eol');
      expect(diff.incoming, eol);
      expect((diff.currentLine, diff.incomingLine), (2, 0));
    });
  }

  test('an empty selected side points at the following unchanged text', () {
    const source = '<<<<<<< a\n=======\nfirst\nsecond\n>>>>>>> b\n'
        '<<<<<<< a\n||||||| base\nold\n=======\nright\n>>>>>>> b\n'
        'tail\r\n';
    final markers = MergeMarkers.parse(source);
    final diff = MergeMarkerDiff.project(source, markers, markers.blocks.last);
    expect(diff.current, 'tail\r\n');
    expect(diff.incoming, 'first\nsecond\nright\ntail\r\n');
    expect((diff.currentLine, diff.incomingLine), (0, 2));
  });

  test('identical ranges from a different parse do not authorize a comparison',
      () {
    const source = '<<<<<<<\n=======\n>>>>>>>\n';
    final markers = MergeMarkers.parse(source);
    final other = MergeMarkers.parse(source).blocks.single;
    expect(() => MergeMarkerDiff.project(source, markers, other),
        throwsArgumentError);
    expect(() => MergeMarkerDiff.project(source, MergeMarkers.empty, other),
        throwsArgumentError);
  });
}
