part of 'terminal_viewport.dart';

bool _canNavigate(TerminalScreen screen, String? id) {
  if (screen.alternate) return false;
  if (id == terminalSelectPreviousLine || id == terminalSelectNextLine) {
    return true;
  }
  if (id == null) return screen.integration.marks;
  if (!terminalMarkCommands.containsKey(id)) return false;
  return screen.integration.commands ||
      (screen.integration.marks && !_copyCommand(id));
}

bool _copyCommand(String? id) =>
    id == terminalCopyLast ||
    id == terminalCopyOutput ||
    id == terminalCopyBoth;

typedef _MarkRow = ({int row, int last});
typedef _MarkData = Map<String, Object?>;

int? _row(Object? point) => switch (point) {
      [int _, final int row] => row,
      _ => null,
    };

/// Local to one viewport and content version. Never cache command text.
class _MarkState {
  int content = -1, generation = 0;
  int? current, anchor;
  bool bottom = true;
  _MarkRow? highlight;
  Timer? outline;

  void reset() {
    generation++;
    content = -1;
    current = anchor = null;
    bottom = true;
    highlight = null;
    outline?.cancel();
    outline = null;
  }

  _MarkRow? step(TerminalScreen screen, List<_MarkRow> rows,
      {required bool previous, required bool select, required bool line}) {
    final last = screen.base + screen.height - 1;
    final view = screen.viewport;
    final from = current ?? (bottom ? last : 0);
    if (select) {
      anchor ??= from;
    } else {
      anchor = null;
    }
    if (line) {
      final cursor = screen.cursor.y + view;
      final at = current ?? (bottom ? cursor : 0);
      final row = (at + (previous ? -1 : 1)).clamp(0, last);
      if (current == null && bottom != previous) return null;
      current = row;
      return (row: row, last: row);
    }
    final manual = current == null
        ? view != (bottom ? screen.base : 0)
        : from < view || from >= view + screen.height;
    final start = manual ? view : current ?? (bottom ? last + 1 : -1);
    final target = previous
        ? rows.reversed.where((r) => r.row < start).firstOrNull
        : rows.where((r) => r.row > start).firstOrNull;
    current = target?.row;
    if (target == null) bottom = !previous;
    return target;
  }
}

List<_MarkRow> _destinations(TerminalScreen screen, _MarkData history) {
  final result = <_MarkRow>[];
  if (screen.integration.commands) {
    final commands = (history['commands'] as List).cast<_MarkData>();
    final active = history['active'] as _MarkData?;
    for (final record in [...commands, if (active != null) active]) {
      final start = _row(record['prompt']), executed = _row(record['executed']);
      if (start == null ||
          (identical(record, active)
              ? executed == null
              : record['exit'] == null)) {
        continue;
      }
      final last = executed != null && executed > start ? executed - 1 : start;
      result.add((row: start, last: last));
    }
  } else {
    for (final mark in (history['marks'] as List).cast<_MarkData>()) {
      final row = _row(mark['at']);
      if (mark['hidden'] != true && row != null) {
        result.add((row: row, last: row));
      }
    }
  }
  result.sort((a, b) => a.row.compareTo(b.row));
  return result;
}

