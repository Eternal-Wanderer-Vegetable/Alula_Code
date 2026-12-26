import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'git_change_view.dart';
import 'git_graph_filters.dart';
import 'git_input_history.dart';
import 'git_working_sets.dart';

/// Window state uses physical roots exclusively. Neither a label nor a row
/// index survives repository discovery, sorting or a workspace change.
class GitRepositorySelection {
  static const limit = 64;
  String? _workspace;
  String? _lastFile;
  String? active;
  // Returning from an editor should preserve the last explicit list choice.
  String? focused;
  String? pinned;
  bool single = false;
  String order = 'discoveryTime';
  int rows = 10;
  bool expanded = true;
  bool alwaysShow = false;
  final closed = <String>{};
  final visible = <String>{};
  final manual = <String>{};
  final drafts = <String, TextEditingValue>{};
  final _histories = <String, GitInputHistory>{};

  GitInputHistory history(String path) {
    if (!_histories.containsKey(path) && _histories.length >= limit) {
      _histories.remove(_histories.keys
          .firstWhere(closed.contains, orElse: () => _histories.keys.first));
    }
    return _histories.putIfAbsent(path, GitInputHistory.new);
  }

  List<String> open = const [];
  List<String> _folders = const [];
  Object? pendingRestore;
  final changes = GitChangeView();
  final graphFilters = GitGraphFilters(limit);
  final workingSets = GitWorkingSets();

  bool bind(String identity, List<String> folders) {
    if (identity == _workspace) {
      for (final old in _folders.where((root) => !folders.contains(root))) {
        bool removed(String root) =>
            p.equals(root, old) || p.isWithin(old, root);
        closed.removeWhere(removed);
        manual.removeWhere(removed);
        changes.removeWhere(removed);
        graphFilters.removeWhere(removed);
        workingSets.removeWhere(removed);
        drafts.removeWhere((root, _) => removed(root));
        _histories.removeWhere((root, _) => removed(root));
      }
      _folders = folders;
      return false;
    }
    _folders = folders;
    _workspace = identity;
    open = const [];
    active = focused = pinned = _lastFile = null;
    expanded = true;
    visible.clear();
    closed.clear();
    manual.clear();
    drafts.clear();
    _histories.clear();
    final data = pendingRestore;
    workingSets.restore(data is Map && data['workspace'] == identity ? data['workingSets'] : null);
    graphFilters.restore(
        data is Map && data['workspace'] == identity ? data['graphRefs'] : null,
        _valid);
    changes.restore(
        data is Map && data['workspace'] == identity ? data['changes'] : null,
        _valid);
    if (data is! Map || data['workspace'] != identity) return true;
    pendingRestore = null;
    List<String> paths(Object? list) => list is List
        ? list.take(limit).whereType<String>().where(_valid).toList()
        : const [];
    expanded = data['expanded'] != false;
    closed.addAll(paths(data['closed']));
    visible.addAll(paths(data['visible']));
    open = paths(data['open']);
    if (data['active'] case final String path when open.contains(path)) {
      active = path;
    }
    var remaining = _draftBudget;
    if (data['drafts'] case final Map entries) {
      for (final entry in entries.entries.take(limit)) {
        final path = entry.key;
        final value = entry.value;
        if (path is String &&
            _valid(path) &&
            value is String &&
            value.length <= remaining &&
            value.isNotEmpty) {
          remaining -= value.length;
          drafts[path] = TextEditingValue(text: value);
        }
      }
    }
    if (data['inputHistory'] case final Map histories) {
      for (final entry in histories.entries.take(limit)) {
        final path = entry.key;
        final values = entry.value;
        if (path is! String || !_valid(path) || values is! List) continue;
        final accepted = <String>[];
        for (final text in values.take(GitInputHistory.capacity - 1)) {
          if (text is! String ||
              text.isEmpty ||
              text.length > remaining ||
              text.length > GitInputHistory.budget) {
            continue;
          }
          remaining -= text.length;
          accepted.add(text);
        }
        if (accepted.isNotEmpty) {
          accepted.reversed.forEach(history(path).remember);
        }
      }
    }
    return true;
  }

  static bool _valid(String path) =>
      path.length <= 32768 && p.isAbsolute(path) && !path.contains('\u0000');
  static const _draftBudget = 1024 * 1024;

