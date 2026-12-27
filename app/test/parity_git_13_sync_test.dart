import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root, origin, base;
  late GitCli git;
  late GitOutput output;

  bool current() => true;
  Future<GitSyncPlan> plan() async => git.planSync(await git.remotes());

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
          'tag.gpgSign=false',
          '-c',
          'core.autocrlf=false',
          '-c',
          'core.hooksPath=disabled-hooks',
          ...args
        ],
        workingDirectory: cwd ?? root,
        stdoutEncoding: utf8,
        environment: {
          'GIT_CONFIG_NOSYSTEM': '1',
          'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
          'GIT_TERMINAL_PROMPT': '0',
          'GIT_ALLOW_PROTOCOL': 'file',
        });
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String ref(String name, {String? cwd}) =>
      run(['for-each-ref', '--format=%(objectname)', 'refs/$name'], cwd: cwd);
  String remote() => ref('heads/main', cwd: origin);
  String local() => ref('heads/main');
  Iterable<String> transfers() => output.rows
      .map((row) => row.command)
      .where(const {'pull', 'push', 'fetch'}.contains);

  String bare(String name) {
    final path = p.join(p.dirname(root), '同步 $name 😀.git');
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
    run(['remote', 'add', '--', name, path]);
    return path;
  }

  String commit(String text, {String name = 'mine'}) {
    File(p.join(root, name)).writeAsStringSync(text);
    run(['add', '--', name]);
    run(['commit', '-qm', 'local']);
    return local();
  }

  // A remote writer with its own index, independent of the client's branch.
  String advance(String text, {bool fetch = true}) {
    final writer = Directory(p.join(p.dirname(root), 'writer'))..createSync();
    final args = ['--git-dir=$origin', '--work-tree=${writer.path}'];
    run([...args, 'read-tree', 'main'], cwd: writer.path);
    File(p.join(writer.path, 'note')).writeAsStringSync(text);
    run([...args, 'add', '--', 'note'], cwd: writer.path);
    final tree = run([...args, 'write-tree'], cwd: writer.path);
    final oid =
        run(['commit-tree', tree, '-p', 'main', '-m', 'remote'], cwd: origin);
    run(['update-ref', 'refs/heads/main', oid], cwd: origin);
    if (fetch) run(['fetch', '-q', 'origin']);
    return oid;
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-sync-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    for (final entry in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'core.autocrlf': 'false',
      'core.hooksPath': 'disabled-hooks',
      'pull.rebase': 'false',
    }.entries) {
      run(['config', entry.key, entry.value]);
    }
    base = commit('初始 😀\r\n', name: 'note');
    origin = bare('origin');
    run(['update-ref', 'refs/remotes/origin/main', base]);
    run(['branch', '--set-upstream-to=origin/main', 'main']);
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    output = GitOutput()
      ..configure(['config --get-regexp', 'fetch', 'pull', 'push']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: runner, output: output);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows, isNotEmpty);
      expect(output.rows.every((r) => r.stdout == null), isTrue);
      final report = output.exportDiagnostics();
      expect(report, isNot(contains('同步 origin')));
      expect(report, isNot(contains('fixture-leak')));
    });
  });

  test('ahead pushes only to the agreed upstream even with follow-tags',
      () async {
    final backup = bare('backup');
    run(['config', 'branch.main.pushRemote', 'backup']);
    run(['update-ref', 'refs/heads/topic', base], cwd: origin);
    run(['update-ref', 'refs/remotes/origin/topic', base]);
    run(['branch', '--set-upstream-to=origin/topic', 'main']);
    final tip = commit('本地 😀\r\n');
    run(['tag', '-a', 'release', '-m', 'annotated']);
    run(['tag', 'light']);
    final before = await plan();
    expect([before.localBranch, before.remote.name, before.branch],
        ['main', 'origin', 'topic']);
    expect([before.ahead, before.behind], [1, 0]);
    expect(before.head, tip);
    final steps = <GitSyncStep>[];
    final result = await git.sync(before,
        current: current, followTags: true, onStep: steps.add);
    expect(steps, [GitSyncStep.pull, GitSyncStep.push]);
    expect(transfers(), ['pull', 'push']);
    expect(result.pullOutcome, GitPullOutcome.success);
    expect(result.pushed && result.trackingVerified, isTrue);
    expect(ref('heads/topic', cwd: origin), tip);
    expect(ref('remotes/origin/topic'), tip);
    expect(ref('tags/release', cwd: origin), ref('tags/release'));
    expect(ref('tags/light', cwd: origin), isEmpty);
    expect(remote(), base);
    expect(ref('heads/main', cwd: backup), base);
    expect(ref('tags/release', cwd: backup), isEmpty);
  });

  test('incoming only, then up to date, never pushes a local tag', () async {
    final tip = advance('incoming\r\n');
    run(['tag', '-a', 'private', '-m', 'remain local']);
    final before = await plan();
    expect([before.ahead, before.behind], [0, 1]);
    for (final action in [before, null]) {
      final result = await git.sync(action ?? await plan(),
          current: current, followTags: true);
      expect(result.pullOutcome, GitPullOutcome.success);
      expect(result.pushed, isFalse);
      expect(local(), tip);
    }
    expect(transfers(), ['pull', 'pull']);
    expect(ref('tags/private', cwd: origin), isEmpty);
  });

  test('originally ahead can send a tag even if pull catches up completely',
      () async {
    final tip = commit('ahead');
    run(['tag', '-a', 'pending', '-m', 'annotated']);
    final before = await plan();
    run([
      'fetch',
      '-q',
      '--no-tags',
      '--',
      root,
      'refs/heads/main:refs/heads/main'
    ], cwd: origin);
    expect(remote(), tip);
    expect(ref('tags/pending', cwd: origin), isEmpty);
    final result = await git.sync(before, current: current, followTags: true);
    expect(result.pushed && result.trackingVerified, isTrue);
    expect(ref('tags/pending', cwd: origin), ref('tags/pending'));
    expect(transfers(), ['pull', 'push']);
  });

  for (final rebase in [false, true]) {
    test('diverged pushes the integrated HEAD exactly once (rebase=$rebase)',
        () async {
      final mine = commit('本地 😀\r\n');
      final theirs = advance('incoming\r\n');
      final before = await plan();
      expect([before.ahead, before.behind], [1, 1]);
      final result = await git.sync(before, current: current, rebase: rebase);
      expect(result.pullOutcome, GitPullOutcome.success);
      expect(result.pushed && result.trackingVerified, isTrue);
      expect(transfers(), ['pull', 'push']);
      expect(run(['show', '-s', '--format=%P', 'HEAD']),
          rebase ? theirs : '$mine $theirs');
      expect(remote(), local());
      expect(ref('remotes/origin/main'), local());
      expect(run(['status', '--porcelain']), isEmpty);
      final tracking = (await git.readStatus()).tracking;
      expect([tracking.ahead, tracking.behind], [0, 0]);
    });

    test('conflict leaves the index and remote recoverable (rebase=$rebase)',
        () async {
      final mine = commit('local\r\n', name: 'note');
      final theirs = advance('incoming\r\n');
      final result =
          await git.sync(await plan(), current: current, rebase: rebase);
      expect(
          result.pullOutcome,
          rebase
              ? GitPullOutcome.rebaseConflict
              : GitPullOutcome.mergeConflict);
      expect(result.pushed, isFalse);
      final state = await git.readStatus();
      expect(state.tracking.operation,
          rebase ? GitInProgress.rebase : GitInProgress.merge);
      expect(state.entries.single.isConflict, isTrue);
      expect(run(['show', ':2:note']), rebase ? 'incoming' : 'local');
      expect(run(['show', ':3:note']), rebase ? 'local' : 'incoming');
      expect(transfers(), ['pull']);
      expect(remote(), theirs);
      expect(local(), mine);
    });
  }

  test('read-only upstream integrates but never pushes outgoing commits',
      () async {
    run(['config', 'remote.origin.pushurl', 'no_push']);
    final mine = commit('local');
    final theirs = advance('incoming');
    final before = await plan();
    expect(before.readOnly, isTrue);
    final result = await git.sync(before, current: current);
    expect(result.pullOutcome, GitPullOutcome.success);
    expect(result.pushed, isFalse);
    expect(transfers(), ['pull']);
    expect(run(['show', '-s', '--format=%P', 'HEAD']), '$mine $theirs');
    expect(remote(), theirs);
  });

  test('missing upstream can route to publish, invalid push URL cannot',
      () async {
    run([
      'config',
      'remote.origin.pushurl',
      'https://fixture-leak@example.invalid/repo'
    ]);
    await expectLater(
        plan(),
        throwsA(
            isA<GitError>().having((e) => e.diagnostic, 'no publish', isNull)));
    run(['branch', '--unset-upstream']);
    await expectLater(
        plan(),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'publish', 'noPushUpstream')));
    expect(transfers(), isEmpty);
    expect(remote(), base);
  });

  test('declining the rebase warning after fetch stops both transfers',
      () async {
    final mine = commit('same\r\n', name: 'note');
    final theirs = advance('same\r\n', fetch: false);
    var warnings = 0;
    final result = await git.sync(await plan(),
        current: current, fetchOnPull: true, confirmRebased: () async {
      ++warnings;
      return false;
    });
    expect(warnings, 1);
    expect(result.pullOutcome, GitPullOutcome.cancelled);
    expect(result.pushed, isFalse);
    expect(transfers(), ['fetch']);
    expect(local(), mine);
    expect(remote(), theirs);
    expect(ref('remotes/origin/main'), theirs);
  });

  test('declining tag replacement never pushes an outgoing commit', () async {
    final mine = commit('mine');
    run(['update-ref', 'refs/tags/release', mine]);
    run(['update-ref', 'refs/tags/release', base], cwd: origin);
    final result = await git.sync(await plan(), current: current,
        confirmReplaceTags: (tags) async {
      expect(tags, ['release']);
      return false;
    });
    expect(result.pullOutcome, GitPullOutcome.cancelled);
    expect(result.pushed, isFalse);
    expect(transfers(), ['pull']);
    expect(ref('tags/release'), mine);
    expect(remote(), base);
  });

  test('cancel and stale confirmation perform no transfers', () async {
    final before = await plan();
    final cancelled = await git.sync(before,
        current: () => false, onStep: (_) => fail('cancelled before transfer'));
    expect(cancelled.pullOutcome, GitPullOutcome.cancelled);
    final later = commit('changed');
    await expectLater(
        git.sync(before, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'stage', contains('同步拉取失败'))));
    expect(transfers(), isEmpty);
    expect(local(), later);
    expect(remote(), base);
  });

  test('a new commit between pull and push is never included silently',
      () async {
    commit('mine');
    final next =
        run(['commit-tree', 'HEAD^{tree}', '-p', 'HEAD', '-m', 'later']);
    await expectLater(
        git.sync(await plan(), current: current, onStep: (step) {
          if (step == GitSyncStep.push) {
            run(['update-ref', 'refs/heads/main', next]);
          }
        }),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'stage', contains('拉取已完成，推送失败'))));
    expect(transfers(), ['pull']);
    expect(local(), next);
    expect(remote(), base);
  });

  test('remote rejection keeps the merge and reports only the push failure',
      () async {
    final mine = commit('mine');
    final theirs = advance('incoming');
    final hook = File(p.join(origin, 'hooks', 'pre-receive'))
      ..writeAsStringSync('#!/bin/sh\necho fixture-leak >&2\nexit 1\n');
    if (!Platform.isWindows) {
      expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
    }
    await expectLater(
        git.sync(await plan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'rejection', 'hookRejected')
            .having((e) => e.message, 'stage', contains('拉取已完成，推送失败'))
            .having((e) => e.message, 'redacted',
                isNot(contains('fixture-leak')))));
    expect(transfers(), ['pull', 'push']);
    expect(run(['show', '-s', '--format=%P', 'HEAD']), '$mine $theirs');
    expect(remote(), theirs);
    expect(ref('remotes/origin/main'), theirs);
    expect((await git.readStatus()).tracking.ahead, greaterThan(0));
  });
}
