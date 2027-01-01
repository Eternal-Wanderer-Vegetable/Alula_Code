import 'dart:async';
import 'dart:math' as math;

import 'terminal_view_controller.dart';

class TerminalEchoSettings {
  TerminalEchoSettings._(this.mode, this.threshold, this.style, this.excluded);
  final String mode, style;
  final int threshold;
  final List<String> excluded;
  static const _defaults = ['vim', 'vi', 'nano', 'tmux'];

  factory TerminalEchoSettings.read(Object? Function(String) read) {
    Object? setting(String key) => read('terminal.integrated.localEcho$key');
    return TerminalEchoSettings.decode([
      setting('Enabled'),
      setting('LatencyThreshold'),
      setting('Style'),
      setting('ExcludePrograms')
    ]);
  }

  List<Object> get wire => [mode, threshold, style, excluded];
  factory TerminalEchoSettings.decode(List values) {
    final mode = values[0],
        ms = values[1],
        style = values[2],
        names = values[3];
    final list = names is List ? names : _defaults;
    // Fail closed instead of dropping exclusions to fit the window pipe.
    final valid =
        list.length <= 128 && list.every((s) => s is String && s.length <= 128);
    return TerminalEchoSettings._(
        valid && (mode == 'on' || mode == 'auto') ? mode as String : 'off',
        ms is int && ms >= -1 ? ms : 30,
        style is String &&
                (const {'bold', 'dim', 'italic', 'underlined', 'inverted'}
                        .contains(style) ||
                    RegExp(r'^#(?:[\da-fA-F]{3,4}|[\da-fA-F]{6}|[\da-fA-F]{8})$')
                        .hasMatch(style))
            ? style
            : 'dim',
        valid
            ? List<String>.unmodifiable(list.where((s) => s != ''))
            : _defaults);
  }

  bool enabled({bool remote = false}) =>
      threshold >= 0 && (mode == 'on' || mode == 'auto' && remote);

  late final _exclude = excluded.isEmpty
      ? null
      : RegExp(r'\b(?:' + excluded.map(RegExp.escape).join('|') + r')\b',
          caseSensitive: false);
  bool excludes(String title) => _exclude?.hasMatch(title) ?? false;

  late final int _flags = switch (style) {
    'bold' => 1,
    'dim' => 2,
    'italic' => 4,
    'underlined' => 8,
    'inverted' => 32,
    _ => 0
  };
  int get _rgb {
    if (!style.startsWith('#')) return -1;
    final hex = style.length <= 5
        ? style.substring(1, 4).split('').map((s) => s + s).join()
        : style.substring(1, 7);
    return 0x1000000 | int.parse(hex, radix: 16);
  }
}

/// Immutable paint data only. A blank suffix erases pending backspaces.
class TerminalPrediction {
  TerminalPrediction(
      this.cursor, this.left, this.cells, TerminalEchoSettings settings)
      : run = [left + cells.length, settings._flags, settings._rgb, -1];
  final TerminalPosition cursor;
  final int left;
  final String cells;
  final List<int> run;
  String? at(int x, int y) =>
      y == cursor.y && x >= left && x - left < cells.length
          ? cells[x - left]
          : null;
}

typedef _Line = ({int base, int y, int cols, int rows, String title});
typedef _Sample = ({bool correct, int ms});
typedef _Edit = ({int code, int time});

/// The renderer learns only from changes to the authoritative grid. It
/// never acknowledges, rewrites or resends PTY data, even on a mismatch.
class TerminalEcho {
  TerminalEcho(this.settings, this._expired, {int Function()? now}) {
    final clock = Stopwatch()..start();
    _now = now ?? () => clock.elapsedMilliseconds;
  }
  final TerminalEchoSettings settings;
  final void Function() _expired;
  late final int Function() _now;
  static const limit = 64;
  final _pending = <_Edit>[];
  final _samples = <_Sample>[];
  Timer? _timer;
  _Line? _line;
  int _floor = 0;
  int _column = 0;
  String _confirmed = '';
  String _candidate = '';
  bool _validated = false;
  bool _slow = false;
  int _timeout = 500;
  TerminalPrediction? prediction;
  int get pendingCount => _pending.length;
  int get sampleCount => _samples.length;
  bool get showing => settings.enabled() && (settings.threshold == 0 || _slow);

