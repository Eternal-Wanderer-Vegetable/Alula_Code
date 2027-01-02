import 'dart:math' as math;
import 'package:flutter/widgets.dart';

import '../theme/workbench_typography.dart';
import 'terminal_colors.dart';
import 'terminal_echo.dart';
import 'terminal_font.dart';
import 'terminal_renderer.dart';
export 'terminal_colors.dart';
import 'terminal_view_controller.dart';
export 'terminal_font.dart';

/// A synthetic cell size can be supplied by standalone viewport fixtures.
/// Live surfaces resolve a physical cell for the current font and display.
class TerminalMetrics {
  const TerminalMetrics(
      {this.width = 9,
      this.height = 18,
      this.fontSize = 14,
      String? fontFamily,
      this.font,
      this.dpr = 1})
      : _family = fontFamily,
        assert(width > 0 && height > 0 && fontSize > 0);
  final double width, height, fontSize, dpr;
  final TerminalFontSettings? font;
  final String? _family;
  String get fontFamily =>
      _family ?? font?.families.first ?? WorkbenchFonts.editorFamily();

  // At most one measurement per live settings snapshot. The next display
  // replaces it, and obsolete snapshots never remain strongly referenced.
  static final _latest = Expando<TerminalMetrics>();

  factory TerminalMetrics.measure(TerminalFontSettings settings, double ratio) {
    final dpr = ratio.isFinite && ratio > 0 ? ratio : 1.0;
    final cached = _latest[settings];
    if (cached != null && cached.dpr == dpr) return cached;
    final painter = TextPainter(
        text: TextSpan(
            text: 'W',
            style: settings.style.copyWith(fontWeight: FontWeight.normal)),
        textDirection: TextDirection.ltr,
        maxLines: 1)
      ..layout();
    try {
      final w = (painter.width * dpr).floor() + settings.spacing;
      final h = ((painter.height * dpr).ceil() * settings.lineHeight).floor();
      return _latest[settings] = TerminalMetrics(
          width: math.max(1, w) / dpr,
          height: math.max(1, h) / dpr,
          fontSize: settings.size.toDouble(),
          font: settings,
          dpr: dpr);
    } finally {
      painter.dispose();
    }
  }

  // A physical edge divided by a fractional DPR may land just below its
  // integer column after a round trip through logical coordinates.
  static int _index(double offset, double extent) =>
      (offset / extent + 1e-9).floor();

  TerminalDimensions fit(Size size) {
    final cols = _index(size.width, width).clamp(1, 512);
    return (
      cols: cols,
      rows: _index(size.height, height).clamp(1, math.min(256, 32768 ~/ cols))
    );
  }

  TerminalPosition hit(Offset point, TerminalScreen screen) => (
        x: _index(point.dx, width).clamp(0, screen.cols - 1),
        y: _index(point.dy, height).clamp(0, screen.height - 1)
      );
}

class GridSelection {
  GridSelection(TerminalPosition from, TerminalPosition to,
      {this.column = false})
      : start = _before(from, to) ? from : to,
        end = _before(from, to) ? to : from;
  final TerminalPosition start, end;
  final bool column;

  GridSelection projected(int viewport) => viewport == 0
      ? this
      : GridSelection(
          (x: start.x, y: start.y - viewport), (x: end.x, y: end.y - viewport),
          column: column);

  static bool _before(TerminalPosition a, TerminalPosition b) =>
      a.y < b.y || a.y == b.y && a.x <= b.x;

  bool includes(int y, int left, int right) =>
      y >= start.y &&
      y <= end.y &&
      (column
          ? right > math.min(start.x, end.x) && left <= math.max(start.x, end.x)
          : (y > start.y || right > start.x) && (y < end.y || left <= end.x));

