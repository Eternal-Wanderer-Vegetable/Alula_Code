import 'package:intl4x/collation.dart';

import 'git_cli.dart';
import 'git_resource.dart';

enum GitChangeSort {
  name('按名称排序'),
  path('按路径排序'),
  status('按状态排序');

  const GitChangeSort(this.label);
  final String label;
  static GitChangeSort? parse(Object? value) =>
      values.where((key) => key.name == value).firstOrNull;
}

/// Workspace overrides are separate from settings and repository ordering.
/// Only collapsed paths are retained, never snapshots, callbacks or row indices.
class GitChangeView {
  bool? modeOverride;
  GitChangeSort? sortOverride;
  bool defaultTree = false;
  GitChangeSort defaultSort = GitChangeSort.path;
  bool compact = true;
  bool get tree => modeOverride ?? defaultTree;
  GitChangeSort get sort =>
      tree ? GitChangeSort.path : sortOverride ?? defaultSort;
  Map<String, Object> get context => {
        'scmViewMode': tree ? 'tree' : 'list',
        'scmViewSortKey': sort.name,
      };

  final _collapsed = <String, Set<String>>{};
  Set<String> collapsed(String root) => _collapsed[root] ?? const {};
  void removeWhere(bool Function(String root) removed) =>
      _collapsed.removeWhere((root, _) => removed(root));

  // The first component is the group key. An empty suffix is its header.
  static String key(GitChangeGroup group, [String path = '']) =>
      '${group.rowKey}/$path';

  static Set<String> bounded(Iterable<String> values) {
    var remaining = 16384;
    final kept = <String>{};
    for (final path in values) {
      if (path.length > remaining ||
          path.length < 2 ||
          path[1] != '/' ||
          !GitChangeGroup.values.any((g) => g.rowKey == path[0]) ||
          path.contains('\u0000') ||
          !kept.add(path)) {
        continue;
      }
      remaining -= path.length;
      if (kept.length == 512) break;
    }
    return Set.unmodifiable(kept);
  }

  void save(String root, Iterable<String> paths) {
    _collapsed.remove(root);
    final next = bounded(paths);
    if (next.isEmpty) return;
    if (_collapsed.length >= 64) _collapsed.remove(_collapsed.keys.first);
    _collapsed[root] = next;
  }

  Map<String, Object?> encode() => {
        'tree': modeOverride,
        'sort': sortOverride?.name,
        'collapsed':
            _collapsed.map((root, paths) => MapEntry(root, paths.toList())),
      };

  void restore(Object? data, bool Function(String) valid) {
    modeOverride = null;
    sortOverride = null;
    _collapsed.clear();
    if (data is! Map) return;
    if (data['tree'] case final bool value) modeOverride = value;
    sortOverride = GitChangeSort.parse(data['sort']);
    if (data['collapsed'] case final Map saved) {
      for (final entry in saved.entries.take(64)) {
        final root = entry.key;
        final paths = entry.value;
        if (root is String && valid(root) && paths is List) {
          save(root, paths.take(512).whereType<String>());
        }
      }
    }
  }
}

final _names = Collation(numeric: true, sensitivity: Sensitivity.base);
// Some hosts (including the Flutter test binding) expose only ordinal
// comparison. Prefix significant digits with their length on those hosts.
// This also orders digit runs longer than a machine integer without parsing.
final _natural = _names.compare('2', '10') < 0;
final _digits = RegExp(r'[0-9]+');
String _ordinalKey(String value) =>
    value.toLowerCase().replaceAllMapped(_digits, (m) {
      final raw = m[0]!;
      var start = 0;
      while (start + 1 < raw.length && raw.codeUnitAt(start) == 48) {
        start++;
      }
      final digits = raw.substring(start);
      return '${digits.length.toString().padLeft(10, '0')}$digits';
    });

int _name(String a, String b) {
  final byName = _natural
      ? _names.compare(a, b)
      : _ordinalKey(a).compareTo(_ordinalKey(b));
  return byName == 0 ? a.compareTo(b) : byName;
}

