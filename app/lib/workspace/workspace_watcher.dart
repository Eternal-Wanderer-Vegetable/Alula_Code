library;

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:path/path.dart' as p;

import 'local_file_uri.dart';

String _pathKey(String path) {
  final key = localFilePathKey(File(path).absolute.path);
  return !Platform.isWindows && key != '/'
      ? key.replaceFirst(RegExp(r'/+$'), '')
      : key;
}

String _parentKey(String key) => Platform.isWindows
    ? p.windows.dirname(key).replaceAll('\\', '/')
    : p.dirname(key);

/// Paths whose current disk state needs to be read. A structural change can
/// invalidate an entire subtree even when the OS only reports its parent.
class WorkspaceChanges {
  WorkspaceChanges._(this._paths)
      : _parents = _paths.keys.map(_parentKey).toSet();

  final Map<String, bool> _paths;
  final Set<String> _parents;

  bool affects(String path) => _affectsKey(_pathKey(path));

  bool refreshesDirectory(String path) {
    final key = _pathKey(path);
    return _parents.contains(key) || _affectsKey(key);
  }

  bool _affectsKey(String key) {
    if (_paths.containsKey(key)) return true;
    for (var parent = _parentKey(key);
        parent != key;
        parent = _parentKey(key)) {
      if (_paths[parent] == true) return true;
      key = parent;
    }
    return false;
  }
}

enum WorkspaceWatchState { watching, recovering, degraded, perDirectory }

/// Watches the local workspace and merges duplicate events by path in a
/// bounded time window. Each batch is an invalidation, so consumers read the
/// final disk state instead of replaying individual filesystem operations.
class WorkspaceWatcher {
  WorkspaceWatcher({
    required this.root,
    required this.onChanged,
    this.onStatusChanged,
    this.debounce = const Duration(milliseconds: 600),
  }) : _rootKey = _pathKey(root);

  final String root;
  final void Function(WorkspaceChanges changes) onChanged;
  final void Function(WorkspaceWatchState state, Object? cause)?
      onStatusChanged;
  final Duration debounce;
  final String _rootKey;

  static const _maxBatchPaths = 1024;
  static const _maxDirectoryWatches = 16384;
  static const _initialRetryDelay = Duration(milliseconds: 800);
  static const _maxRetryDelay = Duration(seconds: 30);

  final _subscriptions = <String, StreamSubscription<FileSystemEvent>>{};
  final _failed = <String, Directory>{};
  final _tasks = <Future<void>>{};
  Map<String, bool> _pending = {};
  Timer? _timer;
  Timer? _retry;
  Duration _retryDelay = _initialRetryDelay;
  WorkspaceWatchState _state = WorkspaceWatchState.watching;
  Future<void>? _stopping;
  int _generation = 0;
  bool _started = false;
  bool _recovering = false;
  bool _recursiveUnsupported = false;

  bool get isWatching =>
      _subscriptions.containsKey(_rootKey) && !_failed.containsKey(_rootKey);