  Map<String, Object?> encode() {
    var remaining = _draftBudget;
    final saved = <String, String>{};
    for (final entry in drafts.entries) {
      final text = entry.value.text;
      if (text.isEmpty || text.length > remaining) continue;
      saved[entry.key] = text;
      remaining -= text.length;
    }
    final histories = <String, List<String>>{};
    for (final entry in _histories.entries) {
      for (final text in entry.value.newestFirst) {
        if (text.length > remaining) continue;
        remaining -= text.length;
        (histories[entry.key] ??= []).add(text);
      }
    }
    return {
      'inputHistory': histories,
      'workspace': _workspace,
      'closed': closed.toList(),
      'visible': visible.toList(),
      'open': open,
      'active': active,
      'expanded': expanded,
      'drafts': saved,
      'changes': changes.encode(),
      'graphRefs': graphFilters.encode(),
      'workingSets': workingSets.encode(),
    };
  }

  void edit(String path, TextEditingValue value) {
    history(path).edited(value.text);
    if (value.text.isEmpty) {
      drafts.remove(path);
    } else {
      drafts[path] = value.copyWith(composing: TextRange.empty);
    }
  }

  bool configure(
      {required bool singleMode,
      required Object? sort,
      required Object? visibleRows,
      required bool show}) {
    final sortKey =
        sort == 'name' || sort == 'path' ? sort as String : 'discoveryTime';
    final count = visibleRows is num ? visibleRows.toInt().clamp(0, limit) : 10;
    final changed = single != singleMode ||
        order != sortKey ||
        rows != count ||
        show != alwaysShow;
    if (singleMode != single) {
      single = singleMode;
      if (!single) visible.addAll(open);
    }
    order = sortKey;
    rows = count;
    alwaysShow = show;
    return changed;
  }

  // A direct child already belongs to the current repository. Keep its
  // identity in sync even when the workbench can skip an extra status call.
  void noteFile(String? file) {
    _lastFile = file;
  }

  void reconcile(List<String> roots, String? file, String? owner,
      {String? requested}) {
    final next = roots.where((path) => !closed.contains(path)).toList();
    if (order != 'discoveryTime') {
      next.sort((a, b) {
        final byName = order == 'name'
            ? p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase())
            : 0;
        return byName == 0 ? a.compareTo(b) : byName;
      });
    }
    if (!next.contains(pinned)) pinned = null;
    visible.removeWhere((path) => !next.contains(path));
    if (!single) visible.addAll(next.where((path) => !open.contains(path)));
    open = List.unmodifiable(next);
    graphFilters
        .removeWhere((root) => !open.contains(root) && !closed.contains(root));
    changes
        .removeWhere((root) => !open.contains(root) && !closed.contains(root));
    if (!open.contains(active)) {
      active = visible.firstOrNull ?? open.firstOrNull;
    }
    if (requested != null && open.contains(requested)) {
      active = requested;
    } else if (pinned != null) {
      active = pinned;
    } else if (file != _lastFile && owner != null && open.contains(owner)) {
      active = owner;
    }
    if (!open.contains(focused)) focused = active;
    _lastFile = file;
    if (single) visible.clear();
    if (active != null) visible.add(active!);
    _histories.removeWhere(
        (path, _) => !open.contains(path) && !closed.contains(path));
    drafts.removeWhere(
        (path, _) => !open.contains(path) && !closed.contains(path));
    while (drafts.length > limit) {
      drafts.remove(drafts.keys
          .firstWhere(closed.contains, orElse: () => drafts.keys.first));
    }
  }

  void select(String path,
      {bool toggle = false, bool range = false, bool pin = false}) {
    if (!open.contains(path)) return;
    focused = path;
    pinned = pin ? path : null;
    if (!single && range && open.contains(active)) {
      final a = open.indexOf(active!);
      final b = open.indexOf(path);
      visible
        ..clear()
        ..addAll(open.getRange(a < b ? a : b, (a > b ? a : b) + 1));
    } else if (!single && toggle) {
      if (visible.contains(path) && visible.length > 1) {
        visible.remove(path);
        if (active == path) active = visible.first;
        return;
      }
      visible.add(path);
    } else {
      visible
        ..clear()
        ..add(path);
    }
    active = path;
  }

  void close(Iterable<String> paths) {
    for (final path in paths) {
      if (!open.contains(path)) continue;
      if (closed.length == limit) closed.remove(closed.first);
      closed.add(path);
      manual.remove(path);
      visible.remove(path);
      if (pinned == path) pinned = null;
    }
    open = open.where((path) => !closed.contains(path)).toList();
    if (!open.contains(active)) {
      active = visible.firstOrNull ?? open.firstOrNull;
    }
    if (!open.contains(focused)) focused = active;
    if (active != null) visible.add(active!);
  }
}
