import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'jsonc.dart';

const _languageSnippets = <String, (String, Set<String>)>{
  'dart': ('Dart', {'.dart'}),
  'javascript': ('JavaScript', {'.js', '.jsx', '.cjs', '.mjs'}),
  'json': ('JSON', {'.json', '.jsonc'}),
  'markdown': ('Markdown', {'.md', '.markdown'}),
  'plaintext': ('Plain Text', {'.txt'}),
  'python': ('Python', {'.py', '.pyw'}),
  'rust': ('Rust', {'.rs'}),
  'shellscript': ('Shell Script', {'.sh', '.bash', '.zsh'}),
  'toml': ('TOML', {'.toml'}),
  'typescript': ('TypeScript', {'.ts', '.tsx', '.cts', '.mts'}),
  'yaml': ('YAML', {'.yaml', '.yml'}),
};

String snippetLanguageId(String? path) {
  final extension = p.extension(path ?? '').toLowerCase();
  for (final entry in _languageSnippets.entries) {
    if (entry.value.$2.contains(extension)) return entry.key;
  }
  return 'plaintext';
}

class UserLanguageSnippet {
  const UserLanguageSnippet({
    required this.name,
    required this.prefix,
    required this.body,
    this.description,
  });

  final String name;
  final String prefix;
  final String body;
  final String? description;

  String get label =>
      prefix.isEmpty || prefix == name ? name : '$prefix ($name)';
}

class UserLanguageSnippets {
  const UserLanguageSnippets(this.directory);

  final String directory;

  static Map<String, String> get languages => {
        for (final entry in _languageSnippets.entries) entry.key: entry.value.$1
      };

  File fileFor(String language) {
    if (!_languageSnippets.containsKey(language)) {
      throw ArgumentError.value(
          language, 'language', 'Unknown snippet language');
    }
    return File(p.join(directory, '$language.json'));
  }

  /// Each picker reads the current file. No catalog or file handle stays live.
  Future<List<UserLanguageSnippet>> read(String language) {
    final file = fileFor(language);
    return Isolate.run(() {
      try {
        return parseUserLanguageSnippets(file.readAsStringSync());
      } on PathNotFoundException {
        return const [];
      }
    });
  }

  Future<String> configure(String language) async {
    final file = fileFor(language);
    try {
      await file.create(recursive: true, exclusive: true);
      await file.writeAsString('{\n}\n', mode: FileMode.append);
    } on PathExistsException {
      if (!await file.exists()) rethrow;
    }
    return file.path;
  }
}

List<UserLanguageSnippet> parseUserLanguageSnippets(String source) {
  if (source.trim().isEmpty) return const [];
  final data = decodeJsonc(source);
  if (data is! Map<String, dynamic>) {
    throw const FormatException('语言片段文件必须包含 JSON 对象。');
  }
  return [
    for (final entry in data.entries)
      if (entry.value case final Map<String, dynamic> definition)
        if (definition.containsKey('body'))
          ..._parseSnippet(entry.key, definition)
        else
          for (final child in definition.entries)
            if (child.value case final Map<String, dynamic> snippet)
              ..._parseSnippet(child.key, snippet),
  ];
}

Iterable<UserLanguageSnippet> _parseSnippet(
  String name,
  Map<String, dynamic> definition,
) sync* {
  if (_snippetText(definition['body']) case final body?) {
    final prefixes = switch (definition['prefix']) {
      final String prefix => [prefix],
      final List entries => entries.whereType<String>().toSet(),
      _ => const [''],
    };
    final description = _snippetText(definition['description']);
    for (final prefix in prefixes) {
      yield UserLanguageSnippet(
        name: name,
        prefix: prefix,
        body: body,
        description: description,
      );
    }
  }
}

String? _snippetText(Object? value) => switch (value) {
      final String text => text,
      final List lines when lines.every((line) => line is String) =>
        lines.join('\n'),
      _ => null,
    };
