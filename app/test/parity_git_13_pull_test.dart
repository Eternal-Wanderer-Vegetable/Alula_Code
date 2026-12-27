import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root, origin, partner, base;
  late File note;
  late GitCli git;
  late GitOutput output;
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
          ...args
        ],
        workingDirectory: cwd ?? root,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String ref(String name) =>
      run(['for-each-ref', '--format=%(objectname)', 'refs/$name']);

  String bare(String name) {
    final path = p.join(p.dirname(root), '拉取 $name 😀.git');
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

  // Create the remote change in a different index and worktree. The client's
  // branch, tracking refs and editable files are untouched until the pull.
  String advance(String repo, String content, {String name = 'note'}) {
    final writer = Directory(p.join(p.dirname(root), 'writer'))..createSync();
    final args = ['--git-dir=$repo', '--work-tree=${writer.path}'];
    run([...args, 'read-tree', 'main'], cwd: writer.path);
    File(p.join(writer.path, name)).writeAsStringSync(content);
    run([...args, 'add', '--', name], cwd: writer.path);
    final tree = run([...args, 'write-tree'], cwd: writer.path);
    final oid =
        run(['commit-tree', tree, '-p', 'main', '-m', 'remote'], cwd: repo);
    run(['update-ref', 'refs/heads/main', oid], cwd: repo);
    return oid;
  }

  String local(String content, {String name = 'note'}) {
    File(p.join(root, name)).writeAsStringSync(content);
    run(['add', '--', name]);
    run(['commit', '-qm', 'local']);
    return ref('heads/main');
  }

  Future<GitPullPlan> plan() async => git.planPull(await git.remotes());

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-pull-');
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
    note = File(p.join(root, 'note'));
    base = local('base\r\n');
    origin = bare('origin');
    partner = bare('partner');
    run(['fetch', '-q', 'origin']);
    run(['branch', '--set-upstream-to=origin/main', 'main']);
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    output = GitOutput()..configure(['config --get-regexp', 'pull', 'fetch']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: runner, output: output);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows, isNotEmpty);
      expect(output.rows.every((row) => row.stdout == null), isTrue);
      final report = output.exportDiagnostics();
      expect(report, isNot(contains('拉取 origin')));
      expect(report, isNot(contains('fixture-leak')));
    });
  });

  test('upstream fast-forward, fetch all with prune, preserve restored edits',
      () async {
    run(['update-ref', 'refs/remotes/partner/old', base]);
    final first = advance(origin, '上游 😀\r\n', name: 'from-origin');
    final second = advance(partner, 'other');
    note.writeAsStringSync('保留 😀\r\n');
    final before = await plan();
    expect(before.localBranch, 'main');
    expect(before.head, base);
    expect(before.remote.name, 'origin');
    expect(before.branch, 'main');
    expect(
        await git.pull(before,
            current: current,
            fetchOnPull: true,
            pruneOnFetch: true,
            autoStash: true),
        GitPullOutcome.success);
    expect(ref('heads/main'), first);
    expect(ref('remotes/origin/main'), first);
    expect(ref('remotes/partner/main'), second);
    expect(ref('remotes/partner/old'), isEmpty);
    expect(run(['rev-parse', 'HEAD^']), base);
    expect(File(p.join(root, 'from-origin')).readAsStringSync(), '上游 😀\r\n');
    expect(note.readAsStringSync(), '保留 😀\r\n');
    expect(run(['stash', 'list']), isEmpty);
    expect(output.rows.where((row) => row.command == 'pull'), hasLength(1));
  });

  test('no upstream requires an explicit remote and branch, including file URI',
      () async {
    run(['branch', '--unset-upstream']);
    final tip = advance(partner, '远端\r\n');
    run(['update-ref', 'refs/heads/topic/中文', tip], cwd: partner);
    final catalog = await git.remotes();
    final remote = catalog.entries.singleWhere((r) => r.name == 'partner');
    await expectLater(git.planPull(catalog), throwsA(isA<GitError>()));
    await expectLater(git.planPull(catalog, remote: remote, branch: '--force'),
        throwsA(isA<GitError>()));
    expect(ref('heads/main'), base);
    final explicit =
        await git.planPull(catalog, remote: remote, branch: 'topic/中文');
    expect(await git.pull(explicit, current: current), GitPullOutcome.success);
    expect(ref('heads/main'), tip);
    expect(note.readAsStringSync(), '远端\r\n');
    expect((await git.readStatus()).tracking.upstream, isNull);
    expect(ref('remotes/origin/main'), base);
  });

  test('fetch before pull detects equivalent commits and honours cancellation',
      () async {
    final remote = advance(origin, 'equivalent\r\n');
    final mine = local('equivalent\r\n');
    expect(mine, isNot(remote));
    var warned = false;
    final result = await git.pull(await plan(),
        current: current, fetchOnPull: true, confirmRebased: () async {
      warned = true;
      return false;
    });
    expect(result, GitPullOutcome.cancelled);
    expect(warned, isTrue);
    expect(ref('heads/main'), mine);
    expect(ref('remotes/origin/main'), remote);
    expect(run(['status', '--porcelain']), isEmpty);
    expect(output.rows.where((row) => row.command == 'pull'), isEmpty);
  });

  test('Git progress cancels the preliminary fetch before any integration',
      () async {
    final next = advance(origin, 'incoming\r\n');
    note.writeAsStringSync('本地编辑 😀\r\n');
    final index = run(['ls-files', '--stage', '-z']);
    var cancelled = 0;
    void cancelFetch() {
      final request = output.running
          .where((op) => op.command == 'fetch' && op.cancellable)
          .firstOrNull;
      if (request == null) return;
      ++cancelled;
      request.cancel();
    }

    output.addListener(cancelFetch);
    final result = await git.pull(await plan(),
        current: current, fetchOnPull: true, autoStash: true);
    output.removeListener(cancelFetch);
    expect(result, GitPullOutcome.cancelled);
    expect(cancelled, 1);
    expect(output.rows.where((row) => row.command == 'fetch'), hasLength(1));
    expect(output.rows.where((row) => row.command == 'pull'), isEmpty);
    expect(ref('heads/main'), base);
    // A cancelled fetch can have published the tracking ref already.
    expect(ref('remotes/origin/main'), anyOf(base, next));
    expect(run(['ls-files', '--stage', '-z']), index);
    expect(note.readAsStringSync(), '本地编辑 😀\r\n');
    expect(run(['stash', 'list']), isEmpty);

    // Pull owns the index, working files and possibly an autostash. It
    // cannot safely be killed as if it were a read or an ordinary fetch.
    final op = output.begin(root, ['pull', '--no-edit'])!;
    op.started(() => fail('must not interrupt an in-progress integration'));
    expect(op.cancellable, isFalse);
    op.cancel();
    output.detach();
    expect(output.rows.last.message, contains('写入结果不明'));
  });

  for (final rebase in [false, true]) {
    test('diverged pull preserves both histories (rebase=$rebase)', () async {
      final remote = advance(origin, 'upstream\r\n');
      final mine = local('我的更改 😀\r\n', name: 'mine');
      expect(await git.pull(await plan(), current: current, rebase: rebase),
          GitPullOutcome.success);
      final parents = run(['show', '-s', '--format=%P', 'HEAD']);
      expect(parents, rebase ? remote : '$mine $remote');
      expect(note.readAsStringSync(), 'upstream\r\n');
      expect(File(p.join(root, 'mine')).readAsStringSync(), '我的更改 😀\r\n');
      expect(run(['status', '--porcelain']), isEmpty);
    });

    test('overlap leaves a recoverable operation (rebase=$rebase)', () async {
      final remote = advance(origin, 'remote\r\n');
      final mine = local('local\r\n');
      expect(
          await git.pull(await plan(), current: current, rebase: rebase),
          rebase
              ? GitPullOutcome.rebaseConflict
              : GitPullOutcome.mergeConflict);
      final state = await git.readStatus();
      final operation = rebase ? GitInProgress.rebase : GitInProgress.merge;
      expect(state.tracking.operation, operation);
      expect(state.entries.single.isConflict, isTrue);
      expect(run(['show', ':2:note']), rebase ? 'remote' : 'local');
      expect(run(['show', ':3:note']), rebase ? 'local' : 'remote');
      await expectLater(plan(), throwsA(isA<GitError>()));
      await git.abortOperation(operation,
          expectedHead: state.tracking.operationHead!, current: current);
      expect(ref('heads/main'), mine);
      expect(ref('remotes/origin/main'), remote);
      expect(note.readAsStringSync(), 'local\r\n');
      expect(run(['status', '--porcelain']), isEmpty);
    });
  }

  test(
      'dirty refusal preserves index, autostash restoration conflicts stay visible',
      () async {
    final tip = advance(origin, 'incoming\r\n');
    note.writeAsStringSync('dirty 😀\r\n');
    final before = run(['ls-files', '--stage', '-z']);
    await expectLater(
        git.pull(await plan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'dirty', 'dirtyWorkTree')
            .having((e) => e.message, 'action', contains('提交或储藏'))));
    expect(ref('heads/main'), base);
    expect(run(['ls-files', '--stage', '-z']), before);
    expect(note.readAsStringSync(), 'dirty 😀\r\n');
    expect(await git.pull(await plan(), current: current, autoStash: true),
        GitPullOutcome.stashConflict);
    final result = await git.readStatus();
    expect(result.head, tip);
    expect(result.tracking.operation, isNull);
    expect(result.entries.single.isConflict, isTrue);
    expect(run(['show', ':2:note']), 'incoming');
    expect(run(['show', ':3:note']), 'dirty 😀');
    expect(run(['show', 'refs/stash:note']), 'dirty 😀');
  });

  test(
      'tag decisions see only conflicting names, cancel or replace and retry once',
      () async {
    final tip = advance(origin, 'tagged');
    const names = ['release/one', 'v2'];
    for (final name in names) {
      run(['update-ref', 'refs/tags/$name', base]);
      run(['update-ref', 'refs/tags/$name', tip], cwd: origin);
    }
    run(['update-ref', 'refs/tags/untouched', base]);
    var decisions = 0;
    Future<bool> confirm(List<String> tags) async {
      expect(tags, unorderedEquals(names));
      return ++decisions == 2;
    }

    expect(
        await git.pull(await plan(),
            current: current, confirmReplaceTags: confirm),
        GitPullOutcome.cancelled);
    expect(decisions, 1);
    expect(ref('heads/main'), base);
    for (final name in names) {
      expect(ref('tags/$name'), base);
    }
    expect(
        await git.pull(await plan(),
            current: current, confirmReplaceTags: confirm),
        GitPullOutcome.success);
    expect(decisions, 2);
    expect(ref('heads/main'), tip);
    for (final name in names) {
      expect(ref('tags/$name'), tip);
    }
    expect(ref('tags/untouched'), base);
    expect(output.rows.where((r) => r.command == 'pull'), hasLength(3));
    expect(output.rows.where((r) => r.command == 'fetch'), hasLength(1));
  });

  test(
      'changed tags invalidate confirmation and automatic replacement uses a fresh receipt',
      () async {
    final tip = advance(origin, 'tagged');
    run(['update-ref', 'refs/tags/v1', base]);
    run(['update-ref', 'refs/tags/v1', tip], cwd: origin);
    final other =
        run(['commit-tree', 'main^{tree}', '-p', 'main', '-m', 'other']);
    await expectLater(
        git.pull(await plan(), current: current,
            confirmReplaceTags: (tags) async {
          expect(tags, ['v1']);
          run(['update-ref', 'refs/tags/v1', other]);
          return true;
        }),
        throwsA(isA<GitError>()));
    expect(ref('heads/main'), base);
    expect(ref('tags/v1'), other);
    expect(
        await git.pull(await plan(),
            current: current,
            replaceTagsWhenPull: true,
            confirmReplaceTags: (_) =>
                fail('automatic replacement must not prompt')),
        GitPullOutcome.success);
    expect(ref('tags/v1'), tip);
    expect(ref('heads/main'), tip);
  });

  test('disabled pullTags avoids forced collection of conflicting tags',
      () async {
    final tip = advance(origin, 'advance');
    run(['update-ref', 'refs/tags/v1', base]);
    run(['update-ref', 'refs/tags/v1', tip], cwd: origin);
    expect(await git.pull(await plan(), current: current, pullTags: false),
        GitPullOutcome.success);
    expect(ref('heads/main'), tip);
    expect(ref('tags/v1'), base);
  });

  test('pre-checkout updates another tracking branch by fast-forward only',
      () async {
    run(['branch', '--track', 'local-topic', 'origin/main']);
    final tip = advance(origin, 'advance');
    final catalog = await git.remotes();
    expect(
        await git.pullBeforeCheckout(catalog, 'main', base, current: current),
        isFalse);
    expect(
        await git.pullBeforeCheckout(catalog, 'local-topic', base,
            current: current),
        isTrue);
    expect(ref('heads/local-topic'), tip);
    // Rewind the remote, then diverge instead of following the new local tip.
    run(['update-ref', 'refs/heads/main', base], cwd: origin);
    advance(origin, 'other');
    expect(
        await git.pullBeforeCheckout(catalog, 'local-topic', tip,
            current: current),
        isFalse);
    expect(ref('heads/local-topic'), tip);
    expect(ref('heads/main'), base);
    expect(note.readAsStringSync(), 'base\r\n');
  });

  test(
      'stale branch, configuration, cancellation and unavailable remote preserve local edits',
      () async {
    advance(origin, 'advance');
    note.writeAsStringSync('saved\r\n');
    final old = await plan();
    expect(await git.pull(old, current: () => false), GitPullOutcome.cancelled);
    run(['switch', '-qc', 'other']);
    await expectLater(
        git.pull(old, current: current), throwsA(isA<GitError>()));
    run(['switch', '-q', 'main']);
    run(['remote', 'set-url', 'origin', partner]);
    await expectLater(
        git.pull(old, current: current), throwsA(isA<GitError>()));
    run(['remote', 'set-url', 'origin', origin]);
    Directory(origin).renameSync('$origin-offline');
    await expectLater(
        git.pull(await plan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'transport', 'cannotConnect')));
    run([
      'remote',
      'set-url',
      'origin',
      'https://fixture-leak:fixture-leak@code.example/repo.git'
    ]);
    final catalog = await git.remotes();
    expect(catalog.supportsPull(catalog.entries.first), isFalse);
    await expectLater(git.planPull(catalog), throwsA(isA<GitError>()));
    expect(ref('heads/main'), base);
    expect(note.readAsStringSync(), 'saved\r\n');
  });
}
