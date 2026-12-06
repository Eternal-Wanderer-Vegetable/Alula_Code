// WorkspaceWatcher 单测：真实文件系统事件、防抖收敛、stop 后不再回调。
import 'dart:io';

import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('alula_watch_test');
  });

  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  test('多次写入防抖收敛为单次回调', () async {
    var calls = 0;
    final w = WorkspaceWatcher(
        root: dir.path,
        debounce: const Duration(milliseconds: 150),
        onChanged: (_) => calls++);
    await w.start();

    File('${dir.path}${Platform.pathSeparator}a.txt').writeAsStringSync('1');
    File('${dir.path}${Platform.pathSeparator}b.txt').writeAsStringSync('2');
    File('${dir.path}${Platform.pathSeparator}c.txt').writeAsStringSync('3');
    await Future<void>.delayed(const Duration(milliseconds: 600));

    expect(calls, 1, reason: '防抖窗口内的多次事件只触发一次回调');
    await w.stop();
  });

  test('stop 后外部变更不再触发', () async {
    var calls = 0;
    final w = WorkspaceWatcher(
        root: dir.path,
        debounce: const Duration(milliseconds: 100),
        onChanged: (_) => calls++);
    await w.start();
    await w.stop();

    File('${dir.path}${Platform.pathSeparator}x.txt').writeAsStringSync('x');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(calls, 0, reason: 'stop 后不再回调');
  });

  test('awaited stop releases the watched workspace for directory cleanup',
      () async {
    final workspace = Directory('${dir.path}${Platform.pathSeparator}workspace')
      ..createSync();
    final watcher = WorkspaceWatcher(
      root: workspace.path,
      onChanged: (_) {},
    );
    await watcher.start();
    await watcher.stop();

    await workspace.delete(recursive: true);
    expect(workspace.existsSync(), isFalse);
  });

  test('stop 会取消已排队的防抖回调', () async {
    var calls = 0;
    final w = WorkspaceWatcher(
        root: dir.path,
        debounce: const Duration(milliseconds: 150),
        onChanged: (_) => calls++);
    await w.start();

    File('${dir.path}${Platform.pathSeparator}pending.txt')
        .writeAsStringSync('x');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await w.stop();
    await Future<void>.delayed(const Duration(milliseconds: 250));

    expect(calls, 0, reason: 'detach 时取消尚未到期的事件回调');
    expect(w.isWatching, isFalse);
  });

  test('反复 start/stop 后仍只有一个活动订阅', () async {
    var calls = 0;
    final w = WorkspaceWatcher(
        root: dir.path,
        debounce: const Duration(milliseconds: 100),
        onChanged: (_) => calls++);

    await w.start();
    await w.stop();
    await w.start();
    await w.start();
    File('${dir.path}${Platform.pathSeparator}restart.txt')
        .writeAsStringSync('x');
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(calls, 1, reason: '重复 attach 不应重复订阅同一工作区');
    await w.stop();
  });

  test('子目录事件也触发（递归）', () async {
    var calls = 0;
    final w = WorkspaceWatcher(
        root: dir.path,
        debounce: const Duration(milliseconds: 100),
        onChanged: (_) => calls++);
    await w.start();

    final sub = Directory('${dir.path}${Platform.pathSeparator}sub')
      ..createSync();
    File('${sub.path}${Platform.pathSeparator}f.txt').writeAsStringSync('x');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(calls, greaterThanOrEqualTo(1), reason: '递归监视应捕获子目录事件');
    await w.stop();
  });

  test('existing and newly moved nested directories report change paths',
      () async {
    final nested = Directory(p.join(dir.path, 'nested', 'deep'))
      ..createSync(recursive: true);
    final original = File(p.join(nested.path, 'original.txt'))
      ..writeAsStringSync('original');
    // Native watch startup can deliver the root's earlier creation as a
    // subtree invalidation. Check the workspace boundary here. The injected
    // watch stream in parity_fs_15_test covers precision between branches.
    final outside = p.join(
        dir.parent.path, '${p.basename(dir.path)}-peer', 'unrelated.txt');
    final batches = <WorkspaceChanges>[];
    final watcher = WorkspaceWatcher(
      root: dir.path,
      debounce: const Duration(milliseconds: 80),
      onChanged: batches.add,
    );
    addTearDown(watcher.stop);
    await watcher.start();

    Future<void> expectChanged(List<String> paths) async {
      bool seen() =>
          paths.every((path) => batches.any((batch) => batch.affects(path)));
      for (var attempt = 0; attempt < 100 && !seen(); attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      expect(seen(), isTrue, reason: paths.join(', '));
      expect(batches.any((batch) => batch.affects(outside)), isFalse);
      batches.clear();
    }

    original.writeAsStringSync('updated');
    await expectChanged([original.path]);
    final branch = Directory(p.join(nested.path, 'new', 'leaf'))
      ..createSync(recursive: true);
    final added = File(p.join(branch.path, 'added.txt'))
      ..writeAsStringSync('0');
    for (var edit = 1; edit < 30; edit++) {
      added.writeAsStringSync('$edit');
    }
    await expectChanged([added.path]);
    expect(added.readAsStringSync(), '29');

    final moved = nested.parent.renameSync(p.join(dir.path, 'moved'));
    final movedFile = File(p.join(moved.path, 'deep', 'original.txt'));
    await expectChanged([original.path, movedFile.path]);
    expect(movedFile.readAsStringSync(), 'updated');
    // A separate write to a previously existing leaf verifies the subscription
    // was installed again at the new path, beyond the move's initial batch.
    movedFile.writeAsStringSync('updated after move');
    await expectChanged([movedFile.path]);
    moved.deleteSync(recursive: true);
    await expectChanged([movedFile.path]);
    expect(moved.existsSync(), isFalse);
  });
}
