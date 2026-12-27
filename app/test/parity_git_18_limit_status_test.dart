import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root;
  late GitCli cli;
  late AlulaGitRunner commands;
  File file(String name) => File(p.join(root, name));

  String git(List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Fixture',
          '-c',
          'user.email=fixture@example.invalid',
          '-c',
          'commit.gpgSign=false',
          '-c',
          'core.hooksPath=disabled-hooks',
          '-c',
          'core.autocrlf=false',
          ...args,
        ],
        workingDirectory: root,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('alula-limit-');
    addTearDown(() => deleteWatchedFixture(dir));
    root = dir.resolveSymbolicLinksSync();
    git(['init', '-qb', 'main']);
    git(['config', 'core.autocrlf', 'false']);
    file('before').writeAsStringSync('\uFEFF重命名 😀\r\n');
    file('middle').writeAsStringSync('tracked\n');
    file('.gitignore').writeAsStringSync('*.ignored\n');
    git(['add', '--', 'before', 'middle', '.gitignore']);
    git(['commit', '-qm', 'base']);
    commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    cli = GitCli(root: root, commands: commands);
  });

  test('SCM counts complete changes, excludes opaque directories, and recovers',
      () async {
    const nextName = 'a 中文 😀';
    git(['mv', '--', 'before', nextName]);
    file('middle').writeAsStringSync('edit\n');
    git(['init', '-q', 'nested']);
    file('z new').writeAsStringSync('new\n');
    file('visible.ignored').writeAsStringSync('ignored\n');

    final first = await cli.readStatus(statusLimit: 1, similarityThreshold: 75);
    expect((first.statusLimit, first.didHitLimit), (1, true));
    expect(first.entries.single.path, nextName);
    expect(first.entries.single.origPath, 'before');
    final limited = GitStatusSnapshot(
        root,
        1,
        await cli.readStatus(
            statusLimit: 2, includeIgnored: true, ignoreSubmodules: true));
    expect((limited.statusLimit, limited.didHitLimit), (2, true));
    expect(limited.entries.map((e) => e.path), [nextName, 'middle']);
    expect((limited.staged, limited.unstaged, limited.untracked),
        (true, true, false));

    final hidden = await cli.readStatus(statusLimit: 2, hideUntracked: true);
    expect(hidden.didHitLimit, isFalse);
    expect(hidden.entries, hasLength(2));
    for (final limit in [3, 4, 0]) {
      final data =
          await cli.readStatus(statusLimit: limit, includeIgnored: true);
      final view = GitStatusSnapshot(root, 2, data);
      expect((view.statusLimit, view.didHitLimit), (limit, false));
      expect(view.entries.map((e) => e.path), [nextName, 'middle', 'z new']);
      expect(data.entries.where((e) => e.isIgnored).single.path,
          'visible.ignored');
    }
    expect((await cli.status(expandUntracked: true)).map((e) => e.path),
        [nextName, 'middle', 'z new']);
    expect(await cli.changedSearchPaths(), contains('z new'));
    expect((await cli.readStatus()).entries, hasLength(3));
  });

  test(
      'injected Git gets ordinary args and cannot turn a partial rename into a clean page',
      () async {
    const prefix = '## main...origin/main [ahead 3, behind 2]\x00'
        '?? nested/\x00R  新 😀\x00old\x00 C copied\x00src\x00';
    var raw = '$prefix M tail\x00';
    final client = GitCli(
        root: root,
        runner: (exe, args, {workingDirectory}) async {
          expect(args.any((s) => s.startsWith('--alula-')), isFalse);
          if (args.contains('status')) return ProcessResult(1, 0, raw, '');
          return processRunnerUtf8(exe, args,
              workingDirectory: workingDirectory);
        });
    final data = await client.readStatus(statusLimit: 2);
    expect(data.entries.map((e) => (e.path, e.origPath)),
        [('新 😀', 'old'), ('copied', 'src')]);
    expect((data.tracking.ahead, data.tracking.behind), (3, 2));
    expect(data.didHitLimit, isTrue);
    raw = prefix;
    expect((await client.readStatus(statusLimit: 2)).didHitLimit, isFalse);
    raw = '${prefix}R  malformed\x00';
    await expectLater(
        client.readStatus(statusLimit: 2), throwsA(isA<GitError>()));
  });

  test(
      'native SCM can read a prefix beyond the output ceiling without weakening full reads',
      () async {
    // Build 4+ MiB of real porcelain output with a single object and no
    // large directory tree. Both path components fit POSIX byte limits.
    final blob = git(['rev-parse', 'HEAD:middle']);
    final prefix = '${'甲' * 60}/${'乙' * 60}';
    final process = await Process.start(
        'git', ['update-index', '-z', '--index-info'],
        workingDirectory: root);
    final stdout = process.stdout.drain<void>();
    final stderr = process.stderr.transform(utf8.decoder).join();
    for (var batch = 0; batch < 120; batch++) {
      final rows = StringBuffer();
      for (var i = 0; i < 100; i++) {
        rows.write('100644 $blob\t$prefix/${batch * 100 + i}\x00');
      }
      process.stdin.add(utf8.encode(rows.toString()));
      await process.stdin.flush();
    }
    await process.stdin.close();
    await stdout;
    expect(await process.exitCode, 0, reason: await stderr);
    final data = await cli.readStatus(statusLimit: 5);
    expect(data.entries, hasLength(5));
    expect(data.didHitLimit, isTrue);
    expect(data.entries.first.path, '$prefix/0');
    await expectLater(
        cli.readStatus(statusLimit: 0),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'outputLimit')));
  });

  test(
      'file events stop at the limit, explicit refresh and full reads resume them',
      () async {
    final path = file('middle');
    file('new').writeAsStringSync('new');
    final event = Completer<WorkspaceChanges>();
    final watcher = WorkspaceWatcher(
        root: root,
        debounce: const Duration(milliseconds: 40),
        onChanged: (e) {
          if (e.affects(path.path) && !event.isCompleted) event.complete(e);
        });
    final WorkspaceChanges change;
    try {
      await watcher.start();
      path.writeAsStringSync('updated');
      change = await event.future.timeout(const Duration(seconds: 10));
    } finally {
      await watcher.stop();
    }
    final reads = <Completer<GitStatusData>>[];
    final store = GitStatusStore(
        delay: const Duration(minutes: 1),
        read: (root, bind) {
          final result = Completer<GitStatusData>();
          reads.add(result);
          return result.future;
        },
        onChanged: (_) => fail('unexpected background read'),
        onError: (_, error) => fail('$error'),
        onDiscover: () async => fail('unexpected discovery'))
      ..configure(true, [root])
      ..reconcile([root]);
    addTearDown(store.clear);
    final page = await cli.readStatus(statusLimit: 1);
    final reading = store.refresh(root);
    store.changed(change);
    expect(store.pendingCount, 1);
    reads.single.complete(page);
    expect((await reading)!.didHitLimit, isTrue);
    for (var i = 0; i < 100; i++) {
      store.changed(change);
    }
    expect(store.pendingCount, 0);
    final manual = store.refresh(root);
    store.invalidate(root);
    store.changed(change);
    reads.last.complete(page);
    expect((await manual)!.didHitLimit, isTrue);
    expect(store.pendingCount, 1, reason: 'writes still need reconciliation');
    final reload = store.refresh(root);
    file('new').deleteSync();
    final full = await cli.readStatus(statusLimit: 1);
    store.changed(change);
    reads.last.complete(full);
    expect((await reload)!.didHitLimit, isFalse);
    expect(store[root]!.entries.single.path, 'middle');
    expect(store.pendingCount, 1, reason: 'an edit raced the recovery read');
    store.changed(change);
    expect(store.pendingCount, 1);
    store.reconcile([]);
    expect((store.pendingCount, store.repositoryCount, store.watcherCount),
        (0, 0, 0));
  });

  test(
      'the window cache budget never truncates published entries or evicts a peer for an uncached read',
      () async {
    final peer = p.join(p.dirname(root), 'peer');
    var rows = 49999;
    const entry = GitStatusEntry(x: ' ', y: 'M', path: 'file');
    final store = GitStatusStore(
        read: (at, _) async => (
              branch: 'main',
              head: null,
              metadata: const <String>[],
              tracking: const GitBranchStatus(),
              entries: List.filled(at == peer ? 1 : rows, entry),
            ),
        onChanged: (_) => fail('unexpected background read'),
        onError: (_, error) => fail('$error'),
        onDiscover: () async {})
      ..configure(false, [root, peer])
      ..reconcile([root, peer]);
    addTearDown(store.clear);
    final saved = await store.refresh(peer);
    await store.refresh(root);
    expect(store[root]!.entries, hasLength(49999));
    expect(store[peer], same(saved));

    rows = 50001;
    final oversized = (await store.refresh(root))!;
    expect(oversized.entries, hasLength(50001));
    expect(oversized.unstaged, isTrue);
    expect(oversized.didHitLimit, isFalse);
    expect(store[root], isNull, reason: 'the previous snapshot is obsolete');
    expect(store[peer], same(saved));

    rows = 50000;
    await store.refresh(root);
    expect(store[root]!.entries, hasLength(50000));
    expect(store[peer], isNull);
    store.reconcile([peer]);
    expect(store[root], isNull);
  });

  test(
      'closing the root cancels its actual supervised status and permits reopening',
      () async {
    file('new').writeAsStringSync('new');
    file('middle').writeAsStringSync('updated');
    final output = GitOutput();
    addTearDown(output.dispose);
    var closed = false;
    final store = GitStatusStore(
        delay: const Duration(minutes: 1),
        read: (at, bind) async {
          final session = AlulaGitRunner(AlulaCore.load());
          bind(session.close);
          try {
            return await GitCli(root: at, commands: session, output: output)
                .readStatus(statusLimit: 1);
          } finally {
            session.close();
          }
        },
        onChanged: (_) => fail('stale read published'),
        onError: (_, error) => fail('$error'),
        onDiscover: () async {})
      ..configure(true, [])
      ..reconcile([root]);
    addTearDown(store.clear);
    expect(store.watcherCount, 1);
    output.addListener(() {
      if (!closed &&
          output.running
              .any((op) => op.command == 'status' && op.cancellable)) {
        closed = true;
        store.reconcile([]);
      }
    });
    expect(await store.refresh(root), isNull);
    expect(closed, isTrue);
    expect(output.running, isEmpty);
    expect(output.rows.last.state, '已取消');
    expect(store[root], isNull);
    expect((store.repositoryCount, store.watcherCount, store.pendingCount),
        (0, 0, 0));
    store.reconcile([root]);
    expect((await store.refresh(root))!.didHitLimit, isTrue);
    store.clear();
    expect((store.repositoryCount, store.watcherCount, store.pendingCount),
        (0, 0, 0));
  });
}
