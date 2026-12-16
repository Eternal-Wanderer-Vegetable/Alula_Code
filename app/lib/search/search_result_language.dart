/// Language features for the serialized result text. A partially edited header
/// must not disable links in the body or completions that can repair the header.
const searchResultLimit = 2 * 1024 * 1024;

final _file = RegExp(r'^(\S.*):$');
final _row = RegExp(r'^(\s+)(\d+)(: |  )(.*)$');
final _skip = RegExp(r'⟪ ([0-9]+) characters skipped ⟫');

String? searchResultFile(String line) => _file.firstMatch(line)?[1];

typedef SearchResultSection = ({
  String label,
  int line,
  int start,
  int end,
  List<SearchResultRow> rows,
});

class SearchResultRow {
  SearchResultRow(
      this.line, this.start, this.sourceLine, this.match, this.body);
  final int line, start, sourceLine;
  final bool match;
  final String body;

  // [start, end] maps cursor positions to source UTF-16 columns. Text hidden
  // by a skipped-characters marker has no origin position in the result view.
  Iterable<({int start, int end, int column})> get spans sync* {
    var previous = 0, column = 0;
    for (final gap in _skip.allMatches(body)) {
      yield (start: previous, end: gap.start, column: column);
      final length = int.tryParse(gap[1]!);
      if (length == null || length > searchResultLimit) return;
      column += gap.start - previous + length;
      previous = gap.end;
    }
    if (previous < body.length) {
      yield (start: previous, end: body.length, column: column);
    }
  }

  bool matches(String source) {
    if (!body.contains('⟪')) return body == source;
    var length = 0;
    for (final span in spans) {
      length = span.column + span.end - span.start;
      if (length > source.length ||
          !source.startsWith(
              body.substring(span.start, span.end), span.column)) {
        return false;
      }
    }
    // A trailing marker advances the source length but has no visible span.
    if (body.endsWith('⟫')) {
      final gap = _skip.allMatches(body).lastOrNull;
      if (gap != null && gap.end == body.length) {
        final hidden = int.tryParse(gap[1]!);
        if (hidden == null || hidden > searchResultLimit) return false;
        length += hidden;
      }
    }
    return length == source.length;
  }
}

Iterable<SearchResultSection> searchResultSections(String text) sync* {
  if (text.length > searchResultLimit) return;
  SearchResultSection? file;
  var line = 0, start = 0, count = 0;
  while (start < text.length && count < 16384) {
    final newline = text.indexOf('\n', start);
    final next = newline < 0 ? text.length : newline;
    final end =
        next > start && text.codeUnitAt(next - 1) == 13 ? next - 1 : next;
    final raw = text.substring(start, end);
    final label = searchResultFile(raw);
    if (label != null) {
      if (file != null) yield file;
      file = (
        label: label,
        start: start,
        end: end,
        line: line,
        rows: <SearchResultRow>[]
      );
      count++;
    } else if (file != null) {
      final row = _row.firstMatch(raw);
      final number = row == null ? null : int.tryParse(row[2]!);
      if (number != null && number > 0 && number <= 0x7fffffff) {
        final body = row![4]!;
        file.rows.add(SearchResultRow(
            line, end - body.length, number - 1, row[3] == ': ', body));
        count++;
      }
    }
    line++;
    start = next + 1;
  }
  if (file != null) yield file;
}

Iterable<({String label, String text})> searchHeaderSuggestions(
    List<String> lines, int line, int character) sync* {
  if (line < 0 || line > 3 || line >= lines.length) return;
  final text = lines[line];
  if (character == 0 || character == 1 && text == '#') {
    for (final key in [
      '# Query:',
      '# Flags:',
      '# Including:',
      '# Excluding:',
      '# ContextLines:'
    ]) {
      if (!lines.take(5).any((s) => s.contains(key))) {
        yield (label: key, text: '${key.substring(character)} ');
      }
    }
  } else if (text.contains('# Flags:')) {
    for (final flag in [
      'RegExp',
      'CaseSensitive',
      'IgnoreExcludeSettings',
      'WordMatch'
    ]) {
      if (!text.contains(flag)) yield (label: flag, text: '$flag ');
    }
  }
}
