import 'dart:async';

import 'package:flutter/widgets.dart';

import 'terminal_grid_painter.dart';
import 'terminal_keys.dart';
import 'terminal_view_controller.dart';

/// One outstanding revision-scoped query per open widget. A newer frame
/// removes every decoration immediately. Scrolling only changes projection.
class TerminalFind {
  TerminalFind(this.owner, this.changed);
  final TerminalSurface owner;
  final VoidCallback changed;
  final input = TextEditingController();
  final focus = FocusNode(debugLabel: 'terminal find');
  List<GridSelection> matches = const [];
  int index = -1;
  bool regex = false, sensitive = false, whole = false;
  bool limited = false;
  String? error;
  Timer? _timer;
  int _generation = 0;
  int _content = -1;
  bool _running = false, _again = false, _disposed = false;

  String get label =>
      error ??
      (input.text.isEmpty
          ? ''
          : matches.isEmpty
              ? (_timer != null || _running ? '…' : '无结果')
              : '${index + 1}/${matches.length}${limited ? '+' : ''}');
  GridSelection? get active => index < 0 ? null : matches[index];

  void frame() {
    if (_content != owner.screen.content) refresh();
  }

  bool _first = false;
  void refresh({bool first = false}) {
    if (_disposed) return;
    _first = first;
    _generation++;
    _content = owner.screen.content;
    _timer?.cancel();
    _timer = null;
    matches = const [];
    error = null;
    limited = false;
    index = -1;
    _again = false;
    if (input.text.isNotEmpty) {
      _timer = Timer(const Duration(milliseconds: 65), () {
        _timer = null;
        unawaited(_search());
      });
    }
    changed();
  }

  Future<void> _search() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    final generation = _generation, content = _content;
    bool valid() =>
        !_disposed &&
        generation == _generation &&
        !owner.closed &&
        content == owner.screen.content;
    try {
      final result = await (owner as TerminalSelectionSource).selection({
        'content': content,
        'find': input.text,
        'regex': regex,
        'whole': whole,
        'sensitive': sensitive
      });
      if (!valid()) return;
      if (result == null || result['content'] != content) {
        error = '查找不可用';
      } else if (result['error'] != null) {
        error = switch (result['error']) {
          'InvalidRegex' => '正则无效',
          'SearchTimeout' => '查找超时',
          _ => '查询过长',
        };
      } else {
        final ranges = <GridSelection>[];
        for (final row in (result['matches'] as List).take(20000)) {
          final r = (row as List).cast<int>();
          ranges.add(GridSelection((x: r[0], y: r[1]), (x: r[2], y: r[3])));
        }
        limited = result['limited'] == true;
        matches = ranges;
        index = _first && ranges.isNotEmpty ? 0 : ranges.length - 1;
        _reveal();
      }
    } on Object {
      if (valid()) error = '查找不可用';
    } finally {
      _running = false;
      if (valid()) changed();
      if (!_disposed && _again) {
        _again = false;
        unawaited(_search());
      }
    }
  }

  void command(String id) {
    switch (id) {
      case terminalFindFocus:
        focus.requestFocus();
        input.selection =
            TextSelection(baseOffset: 0, extentOffset: input.text.length);
        return;
      case terminalFindCase:
        sensitive = !sensitive;
      case terminalFindWord:
        whole = !whole;
      case terminalFindRegex:
        regex = !regex;
      case terminalFindNext:
      case terminalFindPrevious:
        if (matches.isEmpty) return;
        index = (index + (id == terminalFindNext ? 1 : -1)) % matches.length;
        _reveal();
        changed();
        return;
      default:
        return;
    }
    refresh();
  }

  void _reveal() {
    final range = active;
    if (range == null) return;
    final s = owner.screen;
    if (range.start.y < s.viewport || range.end.y >= s.viewport + s.height) {
      final target = (range.start.y - s.height ~/ 2).clamp(0, s.base);
      owner.scroll(target - s.viewport);
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    matches = const [];
    index = -1;
    // Let the text field detach before its controller is disposed.
    scheduleMicrotask(() {
      focus.dispose();
      input.dispose();
    });
  }
}

/// The result set is sorted by absolute row. Skip directly to visible hits.
class TerminalFindPainter extends CustomPainter {
  TerminalFindPainter(TerminalFind state, this.metrics, this.appearance)
      : ranges = state.matches,
        index = state.index,
        viewport = state.owner.screen.viewport,
        rows = state.owner.screen.height,
        cols = state.owner.screen.cols;
  final List<GridSelection> ranges;
  final int index, viewport, rows, cols;
  final TerminalMetrics metrics;
  final TerminalAppearance? appearance;
  @override
  void paint(Canvas canvas, Size size) {
    int low = 0, high = ranges.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (ranges[mid].end.y < viewport) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final fill = Paint(),
        outline = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
    for (var i = low; i < ranges.length; i++) {
      final r = ranges[i];
      if (r.start.y >= viewport + rows) break;
      final active = i == index;
      final key = active ? 'terminal.findMatch' : 'terminal.findMatchHighlight';
      final bg = Color(appearance?.colors['${key}Background'] ??
          (active ? 0xaaff9632 : 0x66e7bf46));
      fill.color = bg.a > 0.75 ? bg.withValues(alpha: 0.65) : bg;
      final border = appearance?.colors['${key}Border'];
      if (border != null) outline.color = Color(border);
      for (var y = r.start.y.clamp(viewport, viewport + rows - 1);
          y <= r.end.y && y < viewport + rows;
          y++) {
        final left = y == r.start.y ? r.start.x : 0;
        final right = y == r.end.y ? r.end.x + 1 : cols;
        final rect = Rect.fromLTWH(
            left * metrics.width,
            (y - viewport) * metrics.height,
            (right - left) * metrics.width,
            metrics.height);
        canvas.drawRect(rect, fill);
        if (border != null) canvas.drawRect(rect.deflate(0.5), outline);
      }
    }
  }

  @override
  bool shouldRepaint(TerminalFindPainter old) =>
      ranges != old.ranges ||
      index != old.index ||
      viewport != old.viewport ||
      cols != old.cols ||
      rows != old.rows ||
      metrics != old.metrics ||
      appearance != old.appearance;
}
