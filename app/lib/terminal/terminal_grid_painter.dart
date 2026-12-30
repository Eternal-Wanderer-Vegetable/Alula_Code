import 'dart:math' as math;
import 'package:flutter/widgets.dart';

import 'terminal_view_controller.dart';

/// Fixed logical cell size for the initial viewport host.
class TerminalMetrics {
  const TerminalMetrics(
      {this.width = 9,
      this.height = 18,
      this.fontSize = 14,
      this.fontFamily = 'Consolas'})
      : assert(width > 0 && height > 0 && fontSize > 0);
  final double width, height, fontSize;
  final String fontFamily;

  TerminalDimensions fit(Size size) {
    final cols = (size.width / width).floor().clamp(1, 512);
    return (
      cols: cols,
      rows:
          (size.height / height).floor().clamp(1, math.min(256, 32768 ~/ cols))
    );
  }

  TerminalPosition hit(Offset point, TerminalScreen screen) => (
        x: (point.dx / width).floor().clamp(0, screen.cols - 1),
        y: (point.dy / height).floor().clamp(0, screen.height - 1)
      );
}

class GridSelection {
  GridSelection(TerminalPosition from, TerminalPosition to)
      : start = _before(from, to) ? from : to,
        end = _before(from, to) ? to : from;
  final TerminalPosition start, end;
  static bool _before(TerminalPosition a, TerminalPosition b) =>
      a.y < b.y || a.y == b.y && a.x <= b.x;

  bool includes(int y, int left, int right) =>
      y >= start.y &&
      y <= end.y &&
      (y > start.y || right > start.x) &&
      (y < end.y || left <= end.x);

  String text(TerminalScreen screen) {
    final buffer = StringBuffer();
    for (var y = start.y; y <= end.y && y < screen.height; y++) {
      final row = screen.rows[y];
      final first = y == start.y ? row.hit(start.x)[2] : 0;
      final last = y == end.y ? row.hit(end.x)[3] : row.text.length;
      if (y != start.y && !row.wrapped) buffer.write('\n');
      final part = row.text.substring(first, last);
      buffer.write(y == end.y ? part : part.trimRight());
    }
    return buffer.toString();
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
      {this.focused = false, this.selection})
      : revision = screen.revision;
  final TerminalScreen screen;
  final TerminalMetrics metrics;
  final TerminalGlyphs glyphs;
  final int revision;
  final bool focused;
  final GridSelection? selection;

  @override
  void paint(Canvas canvas, Size size) {
    final palette = screen.palette;
    final indexed = palette['indexed'] as List;
    final defaultBg = Color(palette['bg'] as int);
    final defaultFg = Color(palette['fg'] as int);
    final cursorColor = Color(palette['cursor'] as int);
    Color resolve(int code, Color defaultColor) => code < 0
        ? defaultColor
        : Color(
            code < 256 ? indexed[code] as int : 0xff000000 | (code & 0xffffff));
    // Adjacent fractional cell edges must not blend twice into the backdrop.
    final paint = Paint()..isAntiAlias = false;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, paint..color = defaultBg);
    final width = metrics.width, height = metrics.height;
    final cursor = screen.cursor;
    for (var y = 0; y < screen.height && y * height < size.height; y++) {
      final row = screen.rows[y];
      var styleIndex = 0;
      for (final span in row.spans) {
        final left = span[0], right = span[1];
        if (left * width >= size.width) break;
        while (row.styles[styleIndex][0] <= left) {
          styleIndex++;
        }
        final run = row.styles[styleIndex];
        final flags = run[1];
        var fg = resolve(run[2], defaultFg);
        var bg = resolve(run[3], defaultBg);
        if (flags & 32 != 0) (fg, bg) = (bg, fg);
        if (flags & 2 != 0) fg = Color.lerp(bg, fg, 0.5)!;
        if (selection?.includes(y, left, right) == true) {
          bg = const Color(0xff264f78);
        }
        final caret = screen.cursorVisible &&
            y == cursor.y &&
            left <= cursor.x &&
            cursor.x < right;
        if (caret && focused) {
          fg = bg;
          bg = cursorColor;
        }
        final cell = Rect.fromLTRB(
            left * width, y * height, right * width, (y + 1) * height);
        if (bg != defaultBg) canvas.drawRect(cell, paint..color = bg);
        if (caret && !focused) {
          canvas.drawRect(
              cell.deflate(0.5),
              Paint()
                ..color = cursorColor
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1);
        }
        if (flags & 64 != 0) continue;
        final text = row.text.substring(span[2], span[3]);
        if (text != ' ') {
          final glyph = glyphs.get(
              text,
              TextStyle(
                color: fg,
                fontFamily: metrics.fontFamily,
                fontSize: metrics.fontSize,
                fontWeight:
                    flags & 1 != 0 ? FontWeight.bold : FontWeight.normal,
                fontStyle: flags & 4 != 0 ? FontStyle.italic : FontStyle.normal,
              ));
          final scale = math.min(1.0, cell.width / math.max(1.0, glyph.width));
          canvas.save();
          canvas.clipRect(cell);
          canvas.translate(cell.left, cell.top + (height - glyph.height) / 2);
          if (scale != 1) canvas.scale(scale, 1);
          glyph.paint(canvas, Offset.zero);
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

  @override
  bool shouldRepaint(TerminalGridPainter old) =>
      old.revision != revision ||
      old.screen != screen ||
      old.metrics != metrics ||
      old.focused != focused ||
      old.selection != selection;
}
