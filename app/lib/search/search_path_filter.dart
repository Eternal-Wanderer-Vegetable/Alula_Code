import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';

/// Projects Explorer directories into the editable search include field.
String? searchIncludeForFolders({
  required Map<String, String> roots,
  required Iterable<String> directories,
  required bool multiRoot,
}) {
  final includes = <String>{};
  for (final directory in directories) {
    String? owner;
    for (final root in roots.keys) {
      if ((p.equals(root, directory) || p.isWithin(root, directory)) &&
          (owner == null || root.length > owner.length)) {
        owner = root;
      }
    }
    if (owner == null) continue;
    final relative = p.relative(directory, from: owner);
    if (!multiRoot) {
      if (relative == '.') return '';
      includes.add('./${_escapeSearchFolderPath(relative)}');
      continue;
    }
    final name = roots[owner]!;
    final sameName = roots.values.where((value) => value == name);
    if (sameName.length > 1 || RegExp(r'[/\\,{}*?\[\]]').hasMatch(name)) {
      includes.add(_escapeSearchFolderPath(directory));
    } else {
      final subpath =
          relative == '.' ? '' : '/${_escapeSearchFolderPath(relative)}';
      includes.add('./$name$subpath');
    }
  }
  return includes.isEmpty ? null : includes.join(', ');
}

String _escapeSearchFolderPath(String path) =>
    path.replaceAll('\\', '/').replaceAllMapped(
          RegExp(r'[?*\[\],{}]'),
          (match) => '[${match[0]}]',
        );

/// Include and exclude patterns compiled for a single workspace root.
class SearchPathFilter {
  const SearchPathFilter.all()
      : _includes = const [],
        _excludes = const [],
        _ripgrepIncludes = const [],
        _changedFiles = null,
        _settings = null,
        _root = '';

  SearchPathFilter._({
    required String root,
    required List<String> globalIncludes,
    required List<String> scopedIncludes,
    required Iterable<String> excludes,
    required SearchFolderSettings? settings,
    required Set<String>? changedFiles,
  })  : _root = root,
        _settings = settings,
        _changedFiles = changedFiles?.map(_searchFileKey).toSet(),
        _includes = _compile([...globalIncludes, ...scopedIncludes]),
        _ripgrepIncludes = _ripgrepScope(
          changedFiles,
          globalIncludes,
          scopedIncludes,
        ),
        _excludes = _compile(excludes);

  final String _root;
  final List<Glob> _includes;
  final List<Glob> _excludes;
  final Iterable<String> _ripgrepIncludes;
  final Set<String>? _changedFiles;
  final SearchFolderSettings? _settings;

  bool? get useIgnoreFiles => _settings?._useIgnoreFiles;
  bool? get useGlobalIgnoreFiles => _settings?._useGlobalIgnoreFiles;
  bool get followSymlinks => _settings?._followSymlinks ?? false;
  TextEncoding? get encoding => _settings?._encoding;

  bool allows(String path, {bool ripgrep = false}) =>
      (_changedFiles?.contains(_searchFileKey(path)) ?? true) &&
      (_includes.isEmpty || _includes.any((glob) => glob.matches(path))) &&
      !_excludes.any((glob) => glob.matches(path)) &&
      !(_settings?._excludesPath(_root, path, ripgrep: ripgrep) ?? false);

  Iterable<String> get ripgrepArguments sync* {
    final settings = _settings;
    if (settings != null) {
      yield '--hidden';
      yield '--no-require-git';
      if (encoding case final value? when value != TextEncoding.utf8) {
        yield '--encoding';
        yield value.id;
      }
      if (!settings._useIgnoreFiles) {
        yield '--no-ignore';
      } else {
        if (!settings._useParentIgnoreFiles) yield '--no-ignore-parent';
        if (!settings._useGlobalIgnoreFiles) yield '--no-ignore-global';
      }
      if (!Platform.isLinux) yield '--ignore-file-case-insensitive';
    }
    for (final pattern in _ripgrepIncludes) {
      yield Platform.isLinux ? '--glob' : '--iglob';
      yield pattern;
    }
    if (settings != null) {
      for (final pattern in settings._plainExcludes) {
        yield Platform.isLinux ? '--glob' : '--iglob';
        yield '!${_anchorGlob(pattern)}';
      }
    }
  }

