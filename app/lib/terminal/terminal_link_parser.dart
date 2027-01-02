part of 'terminal_links.dart';

class _Candidate {
  _Candidate(this.start, this.text, this.kind, this.target,
      {this.line, this.column});
  final int start;
  int get end => start + text.length;
  final String text, target;
  final TerminalLinkKind kind;
  final int? line, column;
}

class _LogicalLine {
  _LogicalLine(this.text, this.parts);
  final String text;
  final List<({int y, int offset, int end, TerminalRow row})> parts;
  List<TerminalLinkSpan> spans(int start, int end) {
    final result = <TerminalLinkSpan>[];
    for (final part in parts) {
      if (part.offset >= end || part.end <= start || part.end == part.offset) {
        continue;
      }
      final a = (start - part.offset).clamp(0, part.end - part.offset);
      final b = (end - part.offset).clamp(0, part.end - part.offset);
      final left = part.row.spans.firstWhere((s) => s[3] > a);
      final right = part.row.spans.lastWhere((s) => s[2] < b);
      result.add((
        row: part.y,
        left: left[0],
        right: right[1],
        start: left[2],
        end: right[3]
      ));
    }
    return List.unmodifiable(result);
  }
}

Iterable<_LogicalLine> _logicalLines(
    TerminalScreen screen, TerminalPosition? cell) sync* {
  final rows = screen.rows;
  for (var y = 0; y < rows.length;) {
    final first = y++;
    while (y < rows.length && rows[y].wrapped) {
      y++;
    }
    if (rows[first].wrapped ||
        y == rows.length && screen.continues ||
        cell != null && (cell.y < first || cell.y >= y)) {
      continue;
    }
    final text = StringBuffer();
    final parts = <({int y, int offset, int end, TerminalRow row})>[];
    for (var i = first; i < y; i++) {
      final row = rows[i];
      final n = row.printed;
      final end = n == null
          ? row.text.trimRight().length
          : n == 0
              ? 0
              : row.hit(n - 1)[3];
      if (text.length + end > 4096) {
        parts.clear();
        break;
      }
      final offset = text.length;
      text.write(row.text.substring(0, end));
      parts.add((y: i, offset: offset, end: text.length, row: row));
    }
    if (parts.isNotEmpty && text.isNotEmpty) {
      yield _LogicalLine(text.toString(), parts);
    }
  }
}

Iterable<TerminalLink> _explicit(
    TerminalScreen screen, bool Function() valid) sync* {
  final data = screen.links;
  if (data == null) return;
  final targets = data['targets'] as Map;
  final spans = <TerminalLinkSpan>[];
  final label = StringBuffer();
  int? previous;
  TerminalLink make() => TerminalLink._(
      TerminalLinkKind.explicit,
      label.toString(),
      targets['$previous'] as String,
      List.unmodifiable(spans),
      valid);
  for (final raw in data['runs'] as List) {
    final [int y, int x, int end, int id] = raw as List;
    final row = screen.rows[y];
    if (spans.isNotEmpty &&
        (id != previous || !row.wrapped || y != spans.last.row + 1 || x != 0)) {
      yield make();
      label.clear();
      spans.clear();
    }
    previous = id;
    final a = row.hit(x)[2], b = row.hit(end - 1)[3];
    spans.add((row: y, left: x, right: end, start: a, end: b));
    label.write(row.text.substring(a, b));
  }
  if (spans.isNotEmpty) yield make();
}

final _web = RegExp(
    r'''(?:https?://|file://|(?:localhost|127(?:\.\d{1,3}){3}|0\.0\.0\.0|\[::1\]):\d{1,5})[^\s<>"'，。；！？、【】（）]*''',
    caseSensitive: false);
final _suffix = RegExp(
    r'''(?:[:#](?:L)?(\d{1,9})(?:[:,](?:C)?(\d{1,9}))?|[([](\d{1,9})(?:,\s*(\d{1,9}))?[)\]]|(?:, | on )line (\d{1,9})(?:, column (\d{1,9}))?)$''',
    caseSensitive: false);
