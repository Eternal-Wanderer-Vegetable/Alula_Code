import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'git_cli.dart';
import 'git_resource.dart';

/// Use the side-specific token for SCM rows. Explorer and editor labels
/// receive the last decoration published for the path (working tree wins).
extension GitDecoration on GitStatusEntry {
  GitMark themedMark(bool staged, Map<String, int?> palette) {
    final base = mark(staged: staged);
    final token = switch (base.letter) {
      '!' => 'conflicting',
      'I' => 'ignored',
      'U' => 'untracked',
      'A' => 'added',
      'C' || 'R' => 'renamed',
      'D' => staged ? 'stageDeleted' : 'deleted',
      'M' when staged => 'stageModified',
      _ => 'modified',
    };
    final color = palette['gitDecoration.${token}ResourceForeground'];
    if (color == null) return base;
    return GitMark(base.letter, base.label, Color(color),
        deleted: base.deleted);
  }
}

class _DecorationNode {
  Map<String, _DecorationNode>? children;
  GitStatusEntry? direct;
  GitStatusEntry? descendant;
  GitStatusEntry? untracked;
}

/// Owned by one bounded Git status snapshot. No file reads, path resolution
/// or scanning of all entries on each tab, tree row or activity bar repaint.
class GitDecorationIndex {
  GitDecorationIndex(List<GitStatusEntry> entries) {
    for (final e in entries) {
      if (e.isUntracked) {
        _newFiles++;
      } else if (!e.isIgnored) {
        if (e.isConflict || e.hasStagedChanges) _tracked++;
        if (e.hasUnstagedChanges) _tracked++;
      }
      _insert(e.path, e);
      if (e.origPath case final String original when e.x == 'R' || e.y == 'R') {
        _insert(original, e);
      }
    }
  }

  final _root = _DecorationNode();
  int _tracked = 0;
  int _newFiles = 0;

  int count(Object? policy, GitUntrackedMode mode) {
    if (policy == 'off') return 0;
    if (policy == 'tracked' || mode == GitUntrackedMode.hidden) return _tracked;
    return _tracked + _newFiles;
  }

  String _key(String path) =>
      p.style == p.Style.windows ? path.toLowerCase() : path;

  void _insert(String path, GitStatusEntry entry) {
    var node = _root;
    final bubble = !entry.isIgnored &&
        (entry.isConflict ||
            (entry.hasUnstagedChanges ? entry.y : entry.x) != 'D');
    for (final part in _key(path).split('/')) {
      if (bubble) {
        if (entry.isUntracked) {
          if (node.untracked == null ||
              entry.path.compareTo(node.untracked!.path) < 0) {
            node.untracked = entry;
          }
        } else {
          if (node.descendant == null ||
              entry.path.compareTo(node.descendant!.path) < 0) {
            node.descendant = entry;
          }
        }
      }
      node = (node.children ??= {}).putIfAbsent(part, _DecorationNode.new);
    }
    node.direct = entry;
  }

  /// Exact file status without walking every change for each keystroke.
  GitStatusEntry? fileEntry(String relative) {
    var node = _root;
    for (final part in _key(relative).split('/')) {
      final child = node.children?[part];
      if (child == null) return null;
      node = child;
      if (node.direct?.isIgnored == true) return node.direct;
    }
    return node.direct;
  }

  ({String code, Color color})? lookup(String relative,
      {required bool directory,
      required GitUntrackedMode mode,
      required Map<String, int?> palette}) {
    var node = _root;
    GitStatusEntry? ignored;
    if (relative != '.' && relative.isNotEmpty) {
      for (final part in _key(relative).split('/')) {
        final next = node.children?[part];
        if (next == null) {
          if (ignored == null) return null;
          return (code: '', color: ignored.themedMark(false, palette).color);
        }
        node = next;
        if (node.direct?.isIgnored == true) ignored = node.direct;
      }
    }
    final direct = node.direct;
    final visible = mode != GitUntrackedMode.hidden;
    final tracked = node.descendant;
    final added = visible ? node.untracked : null;
    final child = added != null &&
            (tracked == null || added.path.compareTo(tracked.path) < 0)
        ? added
        : tracked;
    final e = direct ?? (directory ? child : null) ?? ignored;
    if (e == null || (e.isUntracked && !visible)) return null;
    final mark = e.themedMark(!e.hasUnstagedChanges, palette);
    return (
      code: e.isIgnored
          ? ''
          : direct == null
              ? '●'
              : mark.letter,
      color: mark.color
    );
  }
}