  /// Visible projection only. Cross-page copies go to the session owner.
  String text(TerminalScreen screen, {String newline = '\n'}) {
    final buffer = StringBuffer();
    final top = math.max(0, start.y);
    for (var y = top; y <= end.y && y < screen.height; y++) {
      final row = screen.rows[y];
      if (y != top && (column || !row.wrapped)) buffer.write(newline);
      final first = column
          ? math.min(start.x, end.x)
          : y == start.y
              ? start.x
              : 0;
      final through = column
          ? math.max(start.x, end.x)
          : y == end.y
              ? end.x
              : screen.cols - 1;
      final last = math.min(through, (row.printed ?? screen.cols) - 1);
      if (first > last) continue;
      final part = row.text.substring(row.hit(first)[2], row.hit(last)[3]);
      buffer.write(row.printed == null && y != end.y ? part.trimRight() : part);
    }
    return buffer.toString().replaceAll('\u00a0', ' ');
  }
}

/// Paragraphs are native resources. Retain only the latest 512 glyph/style
/// pairs in this view, even when the shell prints unrelated Unicode continuously.
class TerminalGlyphs {
  final _items = <(String, TextStyle), TextPainter>{};
  int get length => _items.length;
  TextPainter get(String text, TextStyle style) {
    final key = (text, style);
    final found = _items.remove(key);
    if (found == null && _items.length >= 512) {
      _items.remove(_items.keys.first)!.dispose();
    }
    return _items[key] = found ??
        (TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: TextDirection.ltr,
            maxLines: 1)
          ..layout());
  }

  void clear() {
    for (final glyph in _items.values) {
      glyph.dispose();
    }
    _items.clear();
  }
}

class TerminalGridPainter extends CustomPainter {
  TerminalGridPainter(this.screen, this.metrics, this.glyphs,
      {this.header,
      this.headerBackground,
      this.focused = false,
      this.selection,
      this.appearance,
      this.renderer,
      this.prediction,
      this.showCursor = true})
      : generation = renderer?.epoch,
        revision = screen.revision;
  final TerminalRenderer? renderer;
  final TerminalPrediction? prediction;
  final int? generation;
  final TerminalScreen screen;
  final List<TerminalRow>? header;
  final Color? headerBackground;
  final TerminalMetrics metrics;
  final TerminalGlyphs glyphs;
  final int revision;
  final bool focused, showCursor;
  final TerminalAppearance? appearance;
  final GridSelection? selection;

