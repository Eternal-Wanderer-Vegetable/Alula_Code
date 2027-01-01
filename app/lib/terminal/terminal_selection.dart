part of 'terminal_viewport.dart';

/// Only endpoints survive a scroll. The visible highlight is a projection;
/// history and off-screen text stay in the native session until copy.
mixin _TerminalSelection on State<TerminalViewport> {
  bool get _acceptsInput;
  bool get _pointerAvailable;
  GridSelection? _selection;
  TerminalPosition? _origin;
  TerminalPosition? _extent;
  String _unit = 'character';
  int _selectionContent = -1;
  int _serial = 0;
  int _clicks = 0;
  Duration? _lastClick;
  TerminalPosition? _lastCell;
  Timer? _dragScroll;
  int _speed = 0;
  Future<void>? _resolution;
  bool _expanding = false;
  bool get _hasRange =>
      _selection != null ||
      (_expanding && _origin != null && (_unit == 'word' || _unit == 'line'));
  bool _rerun = false;

  TerminalScreen get _screen => widget.controller.screen;
  TerminalPosition _absolute(TerminalPosition cell) =>
      (x: cell.x, y: cell.y + _screen.viewport);

  void _stopScrolling() {
    _dragScroll?.cancel();
    _dragScroll = null;
    _speed = 0;
  }

  void _forgetSelection() {
    _stopScrolling();
    _serial++;
    _rerun = false;
    _origin = null;
    _extent = null;
    _selection = null;
    _lastClick = null;
    _lastCell = null;
  }

  void _showRange(GridSelection? range) {
    setState(() => _selection = range);
    widget.onSelection
        ?.call(range?.projected(_screen.viewport).text(_screen) ?? '');
  }

  void _selectAll() {
    _forgetSelection();
    _selectionContent = _screen.content;
    _origin = (x: 0, y: 0);
    _extent = (x: _screen.cols - 1, y: _screen.base + _screen.height - 1);
    _unit = 'character';
    _showRange(GridSelection(_origin!, _extent!));
  }

  void _clearRange() {
    _forgetSelection();
    _showRange(null);
  }

  void _beginSelection(TerminalPosition cell, Duration now,
      {required bool column, required bool extend}) {
    final hit = _absolute(cell);
    final previous = _lastClick;
    _serial++;
    _rerun = false;
    if (extend && _origin != null && _selectionContent == _screen.content) {
      _lastClick = null;
      _unit = 'character';
      _extendTo(hit);
      return;
    }
    _selectionContent = _screen.content;
    _clicks = !column &&
            _lastCell == hit &&
            previous != null &&
            now >= previous &&
            now - previous < const Duration(milliseconds: 500)
        ? _clicks % 3 + 1
        : 1;
    _lastClick = column ? null : now;
    _lastCell = hit;
    _origin = hit;
    _extent = hit;
    _unit = column
        ? 'column'
        : switch (_clicks) { 2 => 'word', 3 => 'line', _ => 'character' };
    _showRange(null);
    if (_clicks > 1) _extendTo(hit);
  }

  void _dragSelection(Offset offset, TerminalPosition cell) {
    if (_origin == null) return;
    final height = _screen.height * widget.metrics.height;
    final outside = offset.dy < 0
        ? offset.dy
        : offset.dy > height
            ? offset.dy - height
            : 0.0;
    if (outside == 0 || _screen.alternate) {
      _stopScrolling();
    } else {
      _speed = outside.sign.toInt() *
          (1 + (outside.abs().clamp(0, 50) * 14 / 50).round());
      _dragScroll ??= Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!mounted ||
            !_acceptsInput ||
            !_pointerAvailable ||
            _speed < 0 && _screen.viewport == 0 ||
            _speed > 0 && _screen.viewport == _screen.base) {
          _stopScrolling();
          return;
        }
        widget.controller.scroll(_speed);
      });
    }
    final hit = _absolute(cell);
    if (hit != _origin) _lastClick = null;
    final x = _unit == 'column' || _speed == 0
        ? hit.x
        : _speed < 0
            ? 0
            : _screen.cols - 1;
    _extendTo((x: x, y: hit.y));
  }

  void _selectionFrame() {
    if (_screen.content != _selectionContent || widget.controller.closed) {
      final had = _selection != null;
      _forgetSelection();
      if (had) widget.onSelection?.call('');
    } else if (_speed != 0 && _extent != null) {
      _extendTo((
        x: _extent!.x,
        y: _screen.viewport + (_speed < 0 ? 0 : _screen.height - 1)
      ));
    }
  }

  void _extendTo(TerminalPosition target) {
    final origin = _origin;
    if (origin == null) return;
    _extent = target;
    _serial++;
    if (_unit == 'column') {
      final left = origin.x < target.x ? origin.x : target.x;
      final right = origin.x > target.x ? origin.x : target.x;
      _showRange(left == right
          ? null
          : GridSelection((
              x: left,
              y: origin.y < target.y ? origin.y : target.y
            ), (
              x: right - 1,
              y: origin.y > target.y ? origin.y : target.y
            ), column: true));
    } else if (_unit == 'character') {
      _showRange(GridSelection(origin, target));
    } else {
      _rerun = true;
      if (!_expanding) _resolution = _expand();
    }
  }

  Map<String, Object?> _query(
          TerminalPosition a, TerminalPosition b, String unit, bool extract) =>
      {
        'content': _selectionContent,
        'from': [a.x, a.y],
        'to': [b.x, b.y],
        'unit': unit,
        'extract': extract,
        'separators': widget.appearance?.wordSeparators ??
            TerminalAppearance.defaultWordSeparators,
      };

  // One in flight and one coalesced target. A resize, output or newer drag
  // invalidates the result even if the target columns happen to match.
  Future<void> _expand() async {
    _expanding = true;
    try {
      while (mounted && _rerun) {
        _rerun = false;
        final owner = widget.controller, serial = _serial;
        if (owner is! TerminalSelectionSource) return;
        final result = await (owner as TerminalSelectionSource)
            .selection(_query(_origin!, _extent!, _unit, false));
        if (!mounted ||
            serial != _serial ||
            !_acceptsInput ||
            result == null ||
            !identical(owner, widget.controller) ||
            _screen.content != _selectionContent) {
          continue;
        }
        if (result
            case {
              'start': [final int x, final int y],
              'end': [final int u, final int v]
            }) {
          _showRange(GridSelection((x: x, y: y), (x: u, y: v)));
        }
      }
    } finally {
      _expanding = false;
    }
  }

  Future<bool> _wordForMenu(TerminalPosition cell) async {
    final owner = widget.controller;
    final hit = _absolute(cell);
    final span = _screen.rows[cell.y].hit(cell.x);
    if (_selection?.includes(hit.y, span[0], span[1]) == true ||
        owner is! TerminalSelectionSource) {
      return false;
    }
    final serial = _serial, content = _screen.content;
    final result = await (owner as TerminalSelectionSource).selection({
      ..._query(hit, hit, 'word', false),
      'content': content,
    });
    if (!mounted ||
        !_acceptsInput ||
        !identical(owner, widget.controller) ||
        serial != _serial ||
        content != _screen.content) {
      return false;
    }
    if (result
        case {
          'start': [final int x, final int y],
          'end': [final int u, final int v]
        }) {
      final range = GridSelection((x: x, y: y), (x: u, y: v));
      if (range.projected(_screen.viewport).text(_screen).trim().isEmpty) {
        return false;
      }
      _forgetSelection();
      _selectionContent = content;
      _unit = 'word';
      _origin = hit;
      _extent = hit;
      _showRange(range);
      return true;
    }
    return false;
  }

  Future<String?> _readRange(GridSelection range) async {
    final owner = widget.controller;
    if (range.start.y >= _screen.viewport &&
        range.end.y < _screen.viewport + _screen.height) {
      return range.projected(_screen.viewport).text(_screen,
          newline:
              defaultTargetPlatform == TargetPlatform.windows ? '\r\n' : '\n');
    }
    if (owner is! TerminalSelectionSource) return null;
    final result = await (owner as TerminalSelectionSource).selection(_query(
        range.start, range.end, range.column ? 'column' : 'character', true));
    return result?['text'] as String?;
  }
}
