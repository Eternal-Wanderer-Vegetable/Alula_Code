import 'search_service.dart';

class SearchEditorSettings {
  const SearchEditorSettings({
    this.query = '',
    this.include = '',
    this.exclude = '',
    this.contextLines = 0,
    this.caseSensitive = false,
    this.wholeWord = false,
    this.isRegExp = false,
    this.useExcludes = true,
    this.onlyOpenEditors = false,
  });

  final String query;
  final String include;
  final String exclude;
  final int contextLines;
  final bool caseSensitive;
  final bool wholeWord;
  final bool isRegExp;
  final bool useExcludes;
  final bool onlyOpenEditors;

  SearchEditorSettings copyWith({
    String? query,
    String? include,
    String? exclude,
    int? contextLines,
    bool? caseSensitive,
    bool? wholeWord,
    bool? isRegExp,
    bool? useExcludes,
    bool? onlyOpenEditors,
  }) =>
      SearchEditorSettings(
        query: query ?? this.query,
        include: include ?? this.include,
        exclude: exclude ?? this.exclude,
        contextLines: contextLines ?? this.contextLines,
        caseSensitive: caseSensitive ?? this.caseSensitive,
        wholeWord: wholeWord ?? this.wholeWord,
        isRegExp: isRegExp ?? this.isRegExp,
        useExcludes: useExcludes ?? this.useExcludes,
        onlyOpenEditors: onlyOpenEditors ?? this.onlyOpenEditors,
      );

  String serialize(String body) {
    final escaped = query.replaceAll(r'\', r'\\').replaceAll('\n', r'\n');
    final flags = [
      if (caseSensitive) 'CaseSensitive',
      if (wholeWord) 'WordMatch',
      if (isRegExp) 'RegExp',
      if (onlyOpenEditors) 'OpenEditors',
      if (!useExcludes) 'IgnoreExcludeSettings',
    ];
    return [
      '# Query: $escaped',
      if (flags.isNotEmpty) '# Flags: ${flags.join(' ')}',
      if (include.isNotEmpty) '# Including: $include',
      if (exclude.isNotEmpty) '# Excluding: $exclude',
      if (contextLines > 0) '# ContextLines: $contextLines',
      '',
      body,
    ].join('\n');
  }
}

typedef SearchEditorResultLine = ({
  String path,
  int line,
  bool isMatch,
  String text
});

class SearchEditorDocument {
  SearchEditorDocument._(this.settings, this.body, this.bodyStartLine);

  final SearchEditorSettings settings;
  final String body;
  final int bodyStartLine;

  static SearchEditorDocument parse(String text) {
    final normalized = text.replaceAll('\r\n', '\n');
    final separator = normalized.indexOf('\n\n');
    if (separator < 0) throw const FormatException('缺少搜索文档的配置分隔行。');
    final header = normalized.substring(0, separator).split('\n');
    final values = <String, String>{};
    for (final line in header) {
      final property = RegExp(r'^# ([^:]+): (.*)$').firstMatch(line);
      if (property != null) values[property[1]!] = property[2]!;
    }
    if (!values.containsKey('Query')) {
      throw const FormatException('缺少搜索文档的 Query 字段。');
    }
    final escaped = values['Query']!;
    final query = StringBuffer();
    for (var i = 0; i < escaped.length; i++) {
      final unit = escaped.codeUnitAt(i);
      if (unit != 92) {
        query.writeCharCode(unit);
        continue;
      }
      if (++i >= escaped.length) {
        throw const FormatException('搜索文档的查询包含无效反斜杠。');
      }
      switch (escaped.codeUnitAt(i)) {
        case 110:
          query.write('\n');
        case 92:
          query.writeCharCode(92);
        default:
          throw const FormatException('搜索文档的查询包含无效反斜杠。');
      }
    }
    final flags = (values['Flags'] ?? '').split(' ').toSet();
    final context = int.tryParse(values['ContextLines'] ?? '0');
    if (context == null || context < 0) {
      throw const FormatException('搜索文档的上下文行数无效。');
    }
    return SearchEditorDocument._(
      SearchEditorSettings(
        query: query.toString(),
        include: values['Including'] ?? '',
        exclude: values['Excluding'] ?? '',
        contextLines: context,
        caseSensitive: flags.contains('CaseSensitive'),
        wholeWord: flags.contains('WordMatch'),
        isRegExp: flags.contains('RegExp'),
        useExcludes: !flags.contains('IgnoreExcludeSettings'),
        onlyOpenEditors: flags.contains('OpenEditors'),
      ),
      normalized.substring(separator + 2),
      header.length + 1,
    );
  }

  Map<int, SearchEditorResultLine> get resultLines {
    final entries = <int, SearchEditorResultLine>{};
    String? path;
    for (final (index, line) in body.split('\n').indexed) {
      if (line.isNotEmpty && !line.startsWith(' ') && line.endsWith(':')) {
        path = line.substring(0, line.length - 1);
        continue;
      }
      final row = RegExp(r'^ {2,}(\d+)(: |  )(.*)$').firstMatch(line);
      final number = row == null ? null : int.tryParse(row[1]!);
      if (path != null && number != null && number > 0) {
        entries[bodyStartLine + index] = (
          path: path,
          line: number,
          isMatch: row![2] == ': ',
          text: row[3]!,
        );
      }
    }
    return entries;
  }
}

String serializeSearchEditorBody({
  required Iterable<SearchResultLine> results,
  required String Function(String root, String path) label,
  bool truncated = false,
}) {
  final files = <String, Map<int, ({bool match, String text})>>{};
  var count = 0;
  for (final result in results) {
    final root = result.root;
    if (root == null) continue;
    final path = label(root, result.path);
    final rows = files.putIfAbsent(path, () => {});
    final isMatch = result is SearchHit;
    if (isMatch) count += result.matchCount;
    final source = result.lineText
        .replaceAll('\r\n', '\n')
        .replaceFirst(RegExp(r'\n$'), '');
    for (final (offset, text) in source.split('\n').indexed) {
      final number = result.line + offset;
      if (isMatch || !rows.containsKey(number)) {
        rows[number] = (match: isMatch, text: text);
      }
    }
  }
  files.removeWhere((_, rows) => rows.values.every((row) => !row.match));
  final lines = <String>[
    if (count == 0)
      'No Results'
    else
      '$count ${count == 1 ? 'result' : 'results'} - '
          '${files.length} ${files.length == 1 ? 'file' : 'files'}',
    if (truncated)
      'The result set only contains a subset of all matches. Be more specific in your search to narrow down the results.',
    '',
  ];
  final paths = files.keys.toList()..sort();
  for (final path in paths) {
    final rows = files[path]!;
    final numbers = rows.keys.toList()..sort();
    final lastMatch = numbers.lastWhere((number) => rows[number]!.match);
    final width = lastMatch.toString().length;
    lines.add('$path:');
    int? previous;
    for (final number in numbers) {
      final row = rows[number]!;
      if (!row.match &&
          number < lastMatch &&
          previous != null &&
          number != previous + 1) {
        lines.add('');
      }
      final digits = number.toString();
      final prefix = number <= lastMatch ? digits.padLeft(width) : digits;
      final marker = row.match ? ': ' : '  ';
      lines.add('  $prefix$marker${row.text}');
      previous = number;
    }
    lines.add('');
  }
  return lines.join('\n');
}