extension _TerminalMarks on _TerminalViewportState {
  Future<bool> _markCommand(String? id,
      {String? start, String? end, bool highlight = true}) async {
    final source = widget.controller;
    if (!_acceptsInput ||
        !_canNavigate(_screen, id) ||
        source is! TerminalSelectionSource) {
      return false;
    }
    final line =
        id == terminalSelectPreviousLine || id == terminalSelectNextLine;
    final content = _screen.content;
    if (_marks.content != content) _marks.reset();
    _marks.content = content;
    final generation = ++_marks.generation, focus = _focusGeneration;
    bool valid() =>
        mounted &&
        _acceptsInput &&
        focus == _focusGeneration &&
        generation == _marks.generation &&
        identical(source, widget.controller) &&
        content == _screen.content &&
        !_screen.alternate;
    final query = source as TerminalSelectionSource;
    try {
      final data = line
          ? null
          : await query.selection({'content': content, 'commands': true});
      if (!valid() || (!line && data?['content'] != content)) return false;
      if (_copyCommand(id)) {
        final record = (data!['commands'] as List).cast<_MarkData>().lastOrNull;
        if (record == null) return false;
        final text = await _commandText(query, record, id!, content);
        if (!valid() || !_canUseClipboard || text == null || text.isEmpty) {
          return false;
        }
        await Clipboard.setData(ClipboardData(text: text))
            .timeout(TerminalClipboard.timeout);
        return true;
      }

      if (start != null) {
        final marks = (data!['marks'] as List).cast<_MarkData>().reversed;
        // Hidden marks can be addressed explicitly, but never decorated.
        _MarkData? named(String name) =>
            marks.where((m) => m['id'] == name).firstOrNull;
        final mark = named(start);
        final row = _row(mark?['at']);
        if (start.isEmpty || row == null) return false;
        final last = end == null ? row : _row(named(end)?['at']);
        _marks.current = row;
        _marks.anchor = null;
        _revealMark((row: row, last: last != null && last >= row ? last : row),
            top: true, highlight: highlight && mark?['hidden'] != true);
        return true;
      }

      final rows = line ? <_MarkRow>[] : _destinations(_screen, data!);
      if (!line && rows.isEmpty) return false;
      final previous = id == terminalPreviousCommand ||
          id == terminalSelectPreviousCommand ||
          id == terminalSelectPreviousLine;
      final select = line ||
          id == terminalSelectPreviousCommand ||
          id == terminalSelectNextCommand;
      final target = _marks.step(_screen, rows,
          previous: previous, select: select, line: line);
      _revealMark(target);
      if (select) {
        final from = _marks.anchor!;
        final to = _marks.current ??
            (_marks.bottom ? _screen.base + _screen.height - 1 : 0);
        _forgetSelection();
        _selectionContent = content;
        _unit = 'character';
        _anchor = null;
        if (from == to) {
          _showRange(null);
        } else {
          _origin = (x: 0, y: from < to ? from : to);
          _extent = (x: _screen.cols - 1, y: (from > to ? from : to) - 1);
          _showRange(GridSelection(_origin!, _extent!));
          _selectionFinished();
        }
      }
      return true;
    } on Object {
      // Renderer disconnect, stale content and unavailable clipboard all
      // leave the previous clipboard untouched. Never retry on another tab.
      return false;
    }
  }

  Future<String?> _commandText(TerminalSelectionSource source, _MarkData record,
      String id, int content) async {
    final command = record['command'] as String? ?? '';
    if (id == terminalCopyLast) return command;
    final first = _row(record['executed']), end = _row(record['end']);
    if (first == null || end == null || end <= first) return null;
    final result = await source.selection({
      'content': content,
      'from': [0, first],
      'to': [_screen.cols - 1, end - 1],
      'unit': 'character',
      'separators': '',
      'extract': true,
    });
    if (result == null || result['content'] != content) return null;
    final text = result['text'] as String?;
    if (text == null) return null;
    // TerminalCommand.getOutput joins soft wraps and appends LF to every
    // hard line, including the last one, on every platform.
    final output = text.replaceAll('\r\n', '\n');
    return id == terminalCopyBoth && command.isNotEmpty
        ? '$command\n$output\n'
        : '$output\n';
  }

  void _revealMark(_MarkRow? target,
      {bool top = false, bool highlight = true}) {
    _marks.outline?.cancel();
    _marks.outline = null;
    _marks.highlight = highlight ? target : null;
    if (_marks.highlight != null) {
      _marks.outline = Timer(const Duration(milliseconds: 350), () {
        _marks.outline = null;
        if (mounted) _refreshMarks();
      });
    }
    _refreshMarks();
    final view = _screen.viewport;
    if (target == null) {
      widget.controller.scroll((_marks.bottom ? _screen.base : 0) - view);
    } else if (target.row < view || target.row >= view + _screen.height) {
      final y =
          (target.row - (top ? 0 : _screen.height ~/ 4)).clamp(0, _screen.base);
      widget.controller.scroll(y - view);
    }
  }

  CustomPainter? _markPainter() {
    final h = _marks.highlight;
    if (h == null || _marks.content != _screen.content) return null;
    return _MarkPainter(
        (h.row - _screen.viewport) * widget.metrics.height,
        (h.last + 1 - _screen.viewport) * widget.metrics.height,
        Color(widget.appearance?.colors['focusBorder'] ?? 0xff007fd4),
        _marks.outline != null);
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.top, this.bottom, this.color, this.outline);
  final double top, bottom;
  final Color color;
  final bool outline;
  @override
  void paint(Canvas canvas, Size size) {
    if (bottom <= 0 || top >= size.height) return;
    final paint = Paint()..color = color;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (outline) {
      // Use logical pixels on every DPR and fill each corner exactly once.
      canvas.drawRect(Rect.fromLTRB(0, top, size.width, top + 1), paint);
      canvas.drawRect(Rect.fromLTRB(0, bottom - 1, size.width, bottom), paint);
      canvas.drawRect(Rect.fromLTRB(0, top + 1, 1, bottom - 1), paint);
      canvas.drawRect(
          Rect.fromLTRB(size.width - 1, top + 1, size.width, bottom - 1),
          paint);
    } else {
      canvas.drawRect(Rect.fromLTRB(0, top, 5, bottom), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.top != top ||
      old.bottom != bottom ||
      old.color != color ||
      old.outline != outline;
}
