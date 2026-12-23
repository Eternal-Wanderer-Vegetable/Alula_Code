import 'package:flutter/foundation.dart';

/// No stored entry means Auto. The All preset is distinct from a snapshot
/// of the current names, so it also includes branches created later.
class GitGraphFilters {
  GitGraphFilters(this.limit);
  final int limit;
  final _entries = <String, List<String>>{};
  static const all = 'all';
  static const maxNames = 64;

  List<String> forRoot(String root) => _entries[root] ?? const [];

  bool save(String root, List<String> refs) {
    if (listEquals(forRoot(root), refs)) return false;
    if (refs.isEmpty) return _entries.remove(root) != null;
    if (!(refs.length == 1 && refs.single == all) &&
        (refs.length > maxNames ||
            refs.any((e) => !e.startsWith('refs/')) ||
            refs.fold<int>(0, (n, ref) => n + ref.length) > 24000)) {
      return false;
    }
    _entries.remove(root);
    if (_entries.length >= limit) _entries.remove(_entries.keys.first);
    _entries[root] = List.unmodifiable(refs.toSet());
    return true;
  }

  void removeWhere(bool Function(String) removed) =>
      _entries.removeWhere((root, _) => removed(root));

  Map<String, List<String>> encode() => Map.of(_entries);

  void restore(Object? value, bool Function(String) valid) {
    _entries.clear();
    if (value is! Map) return;
    for (final entry in value.entries.take(limit)) {
      final path = entry.key;
      final names = entry.value;
      if (path is String &&
          valid(path) &&
          names is List &&
          names.length <= maxNames &&
          names.every((e) => e is String)) {
        save(path, names.cast<String>());
      }
    }
  }
}