  @override
  void paint(Canvas canvas, Size size) {
    final palette = TerminalPalette(screen.palette, appearance, focused);
    final defaultBg = palette.background;
    // Adjacent fractional cell edges must not blend twice into the backdrop.
    final paint = Paint()..isAntiAlias = false;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
        Offset.zero & size, paint..color = headerBackground ?? defaultBg);
    final width = metrics.width, height = metrics.height;
    final cursor = prediction?.cursor ?? screen.cursor;
    final lines = header ?? screen.rows;
    for (var y = 0; y < lines.length && y * height < size.height; y++) {
      final row = lines[y];
      var styleIndex = 0;
      for (var i = 0; i < row.spans.length; i++) {
        final span = row.spans[i];
        final left = span[0];
        var right = span[1];
        if (left * width >= size.width) break;
        while (row.styles[styleIndex][0] <= left) {
          styleIndex++;
        }
        final preview = prediction?.at(left, y);
        final run = preview == null ? row.styles[styleIndex] : prediction!.run;
        final flags = run[1];
        final selected = selection?.includes(y, left, right) == true;
        final ink = palette.ink(run,
            preview?.codeUnitAt(0) ?? row.text.codeUnitAt(span[2]), selected);
        var fg = ink.fg, bg = ink.bg;
        final caret = showCursor &&
            palette.shape != 'none' &&
            screen.cursorVisible &&
            y == cursor.y &&
            left <= cursor.x &&
            cursor.x < right;
        if (caret && palette.shape == 'block') {
          fg = palette.accent;
          bg = palette.cursor;
        }
        // Shape adjacent single-column characters together. Keep native
        // UTF-16 spans for selection/hits and split at style/caret boundaries.
        final font = metrics.font;
        if (font != null &&
            prediction?.cursor.y != y &&
            font.ligatures &&
            !caret &&
            right == left + 1 &&
            span[3] == span[2] + 1 &&
            row.text.codeUnitAt(span[2]) > 32) {
          final end = _joinEnd(row, i, run[0], y, selected, font);
          right = row.spans[end][1];
          i = end;
        }
        final cell = Rect.fromLTRB(
            left * width, y * height, right * width, (y + 1) * height);
        if (bg != defaultBg) canvas.drawRect(cell, paint..color = bg);
        if (caret && palette.shape != 'block') {
          final cursorPaint = Paint()
            ..color = palette.cursor
            ..isAntiAlias = false;
          final stroke = 1 / metrics.dpr;
          switch (palette.shape) {
            case 'line':
              canvas.drawRect(
                  Rect.fromLTWH(
                      cell.left,
                      cell.top,
                      math.min(cell.width, (appearance?.width ?? 1).toDouble()),
                      cell.height),
                  cursorPaint);
            case 'underline':
              canvas.drawRect(
                  Rect.fromLTWH(
                      cell.left, cell.bottom - stroke, cell.width, stroke),
                  cursorPaint);
            case 'outline':
              canvas.drawRect(
                  cell.deflate(stroke / 2),
                  cursorPaint
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = stroke);
          }
        }
        if (flags & 64 != 0) continue;
        final text = preview ?? row.text.substring(span[2], row.spans[i][3]);
        if (text != ' ') {
          final glyph = glyphs.get(
              text,
              (font?.style ??
                      TextStyle(
                          fontFamily: metrics.fontFamily,
                          fontSize: metrics.fontSize))
                  .copyWith(
                color: fg,
                fontWeight: flags & 1 != 0
                    ? (font?.bold ?? FontWeight.bold)
                    : (font?.normal ?? FontWeight.normal),
                fontStyle: flags & 4 != 0 ? FontStyle.italic : FontStyle.normal,
              ));
          final scale = math.min(1.0, cell.width / math.max(1.0, glyph.width));
          canvas.save();
          canvas.clipRect(cell);
          canvas.translate(cell.left, cell.top);
          if (renderer?.draw(canvas, glyph, metrics.dpr, cell.size, scale) !=
              true) {
            canvas.translate(0, (height - glyph.height) / 2);
            if (scale != 1) canvas.scale(scale, 1);
            glyph.paint(canvas, Offset.zero);
          }
          canvas.restore();
        }
        if (flags & 8 != 0) {
          canvas.drawRect(
              Rect.fromLTWH(cell.left, cell.bottom - 2, cell.width, 1),
              paint..color = fg);
        }
        if (flags & 128 != 0) {
          canvas.drawRect(
              Rect.fromLTWH(cell.left, cell.center.dy, cell.width, 1),
              paint..color = fg);
        }
      }
    }
    canvas.restore();
  }

  int _joinEnd(TerminalRow row, int start, int styleEnd, int y, bool selected,
      TerminalFontSettings font) {
    final first = row.spans[start];
    final offset = first[2];
    for (final match in font.sequences(row.text.codeUnitAt(offset))) {
      final end = start + match.length - 1;
      if (end >= row.spans.length ||
          first[0] + match.length > styleEnd ||
          !row.text.startsWith(match, offset)) {
        continue;
      }
      var valid = true;
      for (var i = start + 1; i <= end; i++) {
        final next = row.spans[i];
        if (next[1] != next[0] + 1 ||
            next[3] != next[2] + 1 ||
            (selection?.includes(y, next[0], next[1]) == true) != selected ||
            screen.cursorVisible && screen.cursor == (x: next[0], y: y)) {
          valid = false;
          break;
        }
      }
      if (valid) return end;
    }
    return start;
  }

  @override
  bool shouldRepaint(TerminalGridPainter old) =>
      old.header != header ||
      old.headerBackground != headerBackground ||
      old.prediction != prediction ||
      old.generation != generation ||
      old.renderer != renderer ||
      old.revision != revision ||
      old.screen != screen ||
      old.metrics != metrics ||
      old.appearance != appearance ||
      old.showCursor != showCursor ||
      old.focused != focused ||
      old.selection != selection;
}
