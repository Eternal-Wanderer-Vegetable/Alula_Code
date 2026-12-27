import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root, origin, backup, base, tip, index;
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
          'GIT_ALLOW_PROTOCOL': 'file',
          'GIT_TERMINAL_PROMPT': '0',
        });
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String ref(String repo, String name) =>
      run(['for-each-ref', '--format=%(objectname)', 'refs/$name'], cwd: repo);

  String bare(String name) {
    final path = p.join(p.dirname(root), '推送 $name 😀.git');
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
      name == 'origin' ? path : Uri.directory(path).toString()
    ]);
    return path;
  }

  String fork(String repo) =>
      run(['commit-tree', '$base^{tree}', '-p', base, '-m', 'side'], cwd: repo);

  Future<GitPushPlan> plan(
          {bool tags = false, bool followTags = false}) async =>
      git.planPush(await git.remotes(), tags: tags, followTags: followTags);

  void intact() {
    expect(ref(root, 'heads/main'), tip);
    expect(run(['ls-files', '--stage', '-z']), index);
    expect(File(p.join(root, 'note')).readAsStringSync(), '工作树 😀\r\n');
    expect(File(p.join(root, 'untracked')).readAsStringSync(), 'untouched');
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-push-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    final note = File(p.join(root, 'note'))..writeAsStringSync('base\r\n');
    run(['add', 'note']);
    run(['commit', '-qm', 'base']);
    base = ref(root, 'heads/main');
    origin = bare('origin');
    backup = bare('backup');
    run(['update-ref', 'refs/remotes/origin/main', base]);
    run(['branch', '--set-upstream-to=origin/main', 'main']);
    note.writeAsStringSync('commit\r\n');
    run(['commit', '-qam', 'local']);
    tip = ref(root, 'heads/main');
    note.writeAsStringSync('暂存\r\n');
    run(['add', 'note']);
    index = run(['ls-files', '--stage', '-z']);
    note.writeAsStringSync('工作树 😀\r\n');
    File(p.join(root, 'untracked')).writeAsStringSync('untouched');
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    writes = [];
    output = GitOutput(onWrite: writes.add)
      ..configure(['push', 'config', 'config --get-regexp']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: runner, output: output);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows, isNotEmpty);
      expect(output.rows.every((row) => row.stdout == null), isTrue);
      final diagnostics = output.exportDiagnostics();
      expect(diagnostics, isNot(contains('推送 origin')));
      expect(diagnostics, isNot(contains('fixture-leak')));
      expect(diagnostics, isNot(contains('file:///')));
    });
  });

  test('push and graph pushRef use the upstream even when pushRemote differs',
      () async {
    run(['config', 'branch.main.pushRemote', 'backup']);
    run(['config', 'push.followTags', 'true']);
    run(['tag', '-a', 'unrelated', '-m', 'fixture', tip]);
    run(['update-ref', 'refs/remotes/origin/stable', base]);
    run(['branch', '--set-upstream-to=origin/stable', 'main']);
    final selected = await plan();
    expect(selected.localBranch, 'main');
    expect(selected.remote.name, 'origin');
    expect(selected.branch, 'stable');
    expect(selected.head, tip);
    expect((await git.readStatus()).tracking.ahead, 1);
    expect(await git.push(selected, current: current), isTrue);
    expect(ref(origin, 'heads/stable'), tip);
    expect(ref(origin, 'heads/main'), base);
    expect(ref(origin, 'tags/unrelated'), isEmpty);
    expect(ref(backup, 'heads/stable'), isEmpty);
    expect(ref(backup, 'heads/main'), base);
    expect(ref(root, 'remotes/origin/stable'), tip);
    expect((await git.readStatus()).tracking.ahead, 0);
    expect(writes, [root]);
    intact();
  });

  test(
      'missing upstream blocks default push; pushTo uses an exact branch without tracking setup',
      () async {
    run(['branch', '--unset-upstream']);
    final catalog = await git.remotes();
    final remote = catalog.entries.singleWhere((r) => r.name == 'backup');
    expect(catalog.supportsPush(remote), isTrue);
    expect(catalog.matchesNewPushTarget(remote, ' ${Uri.directory(backup)} '),
        isTrue);
    await expectLater(
        git.planPush(catalog),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'upstream', contains('上游分支'))));
    for (final bad in [
      '',
      '--force',
      '+main:main',
      ':main',
      'main:other',
      'refs/heads/main',
      '..'
    ]) {
      await expectLater(git.planPush(catalog, remote: remote, branch: bad),
          throwsA(isA<GitError>()));
    }
    expect(output.rows.where((r) => r.command == 'push'), isEmpty);
    final selected =
        await git.planPush(catalog, remote: remote, branch: 'topic/中文');
    expect(await git.push(selected, current: current), isTrue);
    expect(ref(backup, 'heads/topic/中文'), tip);
    expect(ref(backup, 'heads/main'), base);
    expect(ref(origin, 'heads/topic/中文'), isEmpty);
    expect(ref(root, 'remotes/backup/topic/中文'), tip);
    expect((await git.readStatus()).tracking.upstream, isNull);
    intact();
  });

  test('a missing tracking ref does not turn a successful push into a failure',
      () async {
    run(['config', '--unset-all', 'remote.backup.fetch']);
    final catalog = await git.remotes();
    final target = catalog.entries.singleWhere((r) => r.name == 'backup');
    final selected = await git.planPush(catalog, remote: target);
    expect(selected.branch, 'main');
    expect(await git.push(selected, current: current), isFalse);
    expect(ref(backup, 'heads/main'), tip);
    expect(ref(root, 'remotes/backup/main'), isEmpty);
    expect(ref(origin, 'heads/main'), base);
    expect(writes, [root]);
    intact();
  });

  test('implicit matching push policy cannot send additional branches',
      () async {
    run(['config', 'push.default', 'matching']);
    run(['branch', 'other', tip]);
    run(['update-ref', 'refs/heads/other', base], cwd: origin);
    await expectLater(
        git.push(await plan(followTags: true), current: current),
        throwsA(isA<GitError>().having((e) => e.diagnostic,
            'implicit reference policy', 'unsupportedPushTarget')));
    expect(ref(origin, 'heads/other'), base);
    expect(ref(origin, 'heads/main'), base);
    expect(writes, isEmpty);
    intact();
  });

  test(
      'pushurl selects one destination and stale, ambiguous or credentialed targets are rejected',
      () async {
    final previous = await plan();
    run(['config', 'remote.origin.pushurl', backup]);
    final catalog = await git.remotes();
    final selected = await git.planPush(catalog);
    expect(catalog.matchesNewPushTarget(selected.remote, origin), isFalse);
    await expectLater(
        git.push(previous, current: current), throwsA(isA<GitError>()));
    expect(ref(backup, 'heads/main'), base);
    expect(await git.push(selected, current: current), isTrue);
    expect(ref(backup, 'heads/main'), tip);
    expect(ref(origin, 'heads/main'), base);
    run(['config', '--add', 'remote.origin.pushurl', origin]);
    await expectLater(plan(), throwsA(isA<GitError>()));
    run([
      'config',
      '--replace-all',
      'remote.origin.pushurl',
      'https://fixture-leak:fixture-leak@code.example/repo.git'
    ]);
    final blocked = await git.remotes();
    final item = blocked.entries.firstWhere((r) => r.name == 'origin');
    expect(item.pushUrl, '[已隐藏]');
    expect(blocked.supportsPush(item), isFalse);
    await expectLater(
        git.planPush(blocked, remote: item), throwsA(isA<GitError>()));
    expect(ref(origin, 'heads/main'), base);
    intact();
  });

  test(
      'pushWithTags follows reachable annotated tags only, pushTags sends every tag but no branch',
      () async {
    await expectLater(plan(tags: true), throwsA(isA<GitError>()));
    run(['tag', 'light', tip]);
    run(['tag', '-a', 'release/中文', '-m', 'reachable', tip]);
    run(['tag', '-a', 'side', '-m', 'unreachable', fork(root)]);
    run(['tag', 'blob', 'HEAD:note']);
    final followed = await plan(followTags: true);
    expect(await git.push(followed, current: current), isTrue);
    expect(ref(origin, 'heads/main'), tip);
    expect(ref(origin, 'tags/release/中文'), ref(root, 'tags/release/中文'));
    expect(ref(origin, 'tags/release/中文'), isNot(tip));
    for (final tag in ['light', 'side', 'blob']) {
      expect(ref(origin, 'tags/$tag'), isEmpty);
    }
    run(['config', 'remote.pushDefault', 'backup']);
    final tags = await plan(tags: true);
    expect(tags.remote.name, 'backup');
    expect(tags.branch, isNull);
    expect(await git.push(tags, current: current), isTrue);
    for (final tag in ['release/中文', 'light', 'side', 'blob']) {
      expect(ref(backup, 'tags/$tag'), ref(root, 'tags/$tag'));
    }
    expect(ref(backup, 'heads/main'), base);
    intact();
  });

  test(
      'branch pushRemote wins for follow-tags and targets the same short branch',
      () async {
    run(['config', 'remote.pushDefault', 'origin']);
    run(['config', 'branch.main.pushRemote', 'backup']);
    run(['update-ref', 'refs/remotes/origin/stable', base]);
    run(['branch', '--set-upstream-to=origin/stable', 'main']);
    run(['tag', '-a', 'v1', '-m', 'tag', tip]);
    final followed = await plan(followTags: true);
    expect(followed.remote.name, 'backup');
    expect(followed.branch, 'main');
    expect(await git.push(followed, current: current), isTrue);
    expect(ref(backup, 'heads/main'), tip);
    expect(ref(backup, 'heads/stable'), isEmpty);
    expect(ref(backup, 'tags/v1'), ref(root, 'tags/v1'));
    expect(ref(origin, 'heads/main'), base);
    expect(ref(origin, 'tags/v1'), isEmpty);
    expect((await git.readStatus()).tracking.ahead, 1);
    intact();
  });

  test(
      'tag mutation invalidates the selected set; conflicting remote tag is never overwritten',
      () async {
    run(['tag', 'v1', base]);
    final stale = await plan(tags: true);
    run(['tag', '-f', 'v1', tip]);
    await expectLater(
        git.push(stale, current: current), throwsA(isA<GitError>()));
    expect(ref(origin, 'tags/v1'), isEmpty);
    run(['update-ref', 'refs/tags/v1', base], cwd: origin);
    await expectLater(
        git.push(await plan(tags: true), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'tag rejection', 'tagConflict')));
    expect(ref(origin, 'tags/v1'), base);
    expect(ref(origin, 'heads/main'), base);
    expect(writes, isEmpty);
    intact();
  });

  test('non-fast-forward preserves both histories and the pending count',
      () async {
    final other = fork(origin);
    run(['update-ref', 'refs/heads/main', other], cwd: origin);
    run(['fetch', '-q', 'origin']);
    final before = (await git.readStatus()).tracking;
    expect([before.ahead, before.behind], [1, 1]);
    await expectLater(
        git.push(await plan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'rejection', 'nonFastForward')));
    expect(ref(origin, 'heads/main'), other);
    expect(ref(backup, 'heads/main'), base);
    final after = (await git.readStatus()).tracking;
    expect([after.ahead, after.behind], [1, 1]);
    expect(output.rows.where((r) => r.command == 'push'), hasLength(1));
    expect(writes, isEmpty);
    intact();
  });

  test('remote pre-receive rejection is redacted, no forced retry', () async {
    final hook = File(p.join(origin, 'hooks', 'pre-receive'))
      ..writeAsStringSync('#!/bin/sh\necho fixture-leak >&2\nexit 1\n');
    if (!Platform.isWindows) {
      expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
    }
    await expectLater(
        git.push(await plan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'hook', 'hookRejected')
            .having((e) => e.message, 'redacted',
                isNot(contains('fixture-leak')))));
    expect(ref(origin, 'heads/main'), base);
    expect((await git.readStatus()).tracking.ahead, 1);
    expect(output.rows.where((r) => r.command == 'push'), hasLength(1));
    expect(writes, isEmpty);
    intact();
  });

  test('cancelled or stale HEAD never dispatches a different commit', () async {
    final old = await plan();
    await expectLater(
        git.push(old, current: () => false), throwsA(isA<GitError>()));
    expect(output.rows.where((r) => r.command == 'push'), isEmpty);
    final next =
        run(['commit-tree', 'HEAD^{tree}', '-p', 'HEAD', '-m', 'later']);
    run(['update-ref', 'refs/heads/main', next]);
    await expectLater(
        git.push(old, current: current), throwsA(isA<GitError>()));
    expect(ref(root, 'heads/main'), next);
    expect(ref(origin, 'heads/main'), base);
    expect(ref(backup, 'heads/main'), base);
    expect(writes, isEmpty);
  });
}
