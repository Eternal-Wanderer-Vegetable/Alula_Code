import 'package:alula_app/editor/editor_rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const text = 'prefix\r\n中文 😀\r\nlast\r\noutside';
  const origin = 250;
  const size = Size(480, 128);
  const style = TextStyle(fontFamily: 'Ahem', fontSize: 16, height: 1);
  const fill = Color(0xff11aa22), border = Color(0xff2266ff);

  TestRecordingCanvas record(EditorRangeDecoration decoration) {
    final canvas = TestRecordingCanvas();
    for (final background in [true, false]) {
      EditorRangeDecorationPainter(
        text: text,
        windowVersion: 3,
        windowStartUtf16: origin,
        decorations: [decoration],
        style: style,
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
        padding: EdgeInsets.zero,
        scrollController: null,
        paintBackgrounds: background,
      ).paint(canvas, size);
    }
    expect(canvas.getSaveCount(), 0);
    return canvas;
  }

  Iterable<List<dynamic>> calls(TestRecordingCanvas canvas, Symbol method) =>
      canvas.invocations
          .where((entry) => entry.invocation.memberName == method)
          .map((entry) => entry.invocation.positionalArguments);

  test('a whole-line block excludes the row after CRLF and paints one suffix',
      () {
    final start = text.indexOf('中文'), end = text.indexOf('outside');
    final canvas = record(EditorRangeDecoration(
      documentVersion: 3,
      startUtf16: origin + start,
      endUtf16: origin + end,
      wholeLine: true,
      backgroundColor: fill,
      borderColor: border,
      borderWidth: 2,
      afterText: ' (Current Change)',
    ));
    final metrics = TextPainter(
      text: const TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: size.width);
    addTearDown(metrics.dispose);
    final first =
        metrics.getOffsetForCaret(TextPosition(offset: start), Rect.zero);
    final outside =
        metrics.getOffsetForCaret(TextPosition(offset: end), Rect.zero);
    final last = metrics
        .getBoxesForSelection(TextSelection(
          baseOffset: text.indexOf('last'),
          extentOffset: end - 2,
        ))
        .single;
    final block = calls(canvas, #drawRect).single;
    final rect = block.first as Rect;
    expect(rect, Rect.fromLTRB(0, first.dy, size.width, outside.dy));
    expect((block.last as Paint).color.toARGB32(), fill.toARGB32());
    final outline = calls(canvas, #drawRRect).single;
    expect((outline.first as RRect).outerRect, rect.deflate(1));
    expect((outline.last as Paint).style, PaintingStyle.stroke);
    expect((outline.last as Paint).color.toARGB32(), border.toARGB32());
    final suffix = calls(canvas, #drawParagraph).single.last as Offset;
    expect(suffix.dx, closeTo(last.right, 0.01));
    expect(suffix.dy, greaterThan(first.dy));
    expect(suffix.dy, lessThan(outside.dy));
  });

  test('a clipped range does not show a suffix at the window edge', () {
    final canvas = record(EditorRangeDecoration(
        documentVersion: 3,
        startUtf16: origin,
        endUtf16: origin + text.length + 1,
        wholeLine: true,
        backgroundColor: fill,
        afterText: ' (Incoming Change)'));
    expect(calls(canvas, #drawRect), hasLength(1));
    expect(calls(canvas, #drawParagraph), isEmpty);
  });

  test('ordinary highlights and borders stay within the selected glyphs', () {
    final canvas = record(const EditorRangeDecoration(
      documentVersion: 3,
      startUtf16: origin + 1,
      endUtf16: origin + 3,
      backgroundColor: fill,
      borderColor: border,
    ));
    expect(calls(canvas, #drawRect), isEmpty);
    expect(calls(canvas, #drawParagraph), isEmpty);
    final boxes = calls(canvas, #drawRRect)
        .map((args) => (args.first as RRect).outerRect);
    expect(boxes, hasLength(2));
    expect(boxes.first, boxes.last);
    expect(boxes.first.left, greaterThan(0));
    expect(boxes.first.right, lessThan(size.width));
  });

  test('overview uses absolute document offsets and skips stale versions', () {
    final canvas = TestRecordingCanvas();
    EditorOverviewRulerPainter(
      documentVersion: 3,
      totalUtf16Length: 1000,
      decorations: const [
        EditorRangeDecoration(
            documentVersion: 2,
            startUtf16: 20,
            endUtf16: 100,
            overviewRulerColor: border),
        EditorRangeDecoration(
            documentVersion: 3,
            startUtf16: 600,
            endUtf16: 700,
            overviewRulerColor: fill),
        EditorRangeDecoration(
            documentVersion: 3,
            startUtf16: 999,
            endUtf16: 1000,
            overviewRulerColor: border),
      ],
    ).paint(canvas, const Size(6, 200));
    final marks = calls(canvas, #drawRect);
    expect(marks.map((args) => args.first), [
      const Rect.fromLTRB(0, 120, 6, 140),
      const Rect.fromLTRB(0, 197, 6, 200),
    ]);
    expect(marks.map((args) => (args.last as Paint).color.toARGB32()),
        [fill.toARGB32(), border.toARGB32()]);
  });
}
