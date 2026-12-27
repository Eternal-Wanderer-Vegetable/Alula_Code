import 'dart:async';

import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart' show GitRunFailure;
import '../workspace/local_file_uri.dart';
import '../workspace/workspace_watcher.dart';
import 'git_cli.dart';
import 'git_decorations.dart';

class GitStatusSnapshot {
  GitStatusSnapshot(this.root, this.version, GitStatusData data)
      : workspace = data.metadata.length >= 2 &&
                p.basename(data.metadata[1]) == '.git' &&
                p.equals(p.dirname(data.metadata.first),
                    p.join(data.metadata[1], 'worktrees'))
            ? p.dirname(data.metadata[1])
            : null,
        tracking = data.tracking,
        statusLimit = data.statusLimit,
        didHitLimit = data.didHitLimit,
        branch = data.branch,
        head = data.head,
        entries = List.unmodifiable(data.entries.where((e) => !e.isIgnored)),
        decorations = GitDecorationIndex(data.entries);

  final String root;
  final int version;
  // Only linked worktrees have a distinct common .git directory.
  final String? workspace;
  final GitBranchStatus tracking;
  final int statusLimit;
  final bool didHitLimit;
  late final bool staged = entries.any((e) => e.hasStagedChanges);
  late final bool unstaged = entries.any((e) => e.hasUnstagedChanges);
  late final bool untracked = entries.any((e) => e.isUntracked);
  late final bool conflicts = entries.any((e) => e.isConflict);
  final String branch;
  final String? head;
  final List<GitStatusEntry> entries;
  final GitDecorationIndex decorations;
}

typedef GitStatusRead = Future<GitStatusData> Function(
    String root, void Function(void Function()) bindCancel);

class _Repository {
  int version = 0;
  // Keep suppression independent of the window's snapshot cache budget.
  bool didHitLimit = false;
  GitStatusSnapshot? snapshot;
  void Function()? cancel;
  final watches = <String, WorkspaceWatcher>{};
  List<String> metadata = const [];

  void interrupt() {
    cancel?.call();
    cancel = null;
  }

  void stop() {
    interrupt();
    for (final watcher in watches.values) {
      unawaited(watcher.stop());
    }
    watches.clear();
  }
}

/// One owner per window. Discovery bounds the set to 64 roots. Automatic
/// reads are serialized; an explicit request supersedes only its own root.
class GitStatusStore {
  GitStatusStore({
    required this.read,
    required this.onChanged,
    required this.onError,
    required this.onDiscover,
    this.delay = const Duration(milliseconds: 400),
  });

  final GitStatusRead read;
  final void Function(GitStatusSnapshot) onChanged;
  final void Function(String, Object) onError;
  final Future<void> Function() onDiscover;
  final Duration delay;
  final _roots = <String, _Repository>{};
  // True means only filesystem events requested this read. An explicit
  // settings change or completed write always takes precedence.
  final _pending = <String, bool>{};
  final _submoduleParents = <String, String>{};
  final _moduleIndexes = <String>{};
  List<String> _workspace = const [];
  Timer? _timer;
  bool _discover = false;
  bool _automatic = true;
  bool _detectWorktrees = false;
  bool _detectSubmodules = false;
  bool _draining = false;
  bool _paused = false;
  void Function()? _cancelBackground;
  int get repositoryCount => _roots.length;

  GitStatusSnapshot? operator [](String? root) => _roots[root]?.snapshot;
  bool get automatic => _automatic;
  int get watcherCount =>
      _roots.values.fold(0, (count, slot) => count + slot.watches.length);
  int get pendingCount => _pending.length;

  void configure(bool enabled, List<String> workspace,
      {bool detectWorktrees = false, bool detectSubmodules = false}) {
    _detectWorktrees = detectWorktrees;
    _detectSubmodules = detectSubmodules;
    final resume = enabled && !_automatic;
    _workspace = workspace;
    _automatic = enabled;
    if (!enabled) {
      _clearQueue();
      _cancelBackground?.call();
    }
    _roots.forEach(_syncWatches);
    if (resume) invalidateAll();
  }

