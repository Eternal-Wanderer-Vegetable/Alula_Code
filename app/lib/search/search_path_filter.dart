import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// Include and exclude patterns compiled for a single workspace root.
class SearchPathFilter {
  const SearchPathFilter.all()
      : _includes = const [],
        _excludes = const [];

  SearchPathFilter._(Iterable<String> includes, Iterable<String> excludes)
      : _includes = _compile(includes),
        _excludes = _compile(excludes);

  final List<Glob> _includes;
  final List<Glob> _excludes;

  bool allows(String path) =>
      (_includes.isEmpty || _includes.any((glob) => glob.matches(path))) &&
      !_excludes.any((glob) => glob.matches(path));

  /// [roots] maps filesystem paths to the labels displayed in the workbench.
  /// A qualified include restricts the roots first. Within a selected root,
  /// global and local include patterns form a union, and excludes take priority.
  static Map<String, SearchPathFilter> forWorkspace({
    required Map<String, String> roots,
    required bool multiRoot,
    required String include,
    required String exclude,
  }) {
    final includes = _parse(include, roots, multiRoot);
    final excludes = _parse(exclude, roots, multiRoot);
    return {
      for (final root in roots.keys)
        if ((includes.scoped.isEmpty || includes.scoped.containsKey(root)) &&
            !(excludes.scoped[root]?.contains('') ?? false))
          root: SearchPathFilter._(
            [...includes.global, ...?includes.scoped[root]],
            [...excludes.global, ...?excludes.scoped[root]],
          ),
    };
  }

  static List<Glob> _compile(Iterable<String> patterns) => [
        for (final pattern in patterns.toSet())
          if (pattern.isNotEmpty)
            Glob(pattern, context: p.posix, caseSensitive: Platform.isLinux),
      ];
}

({List<String> global, Map<String, List<String>> scoped}) _parse(
  String input,
  Map<String, String> roots,
  bool multiRoot,
) {
  final global = <String>[];
  final scoped = <String, List<String>>{};
  void addScoped(String root, String pattern) {
    scoped.putIfAbsent(root, () => []).addAll(_withDescendants(pattern));
  }

  for (final segment in _splitPatterns(input)) {
    final slashes = segment.replaceAll('\\', '/');
    final pattern = slashes.replaceFirst(RegExp(r'/+$'), '');
    if (p.isAbsolute(slashes)) {
      final matchingRoots = roots.keys.where(
        (root) => p.equals(root, slashes) || p.isWithin(root, slashes),
      );
      if (matchingRoots.isEmpty) {
        throw FormatException('搜索路径不在当前工作区内：$segment');
      }
      for (final root in matchingRoots) {
        final relative = p.relative(slashes, from: root).replaceAll('\\', '/');
        addScoped(root, relative == '.' ? '' : relative);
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

Iterable<String> _splitPatterns(String input) sync* {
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
      case ',' when !inClass && braces == 0:
        final pattern = input.substring(start, i).trim();
        if (pattern.isNotEmpty) yield pattern;
        start = i + 1;
    }
  }
  final pattern = input.substring(start).trim();
  if (pattern.isNotEmpty) yield pattern;
}
