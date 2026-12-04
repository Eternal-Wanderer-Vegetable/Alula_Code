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

/// Watches the local workspace and merges duplicate events by path in a
/// bounded time window. Each batch is an invalidation, so consumers read the
/// final disk state instead of replaying individual filesystem operations.
class WorkspaceWatcher {
  WorkspaceWatcher({
    required this.root,
    required this.onChanged,
    this.debounce = const Duration(milliseconds: 600),
  }) : _rootKey = _pathKey(root);

  final String root;
  final void Function(WorkspaceChanges changes) onChanged;
  final Duration debounce;
  final String _rootKey;

  static const _maxBatchPaths = 1024;
  static const _maxLinuxWatches = 16384;

  final _subscriptions = <String, StreamSubscription<FileSystemEvent>>{};
  Map<String, bool> _pending = {};
  Timer? _timer;
  int _generation = 0;
  bool _reportedWatchFailure = false;

  bool get isWatching => _subscriptions.containsKey(_rootKey);

  Future<void> start() async {
    if (isWatching) return;
    final generation = ++_generation;
    _reportedWatchFailure = false;
    final directory = Directory(root).absolute;
    if (Platform.isLinux) {
      // Dart's Linux watcher uses one inotify watch per directory.
      await _watchLinuxTree(directory, generation);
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
      subscription = directory.watch(recursive: recursive).listen(
            (event) {
              if (identical(_subscriptions[key], subscription)) {
                _onEvent(event, generation);
              }
            },
            onError: (Object error) => _reportWatchFailure(error),
            onDone: () {
              if (identical(_subscriptions[key], subscription)) {
                unawaited(_unwatchTree(key));
              }
            },
          );
      return _subscriptions[key] = subscription;
    } on FileSystemException catch (error) {
      _reportWatchFailure(error);
    } on UnsupportedError catch (error) {
      _reportWatchFailure(error);
    }
    return null;
  }

  Future<void> _watchLinuxTree(Directory directory, int generation) async {
    if (generation != _generation) return;
    final key = _pathKey(directory.path);
    if (_subscriptions.containsKey(key)) return;
    if (_subscriptions.length >= _maxLinuxWatches) {
      _reportWatchFailure('Reached the limit of $_maxLinuxWatches directories');
      return;
    }
    final subscription = _listen(directory, generation, recursive: false);
    if (subscription == null) return;
    try {
      await for (final entry in directory.list(followLinks: false)) {
        if (!identical(_subscriptions[key], subscription)) return;
        if (entry is Directory) await _watchLinuxTree(entry, generation);
      }
    } on FileSystemException catch (error) {
      // A branch can disappear while it is being registered.
      if (identical(_subscriptions[key], subscription)) {
        _reportWatchFailure(error);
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

    if (!Platform.isLinux || !structural) return;
    if (event is FileSystemCreateEvent && event.isDirectory) {
      unawaited(_reconcileLinuxDirectory(event.path, generation));
    } else if (event is FileSystemMoveEvent || event is FileSystemDeleteEvent) {
      final key = _pathKey(event.path);
      if (key != _rootKey && _subscriptions.containsKey(key)) {
        unawaited(
            _reconcileLinuxDirectory(event.path, generation, replace: true));
      }
      if (event is FileSystemMoveEvent && event.destination != null) {
        unawaited(_reconcileLinuxDirectory(event.destination!, generation,
            replace: true));
      }
    }
  }

  Future<void> _reconcileLinuxDirectory(
    String path,
    int generation, {
    bool replace = false,
  }) async {
    final key = _pathKey(path);
    if (!p.isWithin(_rootKey, key)) return;
    if (replace && _subscriptions.containsKey(key)) await _unwatchTree(key);
    if (generation != _generation ||
        FileSystemEntity.typeSync(path, followLinks: false) !=
            FileSystemEntityType.directory) {
      return;
    }
    await _watchLinuxTree(Directory(path), generation);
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

  void _reportWatchFailure(Object error) {
    if (_reportedWatchFailure) return;
    _reportedWatchFailure = true;
    developer.log('Workspace watch for $root: $error',
        name: 'WorkspaceWatcher');
  }

  Future<void> stop() async {
    ++_generation;
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    final subscriptions = _subscriptions.values.toList();
    _subscriptions.clear();
    await Future.wait(
        subscriptions.map((subscription) => subscription.cancel()));
  }
}
