import 'terminal_view_controller.dart';

/// Resolved by the workbench, shared with the detached renderer.
class TerminalPointerSettings {
  const TerminalPointerSettings(
      {this.altClick = true,
      this.altLink = false,
      this.forceOption = false,
      this.tabFocus = false,
      this.sensitivity = 1,
      this.fast = 5});
  final bool altLink, altClick, forceOption, tabFocus;
  final double sensitivity, fast;

  List<Object> get wire =>
      [altClick, forceOption, tabFocus, sensitivity, fast, altLink];
  factory TerminalPointerSettings.decode(List row) => TerminalPointerSettings(
      altLink: row.length > 5 && row[5] == true,
      altClick: row[0] as bool,
      forceOption: row[1] as bool,
      tabFocus: row[2] as bool,
      sensitivity: (row[3] as num).toDouble(),
      fast: (row[4] as num).toDouble());
}

enum TerminalMouseAction { press, release, move, wheelUp, wheelDown }

/// Input coordinates are zero-based. SGR 1016 uses logical pixels, while
/// VT200 and SGR 1006 use one-based cells, including wide-cell continuations.
String? terminalMouseReport(TerminalScreen screen, TerminalMouseAction action,
    {required TerminalPosition cell,
    required TerminalPosition pixel,
    int button = 3,
    bool control = false,
    bool shift = false,
    bool alt = false}) {
  final protocol = screen.modes['mouse'];
  final encoding = screen.modes['encoding'];
  final moving = action == TerminalMouseAction.move;
  final up = action == TerminalMouseAction.release;
  final wheel = action == TerminalMouseAction.wheelDown ||
      action == TerminalMouseAction.wheelUp;
  if (cell.x < 0 ||
      cell.x >= screen.cols ||
      cell.y < 0 ||
      cell.y >= screen.height ||
      pixel.x < 0 ||
      pixel.y < 0 ||
      button < 0 ||
      button > 3 ||
      !wheel && !moving && button == 3) {
    return null;
  }
  switch (protocol) {
    case 'x10':
      if (action != TerminalMouseAction.press) return null;
    case 'vt200':
      if (moving) return null;
    case 'drag':
      if (moving && button == 3) return null;
    case 'any':
      break;
    default:
      return null;
  }
  final sgr = encoding == 'sgr' || encoding == 'pixels';
  final modifiers = protocol == 'x10'
      ? 0
      : (shift ? 4 : 0) | (alt ? 8 : 0) | (control ? 16 : 0);
  final base = wheel
      ? (action == TerminalMouseAction.wheelDown ? 65 : 64)
      : moving
          ? 32 + button
          : up && !sgr
              ? 3
              : button;
  final code = base | modifiers;
  final x = encoding == 'pixels' ? pixel.x : cell.x + 1;
  final y = encoding == 'pixels' ? pixel.y : cell.y + 1;
  if (sgr) return '\x1b[<$code;$x;$y${up ? 'm' : 'M'}';
  if (x > 223 || y > 223) return null;
  return '\x1b[M${String.fromCharCodes([code + 32, x + 32, y + 32])}';
}

/// Normal scrollback treats the prompt as a single strip of columns. On
/// the alternate page rows are navigated vertically, skipping wrapped rows.
String terminalMoveTo(TerminalScreen screen, TerminalPosition target) {
  final start = screen.cursor;
  final cols = screen.cols;
  if (screen.base != screen.viewport ||
      start.y < 0 ||
      start.y >= screen.height ||
      target.x < 0 ||
      target.x >= cols ||
      target.y < 0 ||
      target.y >= screen.height) {
    return '';
  }
  final prefix = screen.modes['cursor'] == true ? '\x1bO' : '\x1b[';
  String arrows(int distance, String negative, String positive) =>
      (prefix + (distance < 0 ? negative : positive)) * distance.abs();
  final delta = (target.y - start.y) * cols + target.x - start.x;
  if (!screen.alternate) return arrows(delta, 'D', 'C');

  int lineStart(int row) {
    while (row > 0 && screen.rows[row].wrapped) {
      row--;
    }
    return row;
  }

  // A wide cell spans two columns but contributes its text only once.
  int units(int from, int to) {
    var count = 0;
    for (var y = from ~/ cols; y <= to ~/ cols; y++) {
      for (final span in screen.rows[y].spans) {
        final index = y * cols + span[0];
        if (index >= from && index < to) count += span[3] - span[2];
      }
    }
    return count;
  }

  String horizontal(int from, int to) =>
      arrows(from < to ? units(from, to) : -units(to, from), 'D', 'C');
  final first = lineStart(start.y), last = lineStart(target.y);
  final origin = start.y * cols + start.x, end = target.y * cols + target.x;
  if (first == last) return horizontal(origin, end);
  var rows = 0;
  for (var y = first; y != last; y += (last - first).sign) {
    if (!screen.rows[y].wrapped) rows += (last - first).sign;
  }
  return horizontal(origin, first * cols + start.x) +
      arrows(rows, 'A', 'B') +
      horizontal(last * cols + start.x, end);
}
