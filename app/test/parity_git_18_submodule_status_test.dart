import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const name = '模块 one 😀';
  const empty = 'uninitialized';
  late String root, child;
  late AlulaGitRunner runner;
  GitCli client(String path) => GitCli(root: path, commands: runner);
  String git(String path, List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Fixture',
          '-c',
          'user.email=fixture@example.invalid',
          '-c',
          'commit.gpgSign=false',
          ...args,
        ],
        workingDirectory: path,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  setUp(() {
    final scratch = Directory.systemTemp.createTempSync('alula-modules-');
    addTearDown(() => deleteWatchedFixture(scratch));
    final dir = scratch.resolveSymbolicLinksSync();
    root = (Directory(p.join(dir, 'parent'))..createSync()).path;
    child = (Directory(p.join(root, name))..createSync()).path;
    git(root, ['init', '-q', '-b', 'main']);
    // Keep the child's HEAD and refs outside the watched workspace.
    git(child, [
      'init',
      '-q',
      '-b',
      'topic',
      '--separate-git-dir=${p.join(dir, 'external')}'
    ]);
    File(p.join(child, 'file')).writeAsStringSync('base\n');
    git(child, ['add', '--', 'file']);
    git(child, ['commit', '-qm', 'base']);
    final head = git(child, ['rev-parse', 'HEAD']);
    Directory(p.join(root, empty)).createSync();
    File(p.join(root, '.gitmodules'))
        .writeAsStringSync('[submodule "one"]\n\tpath = $name\n\turl = ./one\n'
            '[submodule "two"]\n\tpath = $empty\n\turl = ./two\n');
    File(p.join(root, '.gitignore')).writeAsStringSync('ignored/\n');
    git(root, ['add', '--', '.gitmodules', '.gitignore']);
    for (final path in [name, empty]) {
      git(root, ['update-index', '--add', '--cacheinfo', '160000,$head,$path']);
    }
    git(root, ['commit', '-qm', 'gitlinks']);
    runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
  });

  test('ignoreSubmodules affects parent status, not child status or gitlinks',
      () async {
    final parent = client(root);
    expect(await parent.gitlinkPaths(), {name, empty});
    expect(await client(child).gitlinkPaths(), isEmpty);
    final index = git(root, ['ls-files', '--stage', '-z']);
    git(root, ['init', '-q', 'ordinary']);
    Directory(p.join(root, 'ignored')).createSync();
    File(p.join(root, 'ignored', 'cache')).writeAsStringSync('cache');
    File(p.join(child, 'file')).writeAsStringSync('child edit\n');
    File(p.join(root, 'local')).writeAsStringSync('untracked');
    final all = (await parent.readStatus(includeIgnored: true)).entries;
    expect(all.map((e) => e.path), unorderedEquals([name, 'local', 'ignored']));
    expect(all.singleWhere((e) => e.isIgnored).path, 'ignored');
    expect(all.singleWhere((e) => e.path == name).hasUnstagedChanges, isTrue);
    final hidden = await parent.readStatus(ignoreSubmodules: true);
    expect(hidden.entries.single.path, 'local');
    expect(
        (await parent.readStatus(ignoreSubmodules: true, hideUntracked: true))
            .entries,
        isEmpty);
    final own = await client(child).readStatus(ignoreSubmodules: true);
    expect(own.entries.single.path, 'file');
    expect(own.branch, 'topic');
    expect(await parent.gitlinkPaths(), {name, empty});
    expect(git(root, ['ls-files', '--stage', '-z']), index);
  });

  test('external child refs refresh the gitlink and release only owned watches',
      () async {
    final errors = <Object>[];
    final changed = <String>{};
    final store = GitStatusStore(
      delay: const Duration(milliseconds: 40),
      read: (path, _) => client(path).readStatus(),
      onChanged: (snapshot) => changed.add(snapshot.root),
      onError: (_, error) => errors.add(error),
      onDiscover: () async {},
    )
      ..pause(null)
      ..configure(true, [root], detectSubmodules: true)
      ..reconcile([
        root,
        child
      ], submodulePaths: {
        root: [child, p.join(root, empty)]
      });
    addTearDown(store.clear);
    final parent = await store.refresh(root);
    final before = await store.refresh(child);
    expect(parent!.entries, isEmpty);
    expect(before!.workspace, isNull);
    expect(store.watcherCount, greaterThanOrEqualTo(2));
    store.resume();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    git(child, ['commit', '--allow-empty', '-qm', 'next']);
    final head = git(child, ['rev-parse', 'HEAD']);
    for (var i = 0; i < 300 && errors.isEmpty; i++) {
      if (store[child]?.head == head && store[root]!.entries.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(errors, isEmpty);
    expect(changed, {root, child});
    expect(store[child]!.head, head);
    expect(store[child]!.entries, isEmpty);
    expect(store[root]!.head, parent.head);
    expect(store[root]!.entries.single.path, name);
    store.reconcile([root]);
    expect(store[child], isNull);
    expect(store.watcherCount, 0);
    store.reconcile([]);
    expect(store.repositoryCount, 0);
    expect(store.pendingCount, 0);
  });

  test('edits to .gitmodules or just the gitlink index trigger rediscovery',
      () async {
    Future<void> observe(String relative, void Function() edit) async {
      final discovered = Completer<void>();
      final store = GitStatusStore(
        delay: const Duration(milliseconds: 40),
        read: (path, _) => client(path).readStatus(),
        onChanged: (_) {},
        onError: (_, error) => fail('$error'),
        onDiscover: () async {
          if (!discovered.isCompleted) discovered.complete();
        },
      )
        ..configure(true, [root], detectSubmodules: true)
        ..reconcile([
          root
        ], submodulePaths: {
          root: [child]
        });
      final watcher = WorkspaceWatcher(
        root: root,
        debounce: const Duration(milliseconds: 80),
        onChanged: (changes) {
          if (changes.affects(p.join(root, relative))) store.changed(changes);
        },
      );
      try {
        await store.refresh(root);
        await watcher.start();
        edit();
        await discovered.future.timeout(const Duration(seconds: 10));
      } finally {
        store.clear();
        await watcher.stop();
      }
    }

    await observe('.gitmodules', () {
      File(p.join(root, '.gitmodules'))
          .writeAsStringSync('# edit\n', mode: FileMode.append);
    });
    await observe(p.join('.git', 'index'), () {
      git(root, ['update-index', '--force-remove', '--', name]);
    });
    expect(await client(root).gitlinkPaths(), {empty});
  });
}
