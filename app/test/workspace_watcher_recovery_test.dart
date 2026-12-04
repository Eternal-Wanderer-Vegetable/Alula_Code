import 'dart:async';
import 'dart:io';

import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late _WatchBackend backend;
  late WorkspaceWatcher watcher;
  late List<WorkspaceChanges> changes;
  late List<WorkspaceWatchState> states;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('alula-watch-recovery-');
    backend = _WatchBackend();
    changes = [];
    states = [];
    watcher = WorkspaceWatcher(
      root: root.path,
      debounce: const Duration(milliseconds: 10),
      onChanged: changes.add,
      onStatusChanged: (state, _) => states.add(state),
    );
  });

  tearDown(() async {
    await watcher.stop();
    await backend.close();
    await root.delete(recursive: true);
  });

  test('overflow invalidates lost events and reattaches the watcher', () async {
    final changed = p.join(root.path, 'nested', 'lost.txt');
    await backend.run(() async {
      await watcher.start();
      final first = backend.stream(root.path);
      first.addError(const FileSystemException('injected watch overflow'));
      expect(states, [WorkspaceWatchState.recovering]);

      await _until(() => states.last == WorkspaceWatchState.watching);
      expect(first.hasListener, isFalse);
      expect(backend.count(root.path), 2);
      expect(changes.single.affects(changed), isTrue);
      expect(
          changes.single.affects(p.join(root.parent.path, 'outside')), isFalse);

      changes.clear();
      backend
          .stream(root.path)
          .add(FileSystemModifyEvent(changed, false, true));
      await _until(() => changes.isNotEmpty);
      expect(changes.single.affects(changed), isTrue);
      expect(
          changes.single.affects(p.join(root.path, 'unrelated.txt')), isFalse);
    });
  });

  test('closed stream and permission failures recover once access returns',
      () async {
    await backend.run(() async {
      await watcher.start();
      backend.denied = root.path;
      await backend.stream(root.path).close();

      await _until(() => states.last == WorkspaceWatchState.degraded);
      expect(watcher.isWatching, isFalse);
      expect(changes.single.refreshesDirectory(root.path), isTrue);

      backend.denied = null;
      await _until(() => states.last == WorkspaceWatchState.watching);
      expect(watcher.isWatching, isTrue);
      expect(changes, hasLength(2));
      expect(states, [
        WorkspaceWatchState.recovering,
        WorkspaceWatchState.degraded,
        WorkspaceWatchState.watching,
      ]);
    });
  });

  test('recursive watch rejection falls back to real directory traversal',
      () async {
    final nested = Directory(p.join(root.path, 'nested', 'deep'))
      ..createSync(recursive: true);
    backend.rejectRecursive = true;
    await backend.run(() async {
      await watcher.start();
      if (!Platform.isLinux) {
        await _until(() => states.last == WorkspaceWatchState.perDirectory);
        expect(
            changes.single.affects(p.join(nested.path, 'missed.txt')), isTrue);
      }
      expect(backend.stream(nested.path).hasListener, isTrue);
      changes.clear();
      final changed = p.join(nested.path, 'changed.txt');
      backend
          .stream(nested.path)
          .add(FileSystemModifyEvent(changed, false, true));
      await _until(() => changes.isNotEmpty);
      expect(changes.single.affects(changed), isTrue);
      expect(changes.single.affects(p.join(root.path, 'outside.txt')), isFalse);
    });
  });

  test('a failed directory watch only re-scans and reattaches that subtree',
      () async {
    backend.rejectRecursive = true;
    final affected = Directory(p.join(root.path, 'child'))..createSync();
    final peer = Directory(p.join(root.path, 'child-peer'))..createSync();
    await backend.run(() async {
      await watcher.start();
      if (!Platform.isLinux) {
        await _until(() => states.last == WorkspaceWatchState.perDirectory);
      }
      changes.clear();
      final peerStream = backend.stream(peer.path);
      await backend.stream(affected.path).close();
      await _until(
          () => backend.count(affected.path) == 2 && changes.isNotEmpty);
      expect(backend.count(root.path), 1);
      expect(identical(backend.stream(peer.path), peerStream), isTrue);
      expect(peerStream.hasListener, isTrue);
      expect(changes.single.affects(p.join(affected.path, 'lost.txt')), isTrue);
      expect(changes.single.refreshesDirectory(peer.path), isFalse);
      expect(changes.single.affects(p.join(peer.path, 'quiet.txt')), isFalse);
    });
  });

  test('stop cancels a scheduled re-scan and suppresses old callbacks',
      () async {
    await backend.run(() async {
      await watcher.start();
      final first = backend.stream(root.path);
      first.add(FileSystemCreateEvent(p.join(root.path, 'pending.txt'), false));
      first.addError(const FileSystemException('injected watch overflow'));
      expect(states, [WorkspaceWatchState.recovering]);
      await watcher.stop();
      expect(first.hasListener, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(backend.count(root.path), 1);
      expect(changes, isEmpty);
      expect(states, [WorkspaceWatchState.recovering]);
    });
  });

  test('stop waits for teardown during reattachment and prevents the rescan',
      () async {
    final cancelStarted = Completer<void>();
    final finishCancellation = Completer<void>();
    backend.cancelPath = root.path;
    backend.onCancel = () {
      cancelStarted.complete();
      return finishCancellation.future;
    };
    try {
      await backend.run(() async {
        await watcher.start();
        backend.stream(root.path).addError(const FileSystemException('lost'));
        await cancelStarted.future.timeout(const Duration(seconds: 5));
        final stopped = watcher.stop();
        finishCancellation.complete();
        await stopped;
        expect(backend.count(root.path), 1);
        expect(changes, isEmpty);
        expect(states, [WorkspaceWatchState.recovering]);
      });
    } finally {
      if (!finishCancellation.isCompleted) finishCancellation.complete();
    }
  });
}

Future<void> _until(bool Function() condition) async {
  final elapsed = Stopwatch()..start();
  while (!condition() && elapsed.elapsed < const Duration(seconds: 8)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(condition(), isTrue);
}

class _WatchBackend {
  final _streams = <String, List<StreamController<FileSystemEvent>>>{};
  bool rejectRecursive = false;
  String? denied;
  String? cancelPath;
  Future<void> Function()? onCancel;

  Future<void> run(Future<void> Function() body) => IOOverrides.runZoned(
        body,
        fsWatch: (path, _, recursive) {
          if (rejectRecursive && recursive) {
            throw UnsupportedError('recursive watch unavailable');
          }
          if (path == denied) {
            throw FileSystemException(
                'permission denied', path, const OSError('denied', 13));
          }
          final controller =
              StreamController<FileSystemEvent>(
                sync: true, onCancel: path == cancelPath ? onCancel : null);
          (_streams[path] ??= []).add(controller);
          return controller.stream;
        },
      );

  StreamController<FileSystemEvent> stream(String path) => _streams[path]!.last;
  int count(String path) => _streams[path]?.length ?? 0;

  Future<void> close() => Future.wait([
        for (final generation in _streams.values)
          for (final stream in generation) stream.close(),
      ]);
}
