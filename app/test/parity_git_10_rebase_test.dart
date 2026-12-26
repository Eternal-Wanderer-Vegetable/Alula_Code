import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const branch = 'refs/heads/onto';
  const remote = 'refs/remotes/origin/onto';
  const a = '一 CANARY 😀.txt', b = '二.txt';
  const firstMessage = '第一步 CANARY 😀', secondMessage = '第二步 👋';
  late String root, base, onto, first, second;
  late GitCli git;
  late AlulaGitRunner commands;
  late GitOutput output;
  File file(String name, [String? dir]) => File(p.join(dir ?? root, name));
  GitCli open(String path) =>
      GitCli(root: path, commands: commands, output: output);
  String run(List<String> args, {String? dir}) {
    final result = Process.runSync('git', args,
        workingDirectory: dir ?? root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String ref, [String? dir]) =>
      run(['rev-parse', '--verify', ref], dir: dir);
  String commit(String message) {
    run(['add', '-A']);
    run(['commit', '-qm', message]);
    return oid('HEAD');
  }

  Future<GitReferenceCatalog> catalog(GitCli client) async {
    final reader = GitCommitDetails(client);
    try {
      return await reader.referenceCatalog();
    } finally {
      reader.close();
    }
  }

  GitRefChoice pick(GitReferenceCatalog list, String id) =>
      list.rows.singleWhere((item) => item.ref.id == id);
  Future<GitRebaseOutcome> start(GitCli client, [String id = branch]) async {
    final list = await catalog(client);
    return client.rebaseReference(list, pick(list, id), current: () => true);
  }

  Future<GitRebaseOutcome> resume(GitCli client, String expected) =>
      client.rebaseContinueChecked(expectedHead: expected, current: () => true);
  final refused = throwsA(isA<GitError>()
      .having((e) => e.message, 'redacted', isNot(contains('CANARY'))));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-rebase-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = (Directory(p.join(temp.resolveSymbolicLinksSync(), 'repo'))
          ..createSync())
        .path;
    run(['init', '-q', '-b', 'main']);
    for (final setting in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'tag.gpgSign': 'false',
      'core.autocrlf': 'false',
      'rebase.backend': 'merge',
      'rebase.autoStash': 'true',
      'rebase.updateRefs': 'false',
      'rerere.enabled': 'false',
    }.entries) {
      run(['config', '--local', setting.key, setting.value]);
    }
    for (final name in [a, b]) {
      file(name).writeAsStringSync('base\n');
    }
    base = commit('base');
    run(['checkout', '-qb', 'onto']);
    for (final name in [a, b]) {
      file(name).writeAsStringSync('target\n');
    }
    onto = commit('target');
    run(['update-ref', remote, onto]);
    run(['checkout', '-q', 'main']);
    file(a).writeAsStringSync('first\n');
    first = commit(firstMessage);
    file(b).writeAsStringSync('second\n');
    second = commit(secondMessage);
    commands = AlulaGitRunner(AlulaCore.load());
    output = GitOutput()
      ..configure(['rebase', 'log', 'add', 'status', 'rev-parse']);
    git = open(root);
    addTearDown(commands.close);
    addTearDown(output.dispose);
    addTearDown(() {
      expect(output.running, isEmpty);
      final log = [
        output.exportDiagnostics(),
        ...output.rows.map((r) => r.text)
      ].join('\n');
      expect(log, isNot(contains('CANARY')));
      expect(log, isNot(contains(root)));
    });
  });

  Future<void> resolve(GitCli client, int number) async {
    final name = number == 1 ? a : b;
    final before = await client.readStatus();
    final tracking = before.tracking;
    expect(tracking.operation, GitInProgress.rebase);
    expect(tracking.operationHead, number == 1 ? first : second);
    expect(tracking.rebaseMessage, number == 1 ? firstMessage : secondMessage);
    expect(tracking.rebaseProgress, '$number/2');
    expect(tracking.rebasePending, isFalse);
    expect(before.entries.where((e) => e.isConflict).single.path, name);
    final snapshot = await client.mergeSnapshot(name);
    expect(snapshot.input1.text, 'target\n');
    expect(snapshot.input2.text, number == 1 ? 'first\n' : 'second\n');
    final bytes = utf8.encode('resolution $number\n');
    file(name, client.root).writeAsBytesSync(bytes);
    final done = await client.completeMerge(snapshot,
        savedBytes: bytes, current: () => true);
    expect(done.remainingConflicts, 0);
  }

  test('successive conflicts survive reopening and replay in original order',
      () async {
    final loose = file('untracked')..writeAsStringSync('keep');
    expect(await start(git), GitRebaseOutcome.conflicts);
    expect(oid('HEAD'), onto);
    await expectLater(resume(git, first), refused);
    await resolve(git, 1);
    final marker = file('.git/REBASE_HEAD');
    expect(
        await git.rebaseContinueChecked(
            expectedHead: first,
            current: () =>
                marker.existsSync() &&
                marker.readAsStringSync().trim() == first),
        GitRebaseOutcome.conflicts);
    final reopened = open(root);
    await expectLater(resume(reopened, first), refused);
    await resolve(reopened, 2);
    expect(await resume(reopened, second), GitRebaseOutcome.completed);
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(oid('HEAD~2'), onto);
    expect(run(['log', '--reverse', '--format=%s', '$onto..HEAD']),
        '$firstMessage\n$secondMessage');
    expect(file(a).readAsStringSync(), 'resolution 1\n');
    expect(file(b).readAsStringSync(), 'resolution 2\n');
    expect(loose.readAsStringSync(), 'keep');
    expect((await reopened.operationState()).operation, isNull);
    expect(await reopened.status(hideUntracked: true), isEmpty);
  });

  test('linked worktree can abort at the second step and restore both commits',
      () async {
    final path = p.join(p.dirname(root), '另一个 worktree');
    run(['worktree', 'add', '-qb', 'linked', path, 'main']);
    final linked = open(path);
    expect(await start(linked, remote), GitRebaseOutcome.conflicts);
    await resolve(linked, 1);
    expect(await resume(linked, first), GitRebaseOutcome.conflicts);
    expect((await linked.operationState()).rebaseProgress, '2/2');
    expect((await git.operationState()).operation, isNull);
    expect(oid('HEAD'), second);
    await linked.abortOperation(GitInProgress.rebase,
        expectedHead: second, current: () => true);
    expect(run(['symbolic-ref', 'HEAD'], dir: path), 'refs/heads/linked');
    expect(oid('HEAD', path), second);
    expect(file(a, path).readAsStringSync(), 'first\n');
    expect(file(b, path).readAsStringSync(), 'second\n');
    expect((await linked.operationState()).rebaseProgress, isNull);
    expect(await linked.status(), isEmpty);
    await expectLater(resume(linked, second), refused);
  });

  test('clean replay onto remote ref keeps the branch and the selected base',
      () async {
    run(['checkout', '-qb', 'clean', base]);
    file('extra').writeAsStringSync('extra\n');
    commit('extra');
    expect(await start(git, remote), GitRebaseOutcome.completed);
    expect(oid('HEAD^'), onto);
    expect(oid(remote), onto);
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/clean');
    expect(run(['log', '-1', '--format=%s']), 'extra');
  });

  test('tracked worktree and index edits are preserved without auto-stashing',
      () async {
    file(a).writeAsStringSync('dirty\n');
    await expectLater(start(git), refused);
    run(['add', '--', a]);
    final index = run(['ls-files', '--stage', '-z']);
    await expectLater(start(git), refused);
    expect(run(['ls-files', '--stage', '-z']), index);
    expect(oid('HEAD'), second);
    expect(file(a).readAsStringSync(), 'dirty\n');
    expect(run(['stash', 'list']), isEmpty);
    expect(output.rows.any((row) => row.command == 'rebase'), isFalse);
  });

  test('tag, cancelled, moved, wrong owner and unborn selections are refused',
      () async {
    run(['tag', 'onto', onto]);
    final list = await catalog(git);
    final item = pick(list, branch);
    await expectLater(start(git, 'refs/tags/onto'), refused);
    await expectLater(
        git.rebaseReference(list, item, current: () => false), refused);
    await expectLater(
        open(p.dirname(root)).rebaseReference(list, item, current: () => true),
        refused);
    run(['update-ref', branch, base]);
    await expectLater(
        git.rebaseReference(list, item, current: () => true), refused);
    expect(oid('HEAD'), second);
    run(['symbolic-ref', 'HEAD', 'refs/heads/unborn']);
    await expectLater(start(git), refused);
    expect(output.rows.any((row) => row.command == 'rebase'), isFalse);
  });

  test(
      'incomplete rebase blocks ordinary commits and malformed progress is omitted',
      () async {
    final state = Directory(p.join(root, '.git', 'rebase-apply'))..createSync();
    final tracking = (await git.readStatus()).tracking;
    expect(tracking.operation, isNull);
    expect(tracking.rebasePending, isTrue);
    await expectLater(start(git), refused);
    await expectLater(resume(git, first), refused);
    await expectLater(
        git.commit('blocked', allowEmpty: true),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'native guard', 'writeChanged')));
    expect(oid('HEAD'), second);
    file('.git/REBASE_HEAD').writeAsStringSync('$first\n');
    final next = file('next', state.path)..writeAsStringSync('1\n');
    file('last', state.path).writeAsStringSync('2\n');
    expect((await git.operationState()).rebaseProgress, '1/2');
    for (final text in ['0', '3', '-1', '1x', '1\n2', '9' * 129]) {
      next.writeAsStringSync('$text\n');
      final current = await git.operationState();
      expect(current.operation, GitInProgress.rebase);
      expect(current.rebaseProgress, isNull);
      expect(current.rebasePending, isFalse);
    }
  });
}
