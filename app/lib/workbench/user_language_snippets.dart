import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../editor/bundled_language_associations.dart';
import 'jsonc.dart';

const _maxSnippetFileBytes = 4 * 1024 * 1024;
const _maxUsageFileBytes = 1024 * 1024;
const _maxRecentSnippets = 100;
const _maxSnippetIdLength = 1024;

const _languageSnippets = <String, (String, Set<String>)>{
  'bat': ('Batch', {'.bat', '.cmd'}),
  'c': ('C', {'.c', '.i'}),
  'coffeescript': ('CoffeeScript', {'.coffee', '.cson', '.iced'}),
  'cpp': (
    'C++',
    {
      '.cpp',
      '.cppm',
      '.cc',
      '.ccm',
      '.cxx',
      '.cxxm',
      '.c++',
      '.c++m',
      '.hpp',
      '.hh',
      '.hxx',
      '.h++',
      '.h',
      '.ii',
      '.ino',
      '.inl',
      '.ipp',
      '.ixx',
      '.mpp',
      '.mxx',
      '.tpp',
      '.txx',
      '.hpp.in',
      '.h.in',
    }
  ),
  'csharp': ('C#', {'.cs', '.csx', '.cake'}),
  'dart': ('Dart', {'.dart'}),
  'fsharp': ('F#', {'.fs', '.fsi', '.fsx', '.fsscript'}),
  'groovy': ('Groovy', {'.groovy', '.gvy', '.gradle', '.jenkinsfile', '.nf'}),
  'html': (
    'HTML',
    {
      '.html',
      '.htm',
      '.shtml',
      '.xhtml',
      '.xht',
      '.mdoc',
      '.jsp',
      '.asp',
      '.aspx',
      '.jshtm',
      '.volt',
      '.ejs',
      '.rhtml',
    }
  ),
  'java': ('Java', {'.java', '.jav'}),
  'javascript': ('JavaScript', {'.js', '.es6', '.cjs', '.mjs', '.pac'}),
  'javascriptreact': ('JavaScript JSX', {'.jsx'}),
  'json': ('JSON', {'.json', '.jsonc'}),
  'markdown': (
    'Markdown',
    {
      '.md',
      '.mkd',
      '.mkdn',
      '.mdwn',
      '.mdown',
      '.markdown',
      '.markdn',
      '.mdtxt',
      '.mdtext',
      '.litcoffee',
      '.ron',
      '.ronn',
      '.workbook',
    }
  ),
  'php': ('PHP', {'.php', '.php4', '.php5', '.phtml', '.ctp'}),
  'plaintext': ('Plain Text', {'.txt'}),
  'python': ('Python', {'.py', '.pyw'}),
  'rust': ('Rust', {'.rs'}),
  'shellscript': ('Shell Script', {'.sh', '.bash', '.zsh'}),
  'swift': ('Swift', {'.swift'}),
  'toml': ('TOML', {'.toml'}),
  'typescript': ('TypeScript', {'.ts', '.cts', '.mts'}),
  'typescriptreact': ('TypeScript JSX', {'.tsx'}),
  'vb': ('Visual Basic', {'.vb', '.brs', '.vbs', '.bas', '.vba'}),
  'yaml': ('YAML', {'.yaml', '.yml'}),
};

String snippetLanguageId(String? path) {
  final name = p.basename(path ?? '').toLowerCase();
  if (name == 'jenkinsfile') return 'groovy';
  if (name == 'jakefile') return 'javascript';
  for (final entry in _languageSnippets.entries) {
    if (entry.value.$2.any(name.endsWith)) return entry.key;
  }
  return 'plaintext';
}

class UserLanguageSnippet {
  const UserLanguageSnippet({
    required this.name,
    required this.prefix,
    required this.body,
    this.description,
    this.isFileTemplate = false,
    this.scopes = const [],
    this.include,
    this.exclude = const [],
  });

  final String name;
  final String prefix;
  final String body;
  final String? description;
  final bool isFileTemplate;
  final List<String> scopes;
  final List<String>? include;
  final List<String> exclude;

  String get label =>
      prefix.isEmpty || prefix == name ? name : '$prefix ($name)';

  bool appliesTo(String language, String resourcePath,
      {required bool languageFile}) {
    if (!languageFile && scopes.isNotEmpty && !scopes.contains(language)) {
      return false;
    }
    bool matches(String pattern) => _matchesSnippetGlob(pattern, resourcePath);
    if (exclude.any(matches)) return false;
    return include?.any(matches) ?? true;
  }
}