// The fixed English Git extension sorts by decoration tooltip, including
// the side of a mixed resource, then uses the normal path comparator.
String _tooltip(GitStatusEntry e, GitChangeGroup group) {
  if (e.isConflict) {
    return switch (e.code) {
      'AU' => 'Added By Us',
      'UA' => 'Added By Them',
      'DD' => 'Both Deleted',
      'AA' => 'Both Added',
      'UD' => 'Deleted By Them',
      'DU' => 'Deleted By Us',
      _ => 'Both Modified',
    };
  }
  if (e.isUntracked) return 'Untracked';
  if (e.isIgnored) return 'Ignored';
  final staged = group == GitChangeGroup.staged;
  return switch (staged ? e.x : e.y) {
    'A' => staged ? 'Index Added' : 'Intent to Add',
    'C' => 'Index Copied',
    'D' => staged ? 'Index Deleted' : 'Deleted',
    'R' => staged ? 'Index Renamed' : 'Intent to Rename',
    'T' => 'Type Changed',
    _ => staged ? 'Index Modified' : 'Modified',
  };
}

int _path(List<String> a, List<String> b) {
  for (var i = 0;; i++) {
    if (i == a.length - 1) return i == b.length - 1 ? _name(a[i], b[i]) : -1;
    if (i == b.length - 1) return 1;
    final result = a[i].toLowerCase().compareTo(b[i].toLowerCase());
    if (result != 0) return result;
  }
}

class GitChangeItem {
  const GitChangeItem(this.path, this.file, {this.depth = 0, this.parent});
  final String path;
  final GitStatusEntry? file;
  final int depth;
  final String? parent;
  bool get folder => file == null;
  String get label => path.substring(parent == null ? 0 : parent!.length + 1);
}

Iterable<GitChangeItem> gitChangeList(
    List<GitStatusEntry> entries, GitChangeGroup group, GitChangeSort sort) {
  final rows = [
    for (final (i, e) in entries.indexed)
      (
        entry: e,
        parts: e.path.split('/'),
        status: sort == GitChangeSort.status ? _tooltip(e, group) : '',
        order: i
      )
  ];
  rows.sort((a, b) {
    final status = a.status.compareTo(b.status);
    if (status != 0) return status;
    final result = sort == GitChangeSort.name
        ? _name(a.parts.last, b.parts.last)
        : _path(a.parts, b.parts);
    return result != 0 ? result : a.order.compareTo(b.order);
  });
  return rows.map((e) => GitChangeItem(e.entry.path, e.entry));
}

class _Directory {
  final folders = <String, _Directory>{};
  final files = <GitStatusEntry>[];
}

// Build one group at a time. The stack lets a long single-child path
// compress without recursive traversal. Only visible rows reach the list.
Iterable<GitChangeItem> gitChangeTree(List<GitStatusEntry> entries,
    {required bool compact, required bool Function(String) collapsed}) sync* {
  final root = _Directory();
  for (final entry in entries) {
    var dir = root;
    final parts = entry.path.split('/');
    for (var i = 0; i < parts.length - 1; i++) {
      dir = dir.folders.putIfAbsent(parts[i], _Directory.new);
    }
    dir.files.add(entry);
  }

  final stack = <({GitChangeItem row, _Directory? children})>[];
  void push(_Directory dir, String? parent, int depth) {
    String name(GitStatusEntry e) =>
        e.path.substring((parent?.length ?? -1) + 1);
    dir.files.sort((a, b) => _name(name(b), name(a)));
    for (final file in dir.files) {
      stack.add((
        row: GitChangeItem(file.path, file, depth: depth, parent: parent),
        children: null
      ));
    }
    final keys = dir.folders.keys.toList()..sort(_name);
    for (final key in keys.reversed) {
      var child = dir.folders[key]!;
      final parts = [if (parent != null) parent, key];
      while (compact && child.files.isEmpty && child.folders.length == 1) {
        final step = child.folders.entries.single;
        parts.add(step.key);
        child = step.value;
      }
      stack.add((
        row: GitChangeItem(parts.join('/'), null, depth: depth, parent: parent),
        children: child
      ));
    }
  }

  push(root, null, 0);
  while (stack.isNotEmpty) {
    final (:row, :children) = stack.removeLast();
    yield row;
    if (children != null && !collapsed(row.path)) {
      push(children, row.path, row.depth + 1);
    }
  }
}
