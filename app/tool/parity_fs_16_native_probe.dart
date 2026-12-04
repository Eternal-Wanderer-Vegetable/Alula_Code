import 'dart:io';
import 'dart:isolate';

import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:path/path.dart' as p;

Future<void> main() async {
  if (!Platform.isLinux && !Platform.isWindows) {
    throw UnsupportedError('This probe exercises Windows and Linux watchers');
  }
  final root = Directory.systemTemp.createTempSync('alula-fs-16-');
  final branch = Directory(p.join(root.path, 'branch'))..createSync();
  final lost = File(p.join(branch.path, 'missed.txt'));
  final states = <WorkspaceWatchState>[];
  final invalidations = <WorkspaceChanges>[];
  final watcher = WorkspaceWatcher(
    root: root.path,
    onChanged: invalidations.add,
    onStatusChanged: (state, cause) {
      states.add(state);
      stdout.writeln('$state ${cause ?? ''}');
    },
  );

  Future<void> waitFor(bool Function() predicate, String message) async {
    final elapsed = Stopwatch()..start();
    while (!predicate() && elapsed.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    if (!predicate()) throw StateError(message);
  }

  void chmod(String mode) {
    final result = Process.runSync('chmod', [mode, branch.path]);
    if (result.exitCode != 0) throw StateError('${result.stderr}');
  }

  try {
    if (Platform.isLinux) {
      chmod('000');
      await watcher.start();
      await waitFor(() => states.contains(WorkspaceWatchState.degraded),
          'Run as a regular user so chmod can reproduce permission denied.');
      chmod('700');
      lost.writeAsStringSync('created during recovery');
    } else {
      await watcher.start();
      final ready = File(p.join(branch.path, 'ready.txt'))
        ..writeAsStringSync('1');
      await waitFor(
          () => invalidations.any((change) => change.affects(ready.path)),
          'Initial watcher did not deliver events.');
      invalidations.clear();
      final path = branch.path;
      final missedPath = lost.path;
      final burst = Isolate.run(() {
        for (var index = 0; index < 12000; index++) {
          File(p.join(path, '${index}_${'x' * 100}.txt'))
              .writeAsStringSync('1');
        }
        File(missedPath).writeAsStringSync('created during overflow');
      });
      // The writer runs independently while the watcher isolate cannot read
      // ReadDirectoryChangesW completions. Run outside the default test suite.
      sleep(const Duration(milliseconds: 2800));
      await burst;
    }

    await waitFor(() => states.contains(WorkspaceWatchState.watching),
        'The watcher did not recover.');
    if (!invalidations.any((change) =>
        change.refreshesDirectory(branch.path) && change.affects(lost.path))) {
      throw StateError('Recovery did not invalidate the missed subtree.');
    }

    invalidations.clear();
    final next = File(p.join(branch.path, 'next.txt'))..writeAsStringSync('1');
    await waitFor(
        () => invalidations.any((change) => change.affects(next.path)),
        'Reattached watcher did not deliver events.');
    await watcher.stop();
    invalidations.clear();
    next.writeAsStringSync('after stop');
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (invalidations.isNotEmpty) {
      throw StateError('Events arrived after stop.');
    }
    stdout.writeln('PASS ${Platform.operatingSystem} native recovery');
  } finally {
    if (Platform.isLinux) chmod('700');
    await watcher.stop();
    root.deleteSync(recursive: true);
  }
}