enum UserSnippetSource { userGlobal, userLanguage, workspace }

class UserSnippetCandidate {
  const UserSnippetCandidate(
      this.snippet, this.source, this.path, this.workspaceRoot);

  final UserLanguageSnippet snippet;
  final UserSnippetSource source;
  final String path;
  final String? workspaceRoot;

  // Prefix aliases share the same usage entry, as in Code-OSS.
  String get id => '${p.basename(path)}/${snippet.name}';
}

typedef UserSnippetRead = ({
  List<UserSnippetCandidate> candidates,
  ({String path, String message})? failure,
});

class UserLanguageSnippets {
  const UserLanguageSnippets(this.directory, {this.usageDirectory});

  final String directory;
  final String? usageDirectory;
  static final _pendingUsageWrites = <String, Future<void>>{};

  String get _usagePath =>
      p.join(usageDirectory ?? p.dirname(directory), 'snippet-usage.json');

  static Map<String, String> get languages => {
        for (final entry in _languageSnippets.entries)
          entry.key: entry.value.$1,
        for (final mode in BundledLanguageAssociations.instance.modes)
          mode.id: mode.label,
      };

  File fileFor(String language) {
    if (!_languageSnippets.containsKey(language) &&
        !BundledLanguageAssociations.instance.ids.contains(language)) {
      throw ArgumentError.value(
          language, 'language', 'Unknown snippet language');
    }
    return File(p.join(directory, '$language.json'));
  }

  /// Rebuilds candidates from current files and workspace roots. The worker
  /// closes its file handles before returning and retains no watchers.
  Future<UserSnippetRead> read({
    required String language,
    required String resourcePath,
    required List<String> workspaceRoots,
  }) async {
    final languageFile = fileFor(language);
    // Older workbench versions stored JSON with Comments in the JSON file.
    final jsonFallback = language == 'jsonc' ? fileFor('json') : null;
    final usagePath = _usagePath;
    await _pendingUsageWrites[usagePath];
    return Isolate.run(() {
      final candidates = <UserSnippetCandidate>[];
      ({String path, String message})? failure;

      void readFile(File file, UserSnippetSource source, String? root) {
        try {
          final text = _readBoundedFile(file, _maxSnippetFileBytes);
          for (final snippet in parseUserLanguageSnippets(text)) {
            if (snippet.appliesTo(language, resourcePath,
                languageFile: source == UserSnippetSource.userLanguage)) {
              candidates
                  .add(UserSnippetCandidate(snippet, source, file.path, root));
            }
          }
        } on PathNotFoundException {
          // A file can disappear between discovery and reading.
        } on FormatException catch (error) {
          failure ??= (path: file.path, message: error.message);
        } on FileSystemException catch (error) {
          failure ??= (path: file.path, message: error.message);
        }
      }

      void readFolder(String path, UserSnippetSource source, String? root) {
        try {
          for (final file in Directory(path).listSync().whereType<File>()) {
            if (p.extension(file.path) == '.code-snippets') {
              readFile(file, source, root);
            }
          }
        } on PathNotFoundException {
          // The profile or workspace need not have a snippet directory.
        } on FileSystemException catch (error) {
          failure ??= (path: path, message: error.message);
        }
      }

      readFile(
        jsonFallback != null && !languageFile.existsSync()
            ? jsonFallback
            : languageFile,
        UserSnippetSource.userLanguage,
        null,
      );
      readFolder(directory, UserSnippetSource.userGlobal, null);
      for (final root in workspaceRoots) {
        readFolder(p.join(root, '.vscode'), UserSnippetSource.workspace, root);
      }

      final recent = _readSnippetUsage(usagePath);
      final ranks = <String, int>{
        for (final (rank, id) in recent.indexed) id: rank,
      };
      final ordered = candidates.indexed.toList();
      ordered.sort((left, right) {
        final (leftIndex, a) = left;
        final (rightIndex, b) = right;
        final byGroup = (a.workspaceRoot == null ? 0 : 1)
            .compareTo(b.workspaceRoot == null ? 0 : 1);
        if (byGroup != 0) return byGroup;
        final byUsage = (ranks[a.id] ?? recent.length)
            .compareTo(ranks[b.id] ?? recent.length);
        if (byUsage != 0) return byUsage;
        final bySource = a.source.index.compareTo(b.source.index);
        if (bySource != 0) return bySource;
        final byName = a.snippet.name.compareTo(b.snippet.name);
        if (byName != 0) return byName;
        final byPath = a.path.compareTo(b.path);
        return byPath != 0 ? byPath : leftIndex.compareTo(rightIndex);
      });

      return (
        candidates: [for (final (_, row) in ordered) row],
        failure: failure
      );
    });
  }