final _file = RegExp(
    r'''(?:"[^"\r\n]+"|'[^'\r\n]+'|[^\s<>"'|，。；！？、【】（）]+)(?:(?:, | on )line \d+(?:, column \d+)?|[:#]L?\d+(?:[:,]C?\d+)?|[([]\d+(?:,\s*\d+)?[)\]]|, +\d+\))?''');
final _driveWithSpaces = RegExp(
    r'''(?<!\S)(?:[A-Za-z]:[\\/]|/|\.\.?[\\/])[^<>"'|: ]* [^<>"'|:]*?(?::\d+(?::\d+)?|\(\d+(?:, *\d+)?\))(?=$|[:\s])''');
final _bad = RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]');
final _trailing = RegExp(r'''[.,;:!?]+$''');

String _trim(String text) {
  var s = text.replaceFirst(_trailing, '');
  for (final pair in ['()', '[]', '{}']) {
    var extra = pair[1].allMatches(s).length - pair[0].allMatches(s).length;
    while (extra-- > 0 && s.endsWith(pair[1])) {
      s = s.substring(0, s.length - 1);
    }
  }
  return s;
}

_Candidate? _path(int start, String text) {
  var path = text;
  final m = _suffix.firstMatch(text);
  int? line, col;
  if (m != null) {
    line = int.parse((m[1] ?? m[3] ?? m[5])!);
    col = int.tryParse(m[2] ?? m[4] ?? m[6] ?? '');
    path = text.substring(0, m.start);
  }
  if (path.length >= 2 &&
      (path[0] == '"' || path[0] == "'") &&
      path[0] == path[path.length - 1]) {
    path = path.substring(1, path.length - 1);
  }
  if (path.isEmpty ||
      path.length > 1024 ||
      _bad.hasMatch(path) ||
      path == '.' ||
      path == '..' ||
      path == '/' ||
      !path.contains(RegExp(r'[\\/]')) &&
          line == null &&
          !path.contains(RegExp(r'\.\w+$'))) {
    return null;
  }
  return _Candidate(start, text, TerminalLinkKind.file, path,
      line: line, column: col);
}

Iterable<_Candidate> _parse(String text) sync* {
  final occupied = List<bool>.filled(text.length, false);
  bool taken(int a, int b) {
    for (var i = a; i < b; i++) {
      if (occupied[i]) return true;
    }
    return false;
  }

  for (final m in _web.allMatches(text)) {
    if (m.start != 0 && RegExp(r'[\w.-]').hasMatch(text[m.start - 1])) continue;
    occupied.fillRange(m.start, m.end, true);
    final label = _trim(m[0]!);
    if (label.length > 2048 || _bad.hasMatch(label)) continue;
    if (label.toLowerCase().startsWith('file://')) {
      final file = _path(m.start, label);
      if (file != null) yield file;
      continue;
    }
    final dest = label.contains('://') ? label : 'http://$label';
    final uri = Uri.tryParse(dest);
    if (uri == null || uri.host.isEmpty || uri.port <= 0 || uri.port > 65535) {
      continue;
    }
    // Uri normalizes explicit :80 and :443 to their scheme defaults.
    final local = (uri.hasPort ||
            RegExp(r'^https?://[^/?#]+:\d+(?:[/?#]|$)', caseSensitive: false)
                .hasMatch(dest)) &&
        (const {'localhost', '0.0.0.0', '::1'}.contains(uri.host) ||
            uri.host.startsWith('127.') &&
                InternetAddress.tryParse(uri.host) != null);
    yield _Candidate(m.start, label,
        local ? TerminalLinkKind.localPort : TerminalLinkKind.web, dest);
  }
  if (text.length > 2000) return;
  for (final pattern in [_driveWithSpaces, _file]) {
    for (final m in pattern.allMatches(text)) {
      if (taken(m.start, m.end)) continue;
      var start = m.start;
      var label = m[0]!;
      while (label.isNotEmpty && '([{'.contains(label[0])) {
        label = label.substring(1);
        start++;
      }
      label = _trim(label);
      final candidate = _path(start, label);
      if (candidate == null) continue;
      occupied.fillRange(m.start, m.end, true);
      yield candidate;
    }
  }
}
