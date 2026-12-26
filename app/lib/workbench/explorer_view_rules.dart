import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:intl4x/collation.dart';
import 'package:path/path.dart' as p;

import '../configuration/configuration_layers.dart';
import 'jsonc.dart';
import 'open_editors_sort_order.dart';

/// A bounded read for local Explorer settings and ignore files.
String? _readRuleFile(String path) {
  final file = File(path);
  // Skip non-files before opening, including special filesystem entries.
  if (file.statSync().type != FileSystemEntityType.file) return null;
  final handle = file.openSync();
  try {
    const maxBytes = 1024 * 1024;
    final bytes = handle.readSync(maxBytes + 1);
    if (bytes.length > maxBytes) {
      throw const FormatException('Explorer rule file exceeds 1 MiB');
    }
    return utf8.decode(bytes);
  } finally {
    handle.closeSync();
  }
}

Map<String, Object?> readExplorerConfiguration(String path) {
  final text = _readRuleFile(path);
  if (text == null) return const {};
  final settings = decodeJsonc(text);
  if (settings is! Map<String, Object?>) {
    throw const FormatException('Expected a settings object');
  }
  return settings;
}

Glob? _compileGlob(String pattern, {required bool caseSensitive}) {
  if (pattern.isEmpty) return null;
  try {
    final glob = Glob(pattern, context: p.posix, caseSensitive: caseSensitive);
    glob.matches(''); // Compile the matcher before it reaches tree rendering.
    return glob;
  } on FormatException {
    return null;
  }
}

enum ExplorerAutoReveal { scroll, focusNoScroll, off }

class ExplorerRevealExcludes {
  ExplorerRevealExcludes(ConfigurationLayers settings) {
    final entries = settings.getValue('explorer.autoRevealExclude');
    if (entries is! Map<String, Object?>) return;
    for (final MapEntry(key: pattern, :value) in entries.entries) {
      final when = value is Map ? value['when'] : null;
      if (value != true && when is! String) continue;
      var normalized = pattern.trim();
      if (Platform.isWindows && p.windows.isAbsolute(normalized)) {
        normalized = normalized.replaceAll('\\', '/');
      }
      final absolute = p.posix.isAbsolute(normalized) ||
          (Platform.isWindows && p.windows.isAbsolute(normalized));
      if (Platform.isWindows && normalized.length > 1 && normalized[1] == ':') {
        normalized = normalized[0].toLowerCase() + normalized.substring(1);
      }
      final glob = _compileGlob(normalized, caseSensitive: true);
      if (glob != null) {
        _rules.add((glob: glob, absolute: absolute, when: when as String?));
      }
    }
  }

  final _rules = <({Glob glob, bool absolute, String? when})>[];

  bool matches(String path, String root, {bool Function(String)? hasSibling}) {
    final relative = p.split(p.relative(path, from: root)).join('/');
    var absolute = p.normalize(path).replaceAll('\\', '/');
    if (Platform.isWindows && absolute.length > 1 && absolute[1] == ':') {
      absolute = absolute[0].toLowerCase() + absolute.substring(1);
    }
    return _rules.any((rule) {
      if (!rule.glob.matches(rule.absolute ? absolute : relative)) return false;
      final when = rule.when;
      return when == null ||
          (hasSibling?.call(when.replaceFirst(
                  r'$(basename)', p.basenameWithoutExtension(path))) ??
              false);
    });
  }
}

class ExplorerFolderRules {
  ExplorerFolderRules(ConfigurationLayers settings)
      : excludeGitIgnore =
            settings.getValue('explorer.excludeGitIgnore') == true {
    final entries = settings.getValue('files.exclude');
    if (entries is! Map<String, Object?>) return;
    for (final MapEntry(key: pattern, :value) in entries.entries) {
      final when = value is Map ? value['when'] : null;
      if (value != true && when is! String) continue;
      final glob = _compileGlob(pattern.trim(), caseSensitive: true);
      if (glob != null) _excludes.add((glob: glob, when: when as String?));
    }
  }

  final bool excludeGitIgnore;
  final _excludes = <({Glob glob, String? when})>[];

  bool excludes(
      String relativePath, String name, bool Function(String) hasSibling) {
    for (final rule in _excludes) {
      if (!rule.glob.matches(relativePath)) continue;
      final when = rule.when;
      if (when == null ||
          hasSibling(when.replaceFirst(
              r'$(basename)', p.basenameWithoutExtension(name)))) {
        return true;
      }
    }
    return false;
  }
}

/// Rules of one directory. The caller visits parent listings before children,
/// allowing a nested file to override an ancestor's rules for its own entries.
class ExplorerIgnoreFile {
  ExplorerIgnoreFile._(this._rules);

  final List<({Glob glob, bool negated, bool directoryOnly})> _rules;