  void reconcile(Iterable<String> open,
      {Map<String, List<String>> submodulePaths = const {}}) {
    final keep = open.take(64).toSet();
    // Keep edges for open roots only. A strict descendant cannot introduce
    // a cycle, and a declared but uninitialized module owns no watches.
    _submoduleParents.clear();
    _moduleIndexes.clear();
    for (final parent in keep) {
      final children = submodulePaths[parent];
      if (children == null) continue;
      _moduleIndexes.add(parent);
      for (final child in children) {
        if (keep.contains(child) && p.isWithin(parent, child)) {
          _submoduleParents[child] = parent;
        }
      }
    }
    for (final root in _roots.keys.where((r) => !keep.contains(r)).toList()) {
      _pending.remove(root);
      _roots.remove(root)!.stop();
    }
    for (final root in keep) {
      if (_roots.containsKey(root)) continue;
      final slot = _roots[root] = _Repository();
      _syncWatches(root, slot);
      invalidate(root);
    }
  }

  // WorkspaceWatcher already watches ordinary .git directories recursively.
  // Subscribe separately only for an external root or linked worktree.
  void _syncWatches(String root, _Repository slot) {
    bool covered(String path) => _workspace
        .any((folder) => p.equals(folder, path) || p.isWithin(folder, path));
    final required = <String, bool>{
      if (_automatic && !covered(root)) root: true,
      if (_automatic)
        for (final path in slot.metadata) path: p.basename(path) == 'refs',
    };
    for (final path in slot.watches.keys.toList()) {
      if (!required.containsKey(path)) {
        unawaited(slot.watches.remove(path)!.stop());
      }
    }
    required.forEach((path, recursive) {
      if (slot.watches.containsKey(path)) return;
      late final WorkspaceWatcher watcher;
      watcher = WorkspaceWatcher(
        root: path,
        recursive: recursive,
        onChanged: (changes) {
          if (!identical(_roots[root], slot) ||
              !identical(slot.watches[path], watcher)) {
            return;
          }
          if (path == root) {
            changed(changes);
          } else if (changes.paths
              .any((key) => _metadataChange(key, localFilePathKey(path)))) {
            if (_detectSubmodules && _moduleIndexes.contains(root) &&
                slot.metadata.firstOrNull == path &&
                changes.affects(p.join(path, 'index'))) {
              _discover = true;
            }
            _enqueue(root, fromWatcher: true);
          }
        },
      );
      slot.watches[path] = watcher;
      unawaited(watcher.start());
    });
  }

  static bool _metadataChange(String key, String base) {
    if (key == base) return true;
    if (key.endsWith('.lock') || key.contains('/.watchman-cookie-')) {
      return false;
    }
    final name = key.substring(base.length + 1);
    return p.basename(base) == 'refs' ||
        name.startsWith('refs/') ||
        const {
          'index',
          'head',
          'packed-refs',
          'config',
          'merge_head',
          'merge_msg',
          'squash_msg',
          'cherry_pick_head',
          'rebase_head',
          'rebase-merge',
          'rebase-apply',
          'revert_head',
          'fetch_head',
          'orig_head',
          'commondir'
        }.contains(name.toLowerCase());
  }

  void changed(WorkspaceChanges changes) {
    if (!_automatic) return;
    for (final key in changes.paths) {
      if (key.endsWith('/.git') && changes.structural(key)) {
        _discover = true;
        _arm();
      }
      for (final root in _roots.keys) {
        final base = localFilePathKey(root);
        if (changes.structural(key) &&
            (key == base || base.startsWith('$key/'))) {
          _discover = true;
          _arm();
          continue;
        }
        if (!key.startsWith('$base/')) continue;
        final git = '$base/.git';
        // Re-read declarations even when an editor modified the same inode.
        // Staging/removing only the gitlink can change the mapping as well.
        if (_detectSubmodules &&
            (key == '$base/.gitmodules' ||
                (key == '$git/index' && _moduleIndexes.contains(root)) ||
                (key == git && _submoduleParents.containsKey(root)))) {
          _discover = true;
          _arm();
        }
        if (key == git || key.contains('/.watchman-cookie-')) continue;
        if (_detectWorktrees && key.startsWith('$git/worktrees/')) {
          // A registered tree is added, moved or removed. Ignore unrelated
          // per-worktree index locks, logs and HEAD writes.
          final relative = key.substring('$git/worktrees/'.length);
          if (relative.endsWith('/gitdir') ||
              (!relative.contains('/') && changes.structural(key))) {
            _discover = true;
            _arm();
          }
        }
        if (!key.startsWith('$git/') || _metadataChange(key, git)) {
          _enqueue(root, fromWatcher: true);
        }
      }
    }
  }

  void invalidateAll() {
    for (final root in _roots.keys) {
      invalidate(root);
    }
  }