  /// [roots] maps filesystem paths to the labels displayed in the workbench.
  /// A qualified include restricts the roots first. Within a selected root,
  /// global and local include patterns form a union, and excludes take priority.
  static Map<String, SearchPathFilter> forWorkspace({
    required Map<String, String> roots,
    required bool multiRoot,
    required String include,
    required String exclude,
    Map<String, SearchFolderSettings> settings = const {},
    Map<String, Set<String>>? changedFiles,
  }) {
    final includes = _parse(include, roots, multiRoot, owningRootOnly: true);
    final excludes = _parse(exclude, roots, multiRoot);
    final wholeRoots = {
      for (final entry in includes.scoped.entries)
        if (entry.value.contains('')) entry.key,
    };
    return {
      for (final root in roots.keys)
        if ((includes.scoped.isEmpty || includes.scoped.containsKey(root)) &&
            !(excludes.scoped[root]?.contains('') ?? false) &&
            (changedFiles == null || (changedFiles[root]?.isNotEmpty ?? false)))
          root: SearchPathFilter._(
            root: root,
            globalIncludes:
                wholeRoots.contains(root) ? const [] : includes.global,
            scopedIncludes: wholeRoots.contains(root)
                ? const []
                : includes.scoped[root] ?? const [],
            excludes: [...excludes.global, ...?excludes.scoped[root]],
            settings: settings[root],
            changedFiles: changedFiles?[root],
          ),
    };
  }

  static List<Glob> _compile(Iterable<String> patterns) => [
        for (final pattern in patterns.toSet())
          if (pattern.isNotEmpty)
            Glob(
              // Code-OSS and ripgrep allow bracket literals as character classes.
              pattern.replaceAllMapped(RegExp(r'\[\[\]|\[\]\]'),
                  (match) => match[0] == '[[]' ? r'\[' : r'\]'),
              context: p.posix,
              caseSensitive: Platform.isLinux,
            ),
      ];
}

/// A snapshot of the search settings that apply to one workspace folder.
class SearchFolderSettings {
  SearchFolderSettings(
    Iterable<Map<String, Object?>> configurations, {
    bool useExcludesAndIgnoreFiles = true,
  }) {
    String? encodingId;
    for (final configuration in configurations) {
      if (configuration['search.followSymlinks'] case final bool follow) {
        _followSymlinks = follow;
      }
      if (configuration['files.encoding'] case final String value) {
        encodingId = value.toLowerCase();
      }
    }
    _encoding = encodingId == 'utf8bom'
        ? TextEncoding.utf8
        : TextEncodingInfo.fromId(encodingId);
    if (_encoding == null && encodingId != null) {
      throw UnsupportedError('搜索不支持编码 $encodingId。');
    }
    if (!useExcludesAndIgnoreFiles) {
      _useIgnoreFiles = false;
      return;
    }
    final fileExcludes = <String, Object?>{
      '**/.git': true,
      '**/.svn': true,
      '**/.hg': true,
      '**/.jj': true,
      '**/.DS_Store': true,
      '**/Thumbs.db': true,
    };
    final searchExcludes = <String, Object?>{
      '**/node_modules': true,
      '**/bower_components': true,
      '**/*.code-search': true,
    };
    for (final configuration in configurations) {
      if (configuration['search.useIgnoreFiles'] case final bool enabled) {
        _useIgnoreFiles = enabled;
      }
      if (configuration['search.useParentIgnoreFiles']
          case final bool enabled) {
        _useParentIgnoreFiles = enabled;
      }
      if (configuration['search.useGlobalIgnoreFiles']
          case final bool enabled) {
        _useGlobalIgnoreFiles = enabled;
      }
      _mergeExcludes(fileExcludes, configuration['files.exclude']);
      _mergeExcludes(searchExcludes, configuration['search.exclude']);
    }
    for (final MapEntry(key: pattern, :value) in {
      ...fileExcludes,
      ...searchExcludes,
    }.entries) {
      if (pattern.isEmpty) continue;
      final when = value is Map ? value['when'] : null;
      if (value != true &&
          (when is! String || !when.contains(r'$(basename)'))) {
        continue;
      }
      try {
        final globs = SearchPathFilter._compile(
          when == null ? _withDescendants(pattern) : [pattern],
        );
        for (final glob in globs) {
          glob.matches('');
        }
        if (when == null) _plainExcludes.add(pattern);
        _excludes.add((globs: globs, when: when as String?));
      } on FormatException {
        // Ignore malformed settings entries as the Explorer does.
      }
    }
  }

  bool _useIgnoreFiles = true;
  bool _useParentIgnoreFiles = false;
  bool _useGlobalIgnoreFiles = false;
  bool _followSymlinks = true;
  late final TextEncoding? _encoding;
  final _plainExcludes = <String>[];
  final _excludes = <({List<Glob> globs, String? when})>[];

  bool _excludesPath(String root, String path, {required bool ripgrep}) =>
      _excludes.any((rule) {
        final when = rule.when;
        if (when == null && ripgrep) return false;
        if (!rule.globs.any((glob) => glob.matches(path))) return false;
        if (when == null) return true;
        final sibling = when.replaceFirst(
          r'$(basename)',
          p.posix.basenameWithoutExtension(path),
        );
        if (sibling != p.basename(sibling) || sibling == '..') return false;
        final directory = p.join(root, p.posix.dirname(path));
        return FileSystemEntity.typeSync(p.join(directory, sibling),
                followLinks: false) !=
            FileSystemEntityType.notFound;
      });

  static void _mergeExcludes(Map<String, Object?> target, Object? value) {
    if (value is! Map) return;
    for (final MapEntry(key: pattern, :value) in value.entries) {
      if (pattern is String) target[pattern] = value;
    }
  }
}