  // Git treats ']' outside a character class literally. package:glob rejects
  // it, including in a filename such as \[1] produced by git.ignore.
  static String _escapeIgnoreClosingBrackets(String pattern) {
    if (!pattern.contains(']')) return pattern;
    final result = StringBuffer();
    var inClass = false;
    var escaped = false;
    for (final unit in pattern.codeUnits) {
      if (escaped) {
        escaped = false;
      } else if (unit == 0x5c) {
        escaped = true;
      } else if (unit == 0x5b) {
        inClass = true;
      } else if (unit == 0x5d) {
        if (!inClass) result.write(r'\');
        inClass = false;
      }
      result.writeCharCode(unit);
    }
    return result.toString();
  }

  static ExplorerIgnoreFile? read(String path, {required bool caseSensitive}) {
    final String? source;
    try {
      source = _readRuleFile(path);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
    if (source == null) return null;
    final rules = <({Glob glob, bool negated, bool directoryOnly})>[];
    for (var pattern in const LineSplitter().convert(source)) {
      pattern = pattern.trim();
      if (pattern.isEmpty || pattern.startsWith('#')) continue;
      final negated = pattern.startsWith('!');
      if (negated) pattern = pattern.substring(1);
      final directoryOnly = pattern.endsWith('/');
      if (directoryOnly) pattern = pattern.substring(0, pattern.length - 1);
      if (pattern.isEmpty) continue;
      if (pattern.startsWith('/')) {
        pattern = pattern.substring(1);
      } else if (!pattern.contains('/')) {
        pattern = '**/$pattern';
      }
      pattern = _escapeIgnoreClosingBrackets(pattern);
      // Braces in .gitignore are literals; files.exclude supports alternation.
      pattern = pattern.replaceAllMapped(
        RegExp(r'(?<!\\)[{}]'),
        (match) => '\\${match[0]}',
      );
      for (final candidate in [
        pattern,
        if (!negated && pattern.endsWith('/**'))
          pattern.substring(0, pattern.length - 3),
      ]) {
        final glob = _compileGlob(candidate, caseSensitive: caseSensitive);
        if (glob != null) {
          rules.add(
              (glob: glob, negated: negated, directoryOnly: directoryOnly));
        }
      }
    }
    return ExplorerIgnoreFile._(rules);
  }

  /// Null means the parent ignore file can decide. Negations in the same
  /// ignore file take precedence, as in the pinned Explorer's IgnoreFile.
  bool? ignores(String relativePath, {required bool isDirectory}) {
    var ignored = false;
    for (final rule in _rules) {
      if (rule.directoryOnly && !isDirectory) continue;
      if (!rule.glob.matches(relativePath)) continue;
      if (rule.negated) return false;
      ignored = true;
    }
    return ignored ? true : null;
  }
}

enum _SortOrder {
  defaultOrder,
  mixed,
  filesFirst,
  type,
  modified,
  foldersNestsFiles
}

enum _NameOrder { defaultOrder, upper, lower, unicode }

class ExplorerSort {
  ExplorerSort(ConfigurationLayers settings)
      : this._(
          settings.getValue('explorer.sortOrder'),
          settings.getValue('explorer.sortOrderLexicographicOptions'),
          settings.getValue('explorer.sortOrderReverse') == true,
        );

  ExplorerSort._(Object? order, Object? nameOrder, this._reverse)
      : _order = _SortOrder.values.firstWhere(
            (candidate) => candidate.name == order,
            orElse: () => _SortOrder.defaultOrder),
        _nameOrder = _NameOrder.values.firstWhere(
            (candidate) => candidate.name == nameOrder,
            orElse: () => _NameOrder.defaultOrder);

  final _SortOrder _order;
  final _NameOrder _nameOrder;
  final bool _reverse;

  bool get needsModifiedTime => _order == _SortOrder.modified;
  bool get prioritizesNests => _order == _SortOrder.foldersNestsFiles;

  static final _extensionCollation =
      Collation(numeric: true, sensitivity: Sensitivity.accent);

  int compare(
    ({String name, bool isDirectory, bool hasNests, int? modified}) a,
    ({String name, bool isDirectory, bool hasNests, int? modified}) b,
  ) {
    final result = _compare(a, b);
    return _reverse ? -result : result;
  }

  int _compare(
    ({String name, bool isDirectory, bool hasNests, int? modified}) a,
    ({String name, bool isDirectory, bool hasNests, int? modified}) b,
  ) {
    if (_order != _SortOrder.mixed && a.isDirectory != b.isDirectory) {
      final foldersFirst = _order != _SortOrder.filesFirst;
      return a.isDirectory == foldersFirst ? -1 : 1;
    }
    if (prioritizesNests && a.hasNests != b.hasNests) {
      return a.hasNests ? -1 : 1;
    }
    if (needsModifiedTime && a.modified != b.modified) {
      if (a.modified == null) return -1;
      if (b.modified == null) return 1;
      return b.modified!.compareTo(a.modified!);
    }
    if (_order == _SortOrder.type && !a.isDirectory) {
      final first = _extension(a.name);
      final second = _extension(b.name);
      final extensionOrder = _nameOrder == _NameOrder.unicode
          ? first.toLowerCase().compareTo(second.toLowerCase())
          : _extensionCollation.compare(first, second);
      if (extensionOrder != 0) return extensionOrder;
      final byLength = first.length.compareTo(second.length);
      if (byLength != 0) return byLength;
    }
    if (_nameOrder == _NameOrder.unicode) return a.name.compareTo(b.name);
    if (_nameOrder == _NameOrder.upper || _nameOrder == _NameOrder.lower) {
      final first = _initialCase(a.name);
      final second = _initialCase(b.name);
      if (first != 0 && second != 0 && first != second) {
        return _nameOrder == _NameOrder.upper ? second - first : first - second;
      }
    }
    return compareOpenEditorsNames(a.name, b.name);
  }

  static String _extension(String name) =>
      name.startsWith('.') ? '' : p.extension(name).replaceFirst('.', '');

  static int _initialCase(String name) {
    if (name.isEmpty) return 0;
    final first = name[0];
    if (first != first.toLowerCase()) return 1;
    return first != first.toUpperCase() ? -1 : 0;
  }
}