  void invalidate(String root) => _enqueue(root, fromWatcher: false);

  void _enqueue(String root, {required bool fromWatcher}) {
    if (!_automatic || !_roots.containsKey(root)) return;
    // Submodule HEAD and index updates may occur entirely under an external
    // gitdir. Each ancestor still reports its own gitlink via Git status.
    for (String? path = root; path != null; path = _submoduleParents[path]) {
      final slot = _roots[path];
      // A manual refresh may lift the limit. Keep events arriving during
      // that read until its result determines whether to suppress them.
      if (slot == null || fromWatcher && slot.didHitLimit && slot.cancel == null) {
        continue;
      }
      _pending[path] = fromWatcher && (_pending[path] ?? true);
    }
    _arm();
  }

  // Pause event draining while discovery or explicit selection changes
  // the ownership map. Events that arrive during a read get one later pass.
  void pause(String? superseded) {
    _paused = true;
    _roots[superseded]?.interrupt();
    _cancelBackground?.call();
    _timer?.cancel();
    _timer = null;
  }

  void resume() {
    _paused = false;
    _arm();
  }

  void _arm() {
    if (_paused ||
        _draining ||
        !_automatic ||
        (!_discover && _pending.isEmpty)) {
      return;
    }
    _timer ??= Timer(delay, _drain);
  }

  Future<void> _drain() async {
    _timer = null;
    _draining = true;
    try {
      if (_discover) {
        _discover = false;
        await onDiscover();
        return;
      }
      for (final root in _pending.keys.toList()) {
        if (_paused || !_automatic) break;
        if (!_pending.containsKey(root) || _roots[root]?.cancel != null) {
          continue;
        }

        try {
          final result = await refresh(root, background: true);
          if (result != null) onChanged(result);
        } catch (error) {
          onError(root, error);
        } finally {
          _cancelBackground = null;
        }
      }
    } finally {
      _draining = false;
      _arm();
    }
  }

  // A caller reconciling a completed write may opt into one more read if
  // the process was unavailable. Keep the same ticket so a newer refresh,
  // cancellation or repository removal can still retire both attempts.
  Future<GitStatusSnapshot?> refresh(String root,
      {bool background = false, bool Function()? retryUnavailable}) async {
    final slot = _roots[root];
    if (slot == null) return null;
    _pending.remove(root);
    slot.interrupt();
    final version = ++slot.version;
    void Function()? cancel;
    void interrupt() {
      cancel?.call();
    }

    slot.cancel = interrupt;
    bool current() =>
        identical(_roots[root], slot) &&
        slot.version == version &&
        slot.cancel == interrupt;
    if (background) {
      _cancelBackground = () {
        if (current()) {
          slot.interrupt();
          invalidate(root);
        }
      };
    }
    try {
      GitStatusData data;
      try {
        data = await read(root, (stop) => cancel = stop);
      } on GitRunFailure catch (error) {
        if (error.status != 'unavailable' || retryUnavailable == null) {
          rethrow;
        }
        if (!current()) return null;
        cancel = null;
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (!current() || !retryUnavailable()) return null;
        data = await read(root, (stop) => cancel = stop);
      }
      if (!current()) return null;
      slot.metadata = data.metadata;
      _syncWatches(root, slot);
      final result = GitStatusSnapshot(root, version, data);
      slot.didHitLimit = result.didHitLimit;
      // Only the display limit can trim rows. Evict whole snapshots when
      // caching, and still publish an oversized active result to the caller.
      slot.snapshot = null;
      const capacity = 50000;
      if (result.entries.length > capacity) return result;
      var remaining = capacity - result.entries.length;
      for (final other in _roots.values) {
        final size = other.snapshot?.entries.length ?? 0;
        if (size > remaining) {
          other.snapshot = null;
        } else {
          remaining -= size;
        }
      }
      slot.snapshot = result;
      return result;
    } catch (_) {
      if (current()) rethrow;
      return null;
    } finally {
      if (current()) {
        if (slot.didHitLimit && _pending[root] == true) _pending.remove(root);
        slot.cancel = null;
      }
    }
  }

  void _clearQueue() {
    _pending.clear();
    _timer?.cancel();
    _timer = null;
    _discover = false;
  }

  void clear() {
    _clearQueue();
    _submoduleParents.clear();
    _moduleIndexes.clear();
    _paused = false;
    for (final slot in _roots.values) {
      slot.stop();
    }
    _roots.clear();
  }
}
