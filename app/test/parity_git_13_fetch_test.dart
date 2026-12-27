import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root, a, b, head, index;
  late GitCli git;
  late GitOutput output;
  late List<String> writes;
  bool current() => true;

  String run(List<String> args, {String? cwd}) {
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
          'core.autocrlf=false',
          '-c',
          'core.hooksPath=disabled-hooks',
          ...args,
        ],
        workingDirectory: cwd ?? root,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String bare(String name) {
    final path = p.join(p.dirname(root), '远端 $name 😀.git');
    run([
      'clone',
      '-q',
      '--bare',
      '--local',
      '--no-hardlinks',
      '--',
      '.',
      path
    ]);
    run([
      'remote',
      'add',
      '--',
      name,
      name == 'a' ? path : Uri.directory(path).toString()
    ]);
    return path;
  }

  String advance(String repo, String message) {
    final oid = run(['commit-tree', 'main^{tree}', '-p', 'main', '-m', message],
        cwd: repo);
    run(['update-ref', 'refs/heads/main', oid], cwd: repo);
    return oid;
  }

  String ref(String name) =>
      run(['for-each-ref', '--format=%(objectname)', 'refs/$name']);

  void unchanged() {
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(run(['rev-parse', 'HEAD']), head);
    expect(run(['ls-files', '--stage', '-z']), index);
    expect(File(p.join(root, 'note')).readAsStringSync(), '工作树 😀\r\n');
    expect(File(p.join(root, 'other')).readAsStringSync(), 'untracked');
    expect(output.running, isEmpty);
    expect(output.rows.every((row) => row.stdout == null), isTrue);
    expect(output.exportDiagnostics().contains(p.dirname(root)), isFalse);
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-fetch-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    run(['config', 'fetch.prune', 'false']);
    final note = File(p.join(root, 'note'))..writeAsStringSync('base\r\n');
    run(['add', 'note']);
    run(['commit', '-qm', 'base']);
    head = run(['rev-parse', 'HEAD']);
    a = bare('a');
    b = bare('b');
    note.writeAsStringSync('暂存\r\n');
    run(['add', 'note']);
    index = run(['ls-files', '--stage', '-z']);
    note.writeAsStringSync('工作树 😀\r\n');
    File(p.join(root, 'other')).writeAsStringSync('untracked');
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    writes = [];
    output = GitOutput(onWrite: writes.add)
      ..configure(['config --get-regexp', 'fetch']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: runner, output: output);
  });

  test(
      'full, selected branch and prune change only the requested tracking namespace',
      () async {
    for (final repo in [a, b]) {
      run(['update-ref', 'refs/heads/old', head], cwd: repo);
    }
    run(['update-ref', 'refs/tags/keep-local', head]);
    run(['config', 'fetch.pruneTags', 'true']);
    final catalog = await git.remotes();
    final first = catalog.entries.first;
    final initial =
        await git.fetchRemotes(catalog, catalog.entries, current: current);
    expect(initial.map((r) => r.message), ['获取成功', '获取成功']);
    expect(ref('remotes/a/old'), head);
    expect(ref('remotes/b/old'), head);
    for (final repo in [a, b]) {
      run(['update-ref', '-d', 'refs/heads/old'], cwd: repo);
    }
    final nextA = advance(a, 'A');
    final nextB = advance(b, 'B');
    run(['update-ref', 'refs/heads/topic/中文', nextA], cwd: a);
    final selected = await git.fetchRemotes(catalog, [first],
        current: current, branch: 'topic/中文', prune: true);
    expect(selected.single.ok, isTrue);
    expect(ref('remotes/a/topic/中文'), nextA);
    expect(ref('remotes/a/main'), head);
    expect(ref('remotes/a/old'), head);
    await git.fetchRemotes(catalog, [first], current: current);
    expect(ref('remotes/a/main'), nextA);
    expect(ref('remotes/a/old'), head);
    expect(ref('remotes/b/main'), head);
    final all = await git.fetchRemotes(
        catalog, catalog.entries.reversed.toList(),
        current: current, prune: true);
    expect(all.map((r) => r.name), ['b', 'a']);
    expect(all.every((r) => r.ok), isTrue);
    expect(ref('remotes/a/old'), isEmpty);
    expect(ref('remotes/b/old'), isEmpty);
    expect(ref('remotes/b/main'), nextB);
    expect(ref('tags/keep-local'), head);
    expect(writes, List.filled(6, root));
    unchanged();
  });

  test(
      'an unreachable remote and unsupported URLs do not suppress later fetches',
      () async {
    File(p.join(root, '.git', 'config')).writeAsStringSync('''
[remote "unsafe"]
    url = https://fixture-leak:fixture-leak@code.example/repo.git
[remote "ambiguous"]
    url = ../one
    url = ../two
''', mode: FileMode.append);
    final catalog = await git.remotes();
    Directory(a).renameSync('$a-away');
    final next = advance(b, 'reachable');
    final targets = [
      catalog.entries.first,
      ...catalog.entries.skip(2),
      catalog.entries[1]
    ];
    final results = await git.fetchRemotes(catalog, targets, current: current);
    expect(results.map((r) => r.name), ['a', 'unsafe', 'ambiguous', 'b']);
    expect(results.map((r) => r.ok), [false, false, false, true]);
    expect(results.first.message, contains('无法连接'));
    expect(results.first.message, contains('部分引用可能已更新'));
    expect(
        results.any((r) => r.cancelled || r.message.contains('fixture-leak')),
        isFalse);
    expect(output.rows.where((row) => row.command == 'fetch'), hasLength(2));
    expect(output.exportDiagnostics().contains('fixture-leak'), isFalse);
    expect(ref('remotes/a/main'), isEmpty);
    expect(ref('remotes/b/main'), next);
    expect(writes, [root]);
    unchanged();
  });

  test(
      'Git tag policy preserves conflicting local tags and the next remote proceeds',
      () async {
    final first = advance(a, 'conflict');
    final next = advance(b, 'untagged');
    run(['update-ref', 'refs/tags/keep', head]);
    run(['update-ref', 'refs/tags/keep', first], cwd: a);
    run(['update-ref', 'refs/tags/omit', next], cwd: b);
    run(['config', 'remote.a.tagOpt', '--tags']);
    run(['config', 'remote.b.tagOpt', '--no-tags']);
    final catalog = await git.remotes();
    final results =
        await git.fetchRemotes(catalog, catalog.entries, current: current);
    expect(results.map((r) => r.ok), [false, true]);
    expect(results.first.message, contains('标签冲突'));
    expect(output.rows.firstWhere((row) => row.command == 'fetch').message,
        gitDiagnostic('tagConflict'));
    expect(ref('tags/keep'), head);
    expect(ref('tags/omit'), isEmpty);
    expect(ref('remotes/b/main'), next);
    unchanged();
  });

  test(
      'invalid or stale inputs cannot select a different branch or destination',
      () async {
    final catalog = await git.remotes();
    final first = catalog.entries.first;
    final other = await git.remotes();
    for (final branch in [
      '',
      'refs/heads/main',
      'HEAD',
      '--all',
      '..',
      'x:y',
      'main*',
      'a.lock'
    ]) {
      expect(validateFetchBranch(branch), isNotNull);
      await expectLater(
          git.fetchRemotes(catalog, [first], current: current, branch: branch),
          throwsA(isA<GitError>()));
    }
    for (final targets in [
      <GitRemote>[],
      [first, first],
      [other.entries.first],
      catalog.entries
    ]) {
      await expectLater(
          git.fetchRemotes(catalog, targets, current: current, branch: 'main'),
          throwsA(isA<GitError>()));
    }
    expect(output.rows.any((row) => row.command == 'fetch'), isFalse);
    final missing = await git.fetchRemotes(catalog, [first],
        current: current, branch: 'missing');
    expect(missing.single.message, contains('找不到指定的远端分支'));
    run(['config', 'remote.a.url', b]);
    final stale = await git.fetchRemotes(catalog, [first], current: current);
    expect(stale.single.ok, isFalse);
    expect(stale.single.message, contains('配置已变化'));
    expect(ref('remotes/a/main'), isEmpty);
    expect(writes, isEmpty);
    unchanged();
  });

  test(
      'cancelling through Git progress retires the active ticket and skips later items',
      () async {
    final catalog = await git.remotes();
    var cancelled = 0;
    void cancel() {
      final op = output.running
          .where((op) => op.command == 'fetch' && op.cancellable)
          .firstOrNull;
      if (op == null) return;
      ++cancelled;
      op.cancel();
    }

    output.addListener(cancel);
    final results =
        await git.fetchRemotes(catalog, catalog.entries, current: current);
    output.removeListener(cancel);
    expect(cancelled, 1);
    expect(results.map((r) => r.name), ['a', 'b']);
    expect(results.every((r) => r.cancelled && !r.ok), isTrue);
    expect(results.first.skipped, isFalse);
    expect(results.first.message, contains('部分引用可能已更新'));
    expect(results.last.skipped, isTrue);
    expect(results.last.message, contains('未执行'));
    expect(output.rows.where((r) => r.command == 'fetch').single.state, '已取消');
    expect(ref('remotes/b/main'), isEmpty);
    final stopped =
        await git.fetchRemotes(catalog, catalog.entries, current: () => false);
    expect(stopped.every((r) => r.skipped), isTrue);
    expect(writes, isEmpty);
    unchanged();
    // Unlike reads, detaching an executing write cannot prove it was stopped.
    final op = output.begin(
        root, ['fetch', '--no-recurse-submodules', '--refmap=', '--', 'a', a])!;
    op.started(() {});
    expect(op.cancellable, isTrue);
    output.detach();
    expect(output.rows.last.message, contains('写入结果不明'));
  });
}
