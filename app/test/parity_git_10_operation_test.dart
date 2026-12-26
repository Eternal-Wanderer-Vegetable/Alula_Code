import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const name = '冲突 CANARY.txt';
  const replay = '重放 CANARY 😀\n\n原提交正文';
  const pick = '挑选 CANARY 👋';
  late String root, original, topic;
  late GitCli client;
  late AlulaGitRunner commands;
  late GitOutput output;
  File marker(String name) => File(p.join(root, '.git', name));
  String git(List<String> args, {String? cwd, int exit = 0}) {
    final result = Process.runSync('git', args,
        workingDirectory: cwd ?? root, stdoutEncoding: utf8);
    expect(result.exitCode, exit, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  void stage(String text) {
    File(p.join(root, name)).writeAsStringSync('$text\n');
    git(['add', '--', name]);
  }

  String commit(String message) {
    stage(message);
    git(['commit', '-qm', message]);
    return git(['rev-parse', 'HEAD']);
  }

  Future<void> check(GitCli git, GitInProgress? expected, String? head,
      {bool conflicts = false, String? message}) async {
    final status = await git.readStatus();
    final tracking = status.tracking;
    expect(status.entries.any((e) => e.isConflict), conflicts);
    expect(tracking.operation, expected);
    expect(tracking.merging, expected == GitInProgress.merge);
    expect(tracking.cherryPicking, expected == GitInProgress.cherryPick);
    expect(tracking.rebasing, expected == GitInProgress.rebase);
    expect(tracking.operationHead, head);
    expect(tracking.rebaseMessage, message);
    final progress = expected == GitInProgress.rebase ? '1/1' : null;
    expect(tracking.rebaseProgress, progress);
    expect(tracking.rebasePending, isFalse);
    expect(await git.operationState(), (
      operation: expected,
      head: head,
      rebaseMessage: message,
      rebaseProgress: progress,
      rebasePending: false,
    ));
  }

  final refused = throwsA(isA<GitError>()
      .having((e) => e.message, 'redacted', isNot(contains('CANARY'))));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-operation-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = (Directory(p.join(temp.resolveSymbolicLinksSync(), 'primary'))
          ..createSync())
        .path;
    git(['init', '-q', '-b', 'main']);
    for (final setting in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'core.autocrlf': 'false',
      'rerere.enabled': 'false',
    }.entries) {
      git(['config', '--local', setting.key, setting.value]);
    }
    commit('base');
    git(['checkout', '-qb', 'topic']);
    topic = commit(pick);
    git(['checkout', '-q', 'main']);
    original = commit(replay);
    commands = AlulaGitRunner(AlulaCore.load());
    output = GitOutput()
      ..configure(['rebase', 'merge', 'cherry-pick', 'commit', 'log']);
    client = GitCli(root: root, commands: commands, output: output);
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

  test('merge becomes ready for ordinary commit and then expires', () async {
    await check(client, null, null);
    git(['merge', 'topic'], exit: 1);
    await check(client, GitInProgress.merge, topic, conflicts: true);
    final message = await client.commitTemplate(automatic: true);
    expect(message, contains('topic'));
    stage('resolution');
    await check(client, GitInProgress.merge, topic);
    await client.commit(message!);
    await check(client, null, null);
    expect(git(['rev-parse', 'HEAD^2']), topic);
    await expectLater(
        client.abortOperation(GitInProgress.merge,
            expectedHead: topic, current: () => true),
        refused);
  });

  test('cherry-pick uses the picked message and only accepts a matching abort',
      () async {
    git(['cherry-pick', topic], exit: 1);
    await check(client, GitInProgress.cherryPick, topic, conflicts: true);
    expect(await client.commitTemplate(automatic: true), pick);
    stage('chosen');
    await check(client, GitInProgress.cherryPick, topic);
    for (final (operation, head, live) in [
      (GitInProgress.merge, topic, true),
      (GitInProgress.cherryPick, original, true),
      (GitInProgress.cherryPick, topic, false)
    ]) {
      await expectLater(
          client.abortOperation(operation,
              expectedHead: head, current: () => live),
          refused);
    }
    expect(marker('CHERRY_PICK_HEAD').existsSync(), isTrue);
    await client.abortOperation(GitInProgress.cherryPick,
        expectedHead: topic, current: () => true);
    await check(client, null, null);
    expect(git(['rev-parse', 'HEAD']), original);
    expect(git(['status', '--porcelain']), isEmpty);
  });

  test('rebase reads the original commit, fails unresolved and continues once',
      () async {
    git(['rebase', '--merge', 'topic'], exit: 1);
    expect(git(['rev-parse', 'HEAD']), topic);
    await check(client, GitInProgress.rebase, original,
        conflicts: true, message: replay);
    Future<void> resume() =>
        client.rebaseContinue(expectedHead: original, current: () => true);
    await expectLater(resume(), refused);
    await check(client, GitInProgress.rebase, original,
        conflicts: true, message: replay);
    stage('resolved');
    await check(client, GitInProgress.rebase, original, message: replay);
    await resume();
    await check(client, null, null);
    expect(git(['rev-parse', 'HEAD^']), topic);
    expect(git(['log', '-1', '--format=%B']), replay);
    await expectLater(resume(), refused);
  });

  test('linked rebase and primary merge have independent metadata and aborts',
      () async {
    final path = p.join(p.dirname(root), '附加 worktree');
    git(['worktree', 'add', '-qb', 'linked', path, 'main']);
    final linked = GitCli(root: path, commands: commands, output: output);
    git(['merge', 'topic'], exit: 1);
    await check(linked, null, null);
    git(['rebase', '--merge', 'topic'], cwd: path, exit: 1);
    await check(linked, GitInProgress.rebase, original,
        conflicts: true, message: replay);
    await check(client, GitInProgress.merge, topic, conflicts: true);
    await linked.abortOperation(GitInProgress.rebase,
        expectedHead: original, current: () => true);
    await check(linked, null, null);
    await check(client, GitInProgress.merge, topic, conflicts: true);
    await client.abortOperation(GitInProgress.merge,
        expectedHead: topic, current: () => true);
    await check(client, null, null);
  });

  test('external completion and changed operation head invalidate old actions',
      () async {
    git(['cherry-pick', topic], exit: 1);
    final state = await client.operationState();
    git(['cherry-pick', '--abort']);
    await expectLater(
        client.abortOperation(state.operation!,
            expectedHead: state.head!, current: () => true),
        refused);
    git(['cherry-pick', topic], exit: 1);
    await expectLater(
        client.abortOperation(state.operation!, expectedHead: state.head!,
            current: () {
          if (output.running.any((op) => op.command == 'cherry-pick')) {
            marker('CHERRY_PICK_HEAD').writeAsStringSync('$original\n');
          }
          return true;
        }),
        refused);
    expect((await client.operationState()).head, original);
    expect(git(['ls-files', '-u']), isNotEmpty);
  });

  test('rebase requires a state directory and a readable commit', () async {
    final head = marker('REBASE_HEAD')..writeAsStringSync('$original\n');
    expect((await client.operationState()).operation, isNull);
    Directory(marker('rebase-apply').path).createSync();
    expect((await client.operationState()).rebaseMessage, replay);
    final blob = git(['rev-parse', 'HEAD:$name']);
    for (final value in ['bad', blob, '0' * 40, '$original${' ' * 129}']) {
      head.writeAsStringSync('$value\n');
      expect((await client.operationState()).operation, isNull);
    }
    head.deleteSync();
    expect((await client.operationState()).operation, isNull);
    marker('MERGE_HEAD').writeAsStringSync('$topic\n$original\n');
    final multi = await client.operationState();
    expect(multi.operation, GitInProgress.merge);
    expect(multi.head, isNull);
  });

  test('automatic messages skip oversize files and links leaving gitdir',
      () async {
    marker('SQUASH_MSG').writeAsStringSync('fallback');
    final message = marker('MERGE_MSG')..writeAsStringSync('x' * 65537);
    expect(await client.commitTemplate(automatic: true), 'fallback');
    if (Platform.isWindows) return;
    message.deleteSync();
    final outside = File(p.join(p.dirname(root), 'outside'))
      ..writeAsStringSync('$topic\n');
    Link(message.path).createSync(outside.path);
    Link(marker('CHERRY_PICK_HEAD').path).createSync(outside.path);
    expect(await client.commitTemplate(automatic: true), 'fallback');
    expect((await client.operationState()).operation, isNull);
  });
}