  bool get _usesDirectoryWatches => Platform.isLinux || _recursiveUnsupported;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    final generation = ++_generation;
    await _stopping;
    if (generation != _generation) return;
    await _track(_watch(Directory(root).absolute, generation));
  }

  Future<void> _track(Future<void> task) async {
    _tasks.add(task);
    try {
      await task;
    } finally {
      _tasks.remove(task);
    }
  }

  Future<void> _watch(Directory directory, int generation) async {
    if (_usesDirectoryWatches) {
      await _watchDirectoryTree(directory, generation);
    } else {
      _listen(directory, generation, recursive: true);
    }
  }

  StreamSubscription<FileSystemEvent>? _listen(
    Directory directory,
    int generation, {
    required bool recursive,
  }) {
    final key = _pathKey(directory.path);
    try {
      late final StreamSubscription<FileSystemEvent> subscription;
      bool isCurrent() =>
          generation == _generation &&
          identical(_subscriptions[key], subscription);
      subscription = directory.watch(recursive: recursive).listen(
        (event) {
          if (isCurrent() && !_failed.containsKey(key)) {
            _onEvent(event, generation);
          }
        },
        onError: (Object error) {
          if (isCurrent()) {
            _reportWatchFailure(directory, error, recursive: recursive);
          }
        },
        onDone: () {
          if (isCurrent()) {
            _reportWatchFailure(directory, 'Watch subscription closed');
          }
        },
      );
      return _subscriptions[key] = subscription;
    } on FileSystemException catch (error) {
      // A subdirectory may disappear between its parent's listing and watch
      // registration. The parent watch will detect a subsequent recreation.
      final code = error.osError?.errorCode;
      if (key != _rootKey && (code == 2 || (Platform.isWindows && code == 3))) {
        return null;
      }
      _reportWatchFailure(directory, error, recursive: recursive);
    } on UnsupportedError catch (error) {
      _reportWatchFailure(directory, error, recursive: recursive);
    }
    return null;
  }

  Future<void> _watchDirectoryTree(Directory directory, int generation) async {
    if (generation != _generation) return;
    final key = _pathKey(directory.path);
    if (_subscriptions.containsKey(key)) return;
    if (_subscriptions.length >= _maxDirectoryWatches) {
      _reportWatchFailure(
          directory, 'Reached the limit of $_maxDirectoryWatches directories');
      return;
    }
    final subscription = _listen(directory, generation, recursive: false);
    if (subscription == null) return;
    try {
      await for (final entry in directory.list(followLinks: false)) {
        if (!identical(_subscriptions[key], subscription) ||
            _failed.containsKey(key)) {
          return;
        }
        if (entry is Directory) await _watchDirectoryTree(entry, generation);
      }
    } on FileSystemException catch (error) {
      // A branch can disappear while it is being registered.
      if (identical(_subscriptions[key], subscription)) {
        _reportWatchFailure(directory, error);
      }
    }
  }

  void _onEvent(FileSystemEvent event, int generation) {
    if (generation != _generation) return;
    final structural = event is! FileSystemModifyEvent;
    _record(event.path,
        subtree: structural || (Platform.isMacOS && event.isDirectory));

    if (event is FileSystemMoveEvent && event.destination != null) {
      _record(event.destination!, subtree: true);
    }

    if (!_usesDirectoryWatches || !structural) return;
    if (event is FileSystemCreateEvent && event.isDirectory) {
      unawaited(_track(_reconcileDirectory(event.path, generation)));
    } else if (event is FileSystemMoveEvent || event is FileSystemDeleteEvent) {
      final key = _pathKey(event.path);
      if (key != _rootKey &&
          (_subscriptions.containsKey(key) || _failed.containsKey(key))) {
        unawaited(
            _track(_reconcileDirectory(event.path, generation, replace: true)));
      }
      if (event is FileSystemMoveEvent && event.destination != null) {
        unawaited(_track(_reconcileDirectory(event.destination!, generation,
            replace: true)));
      }
    }
  }

  Future<void> _reconcileDirectory(
    String path,
    int generation, {
    bool replace = false,
  }) async {
    final key = _pathKey(path);
    if (!p.isWithin(_rootKey, key)) return;
    if (replace && _subscriptions.containsKey(key)) await _unwatchTree(key);
    if (generation != _generation) return;
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.directory) {
      // Normal removals need no retry if the parent is still being watched.
      if (replace && _subscriptions.containsKey(_parentKey(key))) {
        _forgetFailures(key);
      }
      return;
    }
    // A failed branch stays queued until its scoped recovery runs. Replacing
    // it here could leave that recovery cancelling a newly installed watch.
    if (_failed.containsKey(key)) return;
    await _watchDirectoryTree(Directory(path), generation);
    if (generation == _generation && _subscriptions.containsKey(key)) {
      // Cover writes that landed before watches on newly discovered descendants
      // were ready, even if the original event batch has already gone out.
      _record(path, subtree: true);
    }
  }

  Future<void> _unwatchTree(String key) async {
    final directories = _subscriptions.keys
        .where((candidate) => candidate == key || p.isWithin(key, candidate))
        .toList();
    await Future.wait(
        directories.map((dir) => _subscriptions.remove(dir)!.cancel()));
  }

  void _record(String path, {required bool subtree}) {
    final key = _pathKey(path);
    if (key != _rootKey && !p.isWithin(_rootKey, key)) return;
    _pending[key] = subtree || _pending[key] == true;
    if (_pending.length >= _maxBatchPaths) {
      _flush();
    } else {
      // Keep the deadline from the first event, even during continuous writes.
      _timer ??= Timer(debounce, _flush);
    }
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (_pending.isEmpty) return;
    final changes = WorkspaceChanges._(_pending);
    _pending = {};
    onChanged(changes);
  }

  void _reportWatchFailure(Directory directory, Object error,
      {bool recursive = false}) {
    if (recursive) {
      final code =
          error is FileSystemException ? error.osError?.errorCode : null;
      _recursiveUnsupported = error is UnsupportedError ||
          (Platform.isWindows && (code == 1 || code == 50 || code == 120)) ||
          (Platform.isMacOS && (code == 45 || code == 102));
    }
    final key = _pathKey(directory.path);
    if (key == _rootKey ||
        (_failed.length >= _maxBatchPaths && !_failed.containsKey(key))) {
      // If the affected paths no longer fit in one batch, invalidate the root.
      _failed.clear();
      _failed[_rootKey] = Directory(root).absolute;
    } else if (!_failed.containsKey(_rootKey)) {
      _failed[key] = directory;
    }
    if (_state != WorkspaceWatchState.recovering &&
        _state != WorkspaceWatchState.degraded) {
      developer.log('Workspace watch at ${directory.path}: $error',
          name: 'WorkspaceWatcher');
      _setWatchState(WorkspaceWatchState.recovering, error);
    }
    _scheduleRecovery();
  }

  void _forgetFailures(String key) => _failed.removeWhere(
      (candidate, _) => candidate == key || p.isWithin(key, candidate));

  void _scheduleRecovery() {
    if (_recovering || _failed.isEmpty || _retry != null) return;
    final generation = _generation;
    _retry = Timer(_retryDelay, () {
      _retry = null;
      unawaited(_track(_recover(generation)));
    });
  }

  Future<void> _recover(int generation) async {
    _recovering = true;
    final paths = _failed.keys.toList();
    var rescanned = false;
    try {
      for (final key in paths) {
        final directory = _failed[key];
        if (directory == null) continue;
        _forgetFailures(key);
        await _unwatchTree(key);
        if (generation != _generation) return;
        await _watch(directory, generation);
        if (generation != _generation) return;
        // Subscribe first, then read back: writes between the lost event and
        // reattachment are picked up by this subtree invalidation.
        _record(directory.path, subtree: true);
        rescanned = true;
      }
      if (rescanned) _flush();
    } finally {
      if (generation == _generation) {
        _recovering = false;
        if (_failed.isEmpty) {
          _retryDelay = _initialRetryDelay;
          _setWatchState(_recursiveUnsupported
              ? WorkspaceWatchState.perDirectory
              : WorkspaceWatchState.watching);
        } else {
          _retryDelay = Duration(
              milliseconds: (_retryDelay.inMilliseconds * 2)
                  .clamp(0, _maxRetryDelay.inMilliseconds));
          _setWatchState(WorkspaceWatchState.degraded);
          _scheduleRecovery();
        }
      }
    }
  }

  void _setWatchState(WorkspaceWatchState state, [Object? cause]) {
    if (_state == state) return;
    _state = state;
    onStatusChanged?.call(state, cause);
  }

  Future<void> stop() {
    ++_generation;
    _started = false;
    _recovering = false;
    _recursiveUnsupported = false;
    _state = WorkspaceWatchState.watching;
    _retry?.cancel();
    _retry = null;
    _retryDelay = _initialRetryDelay;
    _failed.clear();
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    final subscriptions = _subscriptions.values.toList();
    _subscriptions.clear();
    final stopping = _stopping;
    return _stopping = Future.wait<void>([
      if (stopping != null) stopping,
      ...subscriptions.map((subscription) => subscription.cancel()),
      ..._tasks,
    ]).then((_) {});
  }
}