String _anchorGlob(String pattern) =>
    pattern.startsWith('**') || pattern.startsWith('/') ? pattern : '/$pattern';

String _searchFileKey(String path) {
  final normalized = p.posix.normalize(path.replaceAll('\\', '/'));
  return Platform.isLinux ? normalized : normalized.toLowerCase();
}

Iterable<String> _ripgrepScope(
  Set<String>? files,
  List<String> global,
  List<String> scoped,
) {
  if (files != null) {
    final globs = <String>{};
    var commandLength = 0;
    for (final file in files) {
      for (final pattern
          in _includeWithAncestors(_escapeSearchFolderPath(file))) {
        if (globs.add(pattern)) commandLength += pattern.length + 12;
        if (commandLength > 8192) break;
      }
      if (commandLength > 8192) break;
    }
    if (commandLength <= 8192) return globs;
  }
  return {
    ...global.where((pattern) => pattern.isNotEmpty),
    for (final pattern in scoped) ..._includeWithAncestors(pattern),
  };
}

// Ripgrep must be allowed to traverse an ignored ancestor of an explicitly
// included path. Keep the exact file selection in [SearchPathFilter.allows].
Iterable<String> _includeWithAncestors(String pattern) sync* {
  final components = _splitPatterns(pattern, separator: '/', trim: false);
  var prefix = '';
  for (final part in components) {
    prefix = prefix.isEmpty ? part : '$prefix/$part';
    yield _anchorGlob(prefix);
  }
}

({List<String> global, Map<String, List<String>> scoped}) _parse(
  String input,
  Map<String, String> roots,
  bool multiRoot, {
  bool owningRootOnly = false,
}) {
  final global = <String>[];
  final scoped = <String, List<String>>{};
  void addScoped(String root, String pattern) {
    scoped.putIfAbsent(root, () => []).addAll(_withDescendants(pattern));
  }

  for (final segment in _splitPatterns(input)) {
    final slashes = segment.replaceAll('\\', '/');
    final pattern = slashes.replaceFirst(RegExp(r'/+$'), '');
    if (p.isAbsolute(slashes)) {
      final matches = <String, String>{};
      for (final root in roots.keys) {
        final escapedRoot = _escapeSearchFolderPath(root);
        final base =
            p.equals(escapedRoot, slashes) || p.isWithin(escapedRoot, slashes)
                ? escapedRoot
                : root;
        if (!p.equals(base, slashes) && !p.isWithin(base, slashes)) continue;
        final relative = p.relative(slashes, from: base).replaceAll('\\', '/');
        matches[root] = relative == '.' ? '' : relative;
      }
      if (matches.isEmpty) {
        throw FormatException('搜索路径不在当前工作区内：$segment');
      }
      if (owningRootOnly) {
        final owner =
            matches.keys.reduce((a, b) => a.length >= b.length ? a : b);
        addScoped(owner, matches[owner]!);
      } else {
        matches.forEach(addScoped);
      }
    } else if (pattern == '..' || pattern.startsWith('../')) {
      throw FormatException('搜索路径不在当前工作区内：$segment');
    } else if (pattern == '.' || pattern.startsWith('./')) {
      final path = pattern == '.' ? '' : pattern.substring(2);
      if (multiRoot) {
        if (path.isEmpty) continue;
        var matched = false;
        for (final MapEntry(key: root, value: label) in roots.entries) {
          if (path == label || path.startsWith('$label/')) {
            matched = true;
            addScoped(
                root, path == label ? '' : path.substring(label.length + 1));
          }
        }
        if (!matched) {
          throw FormatException('工作区中没有对应的根：$path');
        }
      } else if (roots.keys.firstOrNull case final root?) {
        addScoped(root, path);
      }
    } else {
      final glob = pattern.startsWith('.') ? '*$pattern' : pattern;
      final expanded = '**/$glob'.replaceAll('**/**', '**');
      global.addAll(_withDescendants(expanded));
    }
  }
  return (global: global, scoped: scoped);
}

List<String> _withDescendants(String pattern) => [
      pattern,
      if (pattern.isNotEmpty && !pattern.endsWith('**')) '$pattern/**',
    ];

Iterable<String> _splitPatterns(
  String input, {
  String separator = ',',
  bool trim = true,
}) sync* {
  var start = 0;
  var braces = 0;
  var inClass = false;
  for (var i = 0; i < input.length; i++) {
    switch (input[i]) {
      case '[':
        inClass = true;
      case ']':
        inClass = false;
      case '{' when !inClass:
        braces++;
      case '}' when !inClass && braces > 0:
        braces--;
      case final character
          when character == separator && !inClass && braces == 0:
        final segment = input.substring(start, i);
        final pattern = trim ? segment.trim() : segment;
        if (pattern.isNotEmpty) yield pattern;
        start = i + 1;
    }
  }
  final segment = input.substring(start);
  final pattern = trim ? segment.trim() : segment;
  if (pattern.isNotEmpty) yield pattern;
}
