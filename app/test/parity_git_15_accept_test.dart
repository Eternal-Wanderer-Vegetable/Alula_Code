import 'package:alula_app/editor/merge_marker_accept.dart';
import 'package:alula_app/editor/merge_markers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'choosing either or both sides preserves UTF-16 content and exact line endings',
      () {
    const prefix = '\uFEFF前言 😀\r\n';
    const current = '\uFEFF本地 👩‍💻\r\n第二行\r\n';
    const incoming = '传入 🐙\n';
    const text = '$prefix<<<<<<< HEAD\r\n$current'
        '||||||| base\r\n祖先\r\n||||||| older\n更早\n'
        '=======\r\n$incoming>>>>>>> topic';
    final block = MergeMarkers.parse(text).blocks.single;
    expect(block.start, prefix.length);
    expect(block.end, text.length);
    expect(block.acceptedText(text, MergeMarkerChoice.current), current);
    expect(block.acceptedText(text, MergeMarkerChoice.incoming), incoming);
    final both = block.acceptedText(text, MergeMarkerChoice.both);
    expect(both, '$current$incoming');
    expect(text.replaceRange(block.start, block.end, both),
        '$prefix$current$incoming');
  });

  for (final eol in ['\n', '\r\n']) {
    final kind = eol == '\n' ? 'LF' : 'CRLF';
    test('$kind single-side deletion only strips exactly one empty line', () {
      for (final content in ['', eol, '$eol$eol', ' \t$eol', '正文$eol']) {
        final text =
            '<<<<<<< a$eol$content=======$eol$content>>>>>>> b${eol}tail';
        final block = MergeMarkers.parse(text).blocks.single;
        final single = content == eol ? '' : content;
        expect(block.acceptedText(text, MergeMarkerChoice.current), single);
        expect(block.acceptedText(text, MergeMarkerChoice.incoming), single);
        expect(block.acceptedText(text, MergeMarkerChoice.both),
            '$content$content');
        expect(text.substring(block.end), 'tail');
      }
    });
  }

  test(
      'all ancestors are excluded and the last splitter column remains on the splitter',
      () {
    const text = '前😀\r\n<<<<<<< ours\r\n甲\r\n'
        '||||||| one\r\n旧版\r\n||||||| two\r\n'
        '=======\r\n乙\r\n>>>>>>> theirs\r\nafter';
    final block = MergeMarkers.parse(text).blocks.single;
    final location = block.locationAt;
    expect(location(block.start - 1), MergeMarkerLocation.outside);
    expect(location(block.start), MergeMarkerLocation.current);
    expect(location(text.indexOf('甲')), MergeMarkerLocation.current);
    expect(location(text.indexOf('||||||| one')), MergeMarkerLocation.ancestor);
    expect(location(text.indexOf('旧版')), MergeMarkerLocation.ancestor);
    expect(location(text.indexOf('||||||| two')), MergeMarkerLocation.ancestor);
    final split = text.indexOf('=======');
    for (var column = 0; column <= 7; column++) {
      expect(location(split + column), MergeMarkerLocation.splitter);
    }
    expect(location(text.indexOf('乙')), MergeMarkerLocation.incoming);
    expect(location(text.indexOf('>>>>>>>')), MergeMarkerLocation.incoming);
    expect(location(block.end), MergeMarkerLocation.incoming);
    expect(location(block.end + 1), MergeMarkerLocation.outside);
  });

  test(
      'adjacent standard conflicts use the first containing block at a shared caret',
      () {
    const text = '<<<<<<< a\n=======\nright\n>>>>>>> b\n'
        '<<<<<<< c\nleft\n=======\n>>>>>>> d';
    final markers = MergeMarkers.parse(text);
    final first = markers.blocks.first, second = markers.blocks.last;
    expect(
        first.locationAt(first.splitterStart - 1), MergeMarkerLocation.current);
    expect(first.locationAt(first.splitterStart), MergeMarkerLocation.splitter);
    expect(
        first.locationAt(first.splitterEnd + 1), MergeMarkerLocation.incoming);
    expect(markers.at(second.start)!.locationAt(second.start),
        MergeMarkerLocation.incoming);
    expect(second.locationAt(second.start + 1), MergeMarkerLocation.current);
    expect(second.locationAt(text.length), MergeMarkerLocation.incoming);
    expect(first.acceptedText(text, MergeMarkerChoice.both), 'right\n');
    expect(second.acceptedText(text, MergeMarkerChoice.both), 'left\n');
  });
}
