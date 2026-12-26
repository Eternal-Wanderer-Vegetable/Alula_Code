import 'package:path/path.dart' as p;

typedef GitEditorTab = ({String path, String group, bool active});

/// Workspace journal stores paths and activation only, never document text.
/// Keep at most 32 recently saved branches across all repositories.
class GitWorkingSets {
  static const capacity = 32;
  static const maxTabs = 64;
  static const _budget = 32768;
  final _entries = <(String, String), List<GitEditorTab>>{};
  void clear() => _entries.clear();
  void removeWhere(bool Function(String) removed) =>
      _entries.removeWhere((key, _) => removed(key.$1));

  void moveBranch(String root, String branch, String? next) {
    final tabs = _entries.remove((root, branch));
    if (next == null) return;
    _entries.remove((root, next));
    if (tabs != null) _entries[(root, next)] = tabs;
  }

  List<GitEditorTab>? read(String root, String branch) =>
      _entries[(root, branch)];

  void save(String root, String branch, Iterable<GitEditorTab> tabs) {
    if (!p.isAbsolute(root) ||
        root.length > 4096 ||
        branch.isEmpty ||
        branch.length > 4096) {
      return;
    }
    final retained = <GitEditorTab>[];
    var remaining = _budget;
    for (final tab in tabs.take(maxTabs)) {
      final path = tab.path;
      if (!p.isAbsolute(path) ||
          p.normalize(path) != path ||
          path.contains('\x00') ||
          !p.isWithin(root, path) ||
          tab.group.length > 128 ||
          p.split(path).any((part) => part.toLowerCase() == '.git')) {
        continue;
      }
      remaining -= path.length + tab.group.length;
      if (remaining < 0) break;
      retained.add(tab);
    }
    _entries.remove((root, branch));
    if (_entries.length >= capacity) _entries.remove(_entries.keys.first);
    _entries[(root, branch)] = List.unmodifiable(retained);
  }

  List<Object> encode() => [
        for (final item in _entries.entries)
          [
            item.key.$1,
            item.key.$2,
            [
              for (final t in item.value) [t.path, t.group, t.active]
            ]
          ],
      ];

  void restore(Object? raw) {
    clear();
    if (raw is! List) return;
    for (final entry in raw.take(capacity)) {
      if (entry case [String root, String branch, List tabs]) {
        save(root, branch, [
          for (final tab in tabs.take(maxTabs))
            if (tab case [String path, String group, bool active])
              (path: path, group: group, active: active),
        ]);
      }
    }
  }
}