  void reset() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    _line = null;
    _candidate = _confirmed = '';
    _validated = false;
    prediction = null;
  }

  void _sample(_Edit edit, bool correct) {
    if (_samples.length == 24) _samples.removeAt(0);
    _samples.add((correct: correct, ms: math.max(0, _now() - edit.time)));
    final latencies = [
      for (final s in _samples)
        if (s.correct) s.ms
    ]..sort();
    _slow = _samples.length > 5 &&
        latencies.length > _samples.length * 0.3 &&
        latencies[latencies.length ~/ 2] >= settings.threshold;
    _timeout =
        latencies.isEmpty ? 500 : (latencies.last * 3 ~/ 2).clamp(500, 5000);
  }

  void _reject() {
    if (_pending.isNotEmpty) _sample(_pending.first, false);
    reset();
  }

  static final _sensitive = RegExp(
      r'(?:password|passphrase|passcode|pin|secret|token|密码|口令|验证码)\s*[:：]\s*$',
      caseSensitive: false);

  // Stay on a single editable tail. The left side may include wide glyphs,
  // so source offsets come from UTF-16 spans, never from a cell index.
  String? _prefix(TerminalScreen s) {
    if (!settings.enabled() ||
        s.alternate ||
        !s.cursorVisible ||
        s.base != s.viewport ||
        settings.excludes(s.title)) {
      return null;
    }
    final cursor = s.cursor;
    final row = s.rows[cursor.y];
    if (row.spans.isEmpty) return null;
    final hit = row.hit(cursor.x);
    // ConPTY may split BS, space, BS into three frames. The cursor
    // moves before the old cell is erased. Neither intermediate frame
    // acknowledges a delete or invalidates the rest of the line.
    if (_pending.isNotEmpty &&
        _pending.first.code == 127 &&
        _line == _identity(s)) {
      final end = _confirmed.length;
      if (cursor.x == _column - 1 &&
          hit[2] == end - 1 &&
          row.text.startsWith(_confirmed) &&
          _confirmed.codeUnitAt(end - 1) != 32 &&
          row.text.substring(end).trim().isEmpty) {
        return _confirmed;
      }
      if (cursor.x == _column &&
          hit[2] == end &&
          row.text.startsWith(_confirmed.substring(0, end - 1)) &&
          row.text.substring(end - 1).trim().isEmpty) {
        return _confirmed;
      }
    }
    if (hit[0] != cursor.x ||
        hit[1] != cursor.x + 1 ||
        row.text.substring(hit[2]).trim().isNotEmpty) {
      return null;
    }
    final prefix = row.text.substring(0, hit[2]);
    if (_sensitive.hasMatch(prefix) ||
        cursor.y == s.height - 1 && prefix == ':') {
      return null;
    }
    return prefix;
  }

  _Line _identity(TerminalScreen s) => (
        base: s.base,
        y: s.cursor.y,
        cols: s.cols,
        rows: s.height,
        title: s.title
      );

  void input(TerminalScreen screen, String text) {
    observe(screen);
    final prefix = _prefix(screen);
    if (prefix == null ||
        text.isEmpty ||
        text.length + _pending.length > limit) {
      reset();
      return;
    }
    if (_line == null) {
      _line = _identity(screen);
      _floor = prefix.length;
      _column = screen.cursor.x;
      _candidate = _confirmed = prefix;
    }
    for (final code in text.codeUnits) {
      if (code == 127 && _candidate.length > _floor) {
        _candidate = _candidate.substring(0, _candidate.length - 1);
      } else if (code >= 32 &&
          code <= 126 &&
          _column + _candidate.length - _confirmed.length + 1 < screen.cols) {
        _candidate += String.fromCharCode(code);
      } else {
        reset();
        return;
      }
      _pending.add((code: code, time: _now()));
    }
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: _timeout), () {
      _reject();
      _expired();
    });
    _display(screen);
  }

  void observe(TerminalScreen screen) {
    if (_line == null) return;
    final prefix = _prefix(screen);
    if (prefix == null || _line != _identity(screen)) {
      reset();
      return;
    }
    if (prefix == _confirmed) return;
    var value = _confirmed;
    for (var i = 0; i < _pending.length; i++) {
      final code = _pending[i].code;
      value = code == 127
          ? value.substring(0, value.length - 1)
          : value + String.fromCharCode(code);
      if (prefix != value) continue;
      for (final step in _pending.take(i + 1)) {
        _sample(step, true);
      }
      _pending.removeRange(0, i + 1);
      _confirmed = prefix;
      _column = screen.cursor.x;
      _validated = prefix.length > _floor;
      if (_pending.isEmpty) {
        _timer?.cancel();
        _timer = null;
      }
      _display(screen);
      return;
    }
    _reject();
  }

  void _display(TerminalScreen screen) {
    prediction = null;
    // The first character on a fresh line must be echoed by the PTY.
    // A no-echo reader therefore never exposes the rest of a typed burst.
    if (!_validated || !showing || _candidate == _confirmed) return;
    var offset = 0;
    while (offset < _candidate.length &&
        offset < _confirmed.length &&
        _candidate.codeUnitAt(offset) == _confirmed.codeUnitAt(offset)) {
      offset++;
    }
    final delta = _candidate.length - _confirmed.length;
    final left = _column - (_confirmed.length - offset);
    final cells =
        _candidate.substring(offset).padRight(_confirmed.length - offset);
    prediction = TerminalPrediction(
        (x: _column + delta, y: screen.cursor.y), left, cells, settings);
  }
}