  Future<void> recordUse(UserSnippetCandidate candidate) async {
    final id = candidate.id;
    if (id.length > _maxSnippetIdLength) return;
    final path = _usagePath;
    final previous = _pendingUsageWrites[path] ?? Future<void>.value();
    final next =
        previous.then((_) => Isolate.run(() => _writeSnippetUsage(path, id)));
    _pendingUsageWrites[path] = next;
    try {
      await next;
    } finally {
      if (identical(_pendingUsageWrites[path], next)) {
        _pendingUsageWrites.remove(path);
      }
    }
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
    final scopes = switch (definition['scope']) {
      final String scope => scope
          .split(',')
          .map((language) => language.trim())
          .where((language) => language.isNotEmpty)
          .toList(growable: false),
      _ => const <String>[],
    };
    final include = _snippetPatterns(definition['include']);
    final exclude = _snippetPatterns(definition['exclude']) ?? const <String>[];
    for (final prefix in prefixes) {
      yield UserLanguageSnippet(
        name: name,
        prefix: prefix,
        body: body,
        description: description,
        isFileTemplate: definition['isFileTemplate'] == true,
        scopes: scopes,
        include: include,
        exclude: exclude,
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

List<String>? _snippetPatterns(Object? value) => switch (value) {
      final String pattern when pattern.isNotEmpty => [pattern],
      final List patterns =>
        patterns.whereType<String>().toList(growable: false),
      _ => null,
    };

bool _matchesSnippetGlob(String pattern, String resourcePath) {
  final trimmed = pattern.trim();
  if (trimmed.isEmpty) return false;
  final target = pattern.contains('/')
      ? resourcePath.replaceAll('\\', '/')
      : p.basename(resourcePath);

  // Glob normally resolves paths against a working directory. An encoded
  // URL path preserves both the full input path and its leading separators.
  const anchor = 'https://snippet.invalid/';
  final normalized = trimmed
      .replaceAllMapped(RegExp(r'\[\[\]|\[\]\]'),
          (match) => match[0] == '[[]' ? r'\[' : r'\]')
      .replaceFirst(RegExp(r'(?:/\*\*)+$'), '{,/**}');
  try {
    return Glob('$anchor$normalized', context: p.url, caseSensitive: false)
        .matches('$anchor${Uri.encodeComponent(target)}');
  } on FormatException {
    return false;
  }
}

String _readBoundedFile(File file, int limit) {
  final input = file.openSync();
  try {
    final length = input.lengthSync();
    if (length > limit) {
      throw const FormatException('文件超过大小限制');
    }
    return utf8.decode(input.readSync(length));
  } finally {
    input.closeSync();
  }
}

List<String> _readSnippetUsage(String path) {
  try {
    final values = jsonDecode(_readBoundedFile(File(path), _maxUsageFileBytes));
    if (values is List) {
      return values
          .whereType<String>()
          .where((id) => id.isNotEmpty && id.length <= _maxSnippetIdLength)
          .toSet()
          .take(_maxRecentSnippets)
          .toList();
    }
  } on FileSystemException {
    // An unreadable history leaves the base ordering usable.
  } on FormatException {
    // A damaged history is replaced after the next successful insertion.
  }
  return [];
}

void _writeSnippetUsage(String path, String id) {
  final lockFile = File('$path.lock');
  try {
    // The picker can finish as a temporary profile is retired. Opening the
    // lock must not recreate a removed profile directory.
    final lock = lockFile.openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.blockingExclusive);
      final recent = _readSnippetUsage(path)
        ..remove(id)
        ..insert(0, id);
      File('$path.tmp')
        ..writeAsStringSync(
            jsonEncode(recent.take(_maxRecentSnippets).toList()),
            flush: true)
        ..renameSync(path);
    } finally {
      lock.closeSync();
    }
  } on FileSystemException {
    // Usage ordering is optional when the profile cannot be written.
  }
}
