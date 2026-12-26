import 'package:alula_app/editor/merge_markers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const emptySides = '<<<<<<<\n=======\n>>>>>>>\n';

  test('UTF-16 ranges keep CRLF and an unterminated footer at EOF', () {
    const text =
        '前😀\r\n<<<<<<< 当前😀\r\n甲👩‍💻\r\n=======\r\n乙😀\r\n>>>>>>> 对方';
    final markers = MergeMarkers.parse(text);
    final block = markers.blocks.single;
    final a = block.current, b = block.incoming;
    expect(block.ancestors, isEmpty);
    expect((block.startLine, block.splitterLine, block.endLine), (1, 3, 5));
    expect((block.start, block.end), (5, 51));
    expect(block.end, text.length);
    expect(
        (a.headerLine, a.headerStart, a.headerEnd, a.name), (1, 5, 17, '当前😀'));
    expect((a.contentStart, a.decorationEnd, a.contentEnd), (19, 25, 27));
    expect((block.splitterStart, block.splitterEnd), (27, 34));
    expect((b.contentStart, b.decorationEnd, b.contentEnd), (36, 39, 41));
    expect(
        (b.headerLine, b.headerStart, b.headerEnd, b.name), (5, 41, 51, '对方'));
    expect(markers.at(4), isNull);
    for (final offset in [5, 19, 27, 34, 41, text.length]) {
      expect(markers.at(offset), same(block));
    }
  });

  test('diff3 ancestors each end at the next marker and may be empty', () {
    const text = '<<<<<<< ours\n||||||| base 1\n祖先\r\n\r\n'
        '||||||| base 2\r=======\n>>>>>>> theirs\nnext';
    final block = MergeMarkers.parse(text).blocks.single;
    final first = block.ancestors.first, second = block.ancestors.last;
    expect(block.ancestors.map((a) => a.name), ['base 1', 'base 2']);
    expect(
        (first.headerLine, second.headerLine, block.splitterLine), (1, 4, 5));
    expect(block.current.contentEnd, first.headerStart);
    expect(first.contentEnd, second.headerStart);
    expect(text.substring(first.contentStart, first.contentEnd), '祖先\r\n\r\n');
    expect(text.substring(first.contentStart, first.decorationEnd), '祖先\r\n');
    expect(second.contentEnd, block.splitterStart);
    expect(block.incoming.contentEnd, block.incoming.headerStart);
    for (final side in [block.current, second, block.incoming]) {
      expect(side.contentStart, side.contentEnd);
      expect(side.decorationEnd, side.contentStart);
    }
    expect(block.end, text.indexOf('next'));
  });

  test('only column-zero headers and an exact first splitter are tokens', () {
    const text = '\uFEFF<<<<<<< ignored\n=======\n>>>>>>> ignored\n'
        ' <<<<<<< ignored\n=======\n>>>>>>> ignored\n'
        '<<<<<<<Xours\n\uFEFFcontent\n======= \n========\n=======\n'
        '||||||| literal\n=======\n>>>>>>>  theirs ';
    final block = MergeMarkers.parse(text).blocks.single;
    expect(block.startLine, 6);
    expect(block.current.name, 'ours');
    expect(block.incoming.name, ' theirs ');
    expect(block.ancestors, isEmpty);
    expect(text.substring(block.current.contentStart, block.current.contentEnd),
        '\uFEFFcontent\n======= \n========\n');
    expect(
        text.substring(block.incoming.contentStart, block.incoming.contentEnd),
        '||||||| literal\n=======\n');
  });

  test(
      'a missing splitter resets at the footer and a nested start stops the scan',
      () {
    const invalid = '<<<<<<< a\n||||||| old\n>>>>>>> b\n';
    const incomplete = '<<<<<<< a\n=======\n';
    final recovered = MergeMarkers.parse('$invalid$emptySides$incomplete');
    expect(recovered.blocks.single.start, invalid.length);
    expect(recovered.blocks.single.ancestors, isEmpty);
    final nested =
        MergeMarkers.parse('$emptySides$incomplete$emptySides$emptySides');
    expect(nested.blocks.single.end, emptySides.length);
    expect(MergeMarkers.parse('$incomplete$emptySides').blocks, isEmpty);
    expect(MergeMarkers.parse('>>>>>>>\n=======\n<<<<<<<').blocks, isEmpty);
  });

  test(
      'empty and single-block navigation distinguish the already-current block',
      () {
    final empty = MergeMarkers.parse('ordinary text');
    final markers = MergeMarkers.parse('x\n${emptySides}tail');
    final only = markers.blocks.single;
    expect((only.current.name, only.incoming.name), ('', ''));
    expect(only.end, 2 + emptySides.length);
    expect(empty.at(0), isNull);
    for (final forward in [true, false]) {
      MergeMarker? go(int at) => markers.navigate(at, forward: forward);
      expect(empty.navigate(0, forward: forward), isNull);
      expect(go(0), same(only));
      expect(go(only.start), isNull);
      expect(go(only.splitterStart), isNull);
      expect(go(only.end), isNull);
      expect(go(only.end + 1), same(only));
    }
  });

  test('navigation skips the current block and wraps at both ends', () {
    final markers =
        MergeMarkers.parse('p\n${emptySides}gap\n${emptySides}tail');
    final first = markers.blocks.first, last = markers.blocks.last;
    MergeMarker? next(int at) => markers.navigate(at, forward: true);
    MergeMarker? prev(int at) => markers.navigate(at, forward: false);
    expect(prev(0), same(last));
    expect(next(last.end + 1), same(first));
    expect(prev(first.start), same(last));
    expect(next(first.end), same(last));
    expect(markers.at(first.end + 1), isNull);
    expect(prev(first.end + 1), same(first));
    expect(next(first.end + 1), same(last));
    expect(prev(last.splitterStart), same(first));
    expect(next(last.start), same(first));
  });

  test('adjacent blocks share the end caret and navigation excludes both', () {
    final markers = MergeMarkers.parse(emptySides * 4);
    final blocks = markers.blocks;
    final joint = blocks[2].start;
    expect(joint, blocks[1].end);
    expect(markers.at(joint), same(blocks[1]));
    expect(markers.at(joint + 1), same(blocks[2]));
    expect(markers.navigate(joint, forward: false), same(blocks[0]));
    expect(markers.navigate(joint, forward: true), same(blocks[3]));
  });

  test('over-budget snapshots never publish a partial set of conflicts', () {
    final full = emptySides * 4096;
    expect(MergeMarkers.parse(full).blocks, hasLength(4096));
    expect(MergeMarkers.parse('$full$emptySides').blocks, isEmpty);
    const ancestor = '||||||| base\n';
    String withBases(int count) =>
        '<<<<<<<\n${ancestor * count}=======\n>>>>>>>\n';
    final maximum = withBases(4096);
    expect(
        MergeMarkers.parse(maximum).blocks.single.ancestors, hasLength(4096));
    expect(MergeMarkers.parse('$maximum${withBases(1)}').blocks, isEmpty);
    expect(MergeMarkers.parse('$emptySides${withBases(4097)}').blocks, isEmpty);
  });
}
