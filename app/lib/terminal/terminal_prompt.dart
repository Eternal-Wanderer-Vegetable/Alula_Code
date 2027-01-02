part of 'terminal_suggest.dart';

/// UTF-16 coordinates in the editable prompt, independent of cell widths.
class TerminalPrompt {
  TerminalPrompt._(this.value, this.cursor, this.shell, this.cwd,
      this.cwdTrusted, this.wordStart, this.wordEnd, this.quote, this.command);
  final String value, shell, cwd, quote;
  final int cursor, wordStart, wordEnd;
  final bool cwdTrusted, command;
  String get prefix => value.substring(0, cursor);
  String get suffix => value.substring(cursor);
  String get word => value.substring(wordStart, cursor);

  static TerminalPrompt? parse(
      String value, int cursor, String shell, String cwd,
      {bool cwdTrusted = false}) {
    if (value.length > 4096 ||
        cursor < 0 ||
        cursor > value.length ||
        !_boundary(value, cursor) ||
        _controls.hasMatch(value) ||
        cwd.isEmpty ||
        cwd.length > 4096 ||
        _controls.hasMatch(cwd) ||
        cwd.contains('\n')) {
      return null;
    }
    final escape = shell == 'pwsh' ? '\x60' : r'\';
    var start = 0, quote = '', command = true, escaped = false, inWord = false;
    for (var i = 0; i < cursor; i++) {
      final c = value[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (c == escape && quote != "'") {
        escaped = true;
        inWord = true;
        continue;
      }
      if (quote.isNotEmpty) {
        if (c == quote) {
          if (shell == 'pwsh' &&
              quote == "'" &&
              i + 1 < cursor &&
              value[i + 1] == quote) {
            i++;
          } else {
            quote = '';
          }
        }
        continue;
      }
      if (c == '"' || c == "'") {
        quote = c;
        if (!inWord) start = i + 1;
        inWord = true;
      } else if (c.trim().isEmpty || '|;&'.contains(c)) {
        if ('|;&\n'.contains(c)) {
          command = true;
        } else if (inWord) {
          command = false;
        }
        start = i + 1;
        inWord = false;
      } else {
        inWord = true;
      }
    }
    var end = cursor;
    while (end < value.length) {
      final c = value[end];
      if (escaped) {
        escaped = false;
      } else if (c == escape && quote != "'") {
        escaped = true;
      } else if (quote.isEmpty
          ? c.trim().isEmpty || '|;&'.contains(c)
          : c == quote) {
        break;
      }
      end++;
    }
    return TerminalPrompt._(
        value, cursor, shell, cwd, cwdTrusted, start, end, quote, command);
  }

  /// Only consume a complete visible prompt with a live input anchor.
  /// Output, hidden prompts and partially scrolled rows are never guessed.
  static TerminalPrompt? read(TerminalScreen screen, Map<String, Object?> data,
      String shell, String initialCwd) {
    final active = data['active'];
    if (screen.alternate ||
        screen.viewport != screen.base ||
        !screen.integration.commands ||
        !screen.cursorVisible ||
        data['content'] != screen.content ||
        active is! Map ||
        active['executed'] != null ||
        active['end'] != null ||
        active['command'] != null) {
      return null;
    }
    final anchor = active['input'];
    if (anchor is! List ||
        anchor.length != 2 ||
        anchor[0] is! int ||
        anchor[1] is! int) {
      return null;
    }
    final first = (anchor[1] as int) - screen.viewport;
    final cursor = screen.cursor;
    if (first < 0 || first > cursor.y) return null;
    final right = <int, int>{}, continuation = <int, int>{};
    for (final span in active['spans'] as List? ?? const []) {
      if (span is! Map || span['start'] is! List || span['end'] is! List) {
        return null;
      }
      final a = span['start'] as List, b = span['end'] as List;
      if (a[1] != b[1]) return null;
      final y = (a[1] as int) - screen.viewport;
      if (span['right'] == true) {
        right[y] = a[0] as int;
      } else {
        continuation[y] = b[0] as int;
      }
    }
    final text = StringBuffer();
    int? offset;
    for (var y = first; y < screen.rows.length; y++) {
      final row = screen.rows[y];
      if (y > first && !row.wrapped) {
        if (!continuation.containsKey(y)) break;
        text.write('\n');
      }
      final start = y == first ? anchor[0] as int : continuation[y] ?? 0;
      if (start < 0 || start > screen.cols) return null;
      var end = row.printed ?? screen.cols;
      if (right[y] case final int edge) {
        end = edge;
        if (end < start || end > screen.cols) return null;
        while (end > start &&
            row.text.substring(row.hit(end - 1)[2], row.hit(end - 1)[3]) ==
                ' ') {
          end--;
        }
      }
      if (cursor.y == y && cursor.x > end) end = cursor.x;
      if (end < start) end = start;
      if (end > screen.cols) return null;
      int unit(int x) => x == screen.cols ? row.text.length : row.hit(x)[2];
      final lo = unit(start);
      if (y == cursor.y) {
        if (cursor.x < start || cursor.x >= (right[y] ?? screen.cols)) {
          return null;
        }
        offset = text.length + unit(cursor.x) - lo;
      }
      if (end > start) text.write(row.text.substring(lo, row.hit(end - 1)[3]));
      if (text.length > 4096) return null;
      if (y == screen.rows.length - 1 && screen.continues) return null;
    }
    if (offset == null) return null;
    final cwd = data['cwd'] ?? active['cwd'];
    return parse(
        text.toString(), offset, shell, cwd is String ? cwd : initialCwd,
        cwdTrusted: cwd == null ||
            (data['cwd'] != null ? data : active)['cwdTrusted'] == true);
  }
}

final _controls = RegExp(r'[\x00-\x09\x0b-\x1f\x7f-\x9f]');
bool _boundary(String value, int offset) =>
    offset == 0 ||
    offset == value.length ||
    (value.codeUnitAt(offset) & 0xfc00) != 0xdc00;
