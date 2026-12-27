import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const branch = 'feature/中文-😀';
  const local = 'refs/heads/$branch';
  const tracking = 'refs/remotes/backup/$branch';
  late String root, origin, backup, base, tip, index;
  late GitCli git;
  late GitOutput output;
  bool current() => true;

  String run(List<String> args, {String? cwd, int exit = 0}) {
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
        stdoutEncoding: utf8,
        environment: {
          'GIT_CONFIG_NOSYSTEM': '1',
          'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
          'GIT_ALLOW_PROTOCOL': 'file',
          'GIT_TERMINAL_PROMPT': '0'
        });
    expect(result.exitCode, exit, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String ref(String repo, String name) =>
      run(['for-each-ref', '--format=%(objectname)', name], cwd: repo);

  String bare(String name) {
    final repo = p.join(p.dirname(root), '远端 $name 😀.git');
    run([
      'clone',
      '-q',
      '--bare',
      '--local',
      '--no-hardlinks',
      '--',
      '.',
      repo
    ]);
    run([
      'remote',
      'add',
      '--',
      name,
      name == 'origin' ? repo : Uri.directory(repo).toString()
    ]);
    return repo;
  }

  void hook(String name, String body) {
    final path = File(p.join(backup, 'hooks', name))
      ..writeAsStringSync('#!/bin/sh\n$body\n');
    if (!Platform.isWindows) {
      expect(Process.runSync('chmod', ['+x', path.path]).exitCode, 0);
    }
  }

  Future<GitPushPlan> plan() async {
    final catalog = await git.remotes();
    return git.planPublish(
        catalog, catalog.entries.singleWhere((r) => r.name == 'backup'));
  }

  void checkUpstream({required bool linked}) {
    final key = 'branch.$branch';
    expect(
        run(['config', '--local', '--get-all', '$key.remote'],
            exit: linked ? 0 : 1),
        linked ? 'backup' : '');
    expect(
        run(['config', '--local', '--get-all', '$key.merge'],
            exit: linked ? 0 : 1),
        linked ? local : '');
    expect(run(['for-each-ref', '--format=%(upstream)', local]),
        linked ? tracking : '');
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-publish-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    final note = File(p.join(root, 'note'))..writeAsStringSync('base\r\n');
    run(['add', 'note']);
    run(['commit', '-qm', 'base']);
    base = ref(root, 'refs/heads/main');
    origin = bare('origin');
    backup = bare('backup');
    run(['switch', '-qc', branch]);
    note.writeAsStringSync('publish\r\n');
    run(['commit', '-qam', 'publish']);
    tip = ref(root, local);
    note.writeAsStringSync('暂存\r\n');
    run(['add', 'note']);
    index = run(['ls-files', '--stage', '-z']);
    note.writeAsStringSync('编辑 😀\r\n');
    File(p.join(root, 'other')).writeAsStringSync('untracked');
    final commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    output = GitOutput()..configure(['push', 'config', 'config --get-regexp']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: commands, output: output);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows.every((row) => row.stdout == null), isTrue);
      expect(output.exportDiagnostics(), isNot(contains('fixture-leak')));
      expect(output.exportDiagnostics(), isNot(contains('file:///')));
      expect(ref(root, local), tip);
      expect(ref(origin, local), isEmpty);
      expect(ref(root, 'refs/remotes/origin/$branch'), isEmpty);
      expect(run(['ls-files', '--stage', '-z']), index);
      expect(note.readAsStringSync(), '编辑 😀\r\n');
      expect(File(p.join(root, 'other')).readAsStringSync(), 'untracked');
    });
  });

  test('publish installs the exact selected upstream and leaves edits alone',
      () async {
    checkUpstream(linked: false);
    await expectLater(
        git.planPush(await git.remotes()),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'publish action', 'noPushUpstream')));
    final selected = await plan();
    expect(selected.head, tip);
    expect(selected.localBranch, branch);
    expect(selected.branch, branch);
    expect(selected.remote.name, 'backup');
    await git.publish(selected, current: current);
    checkUpstream(linked: true);
    expect(ref(backup, local), tip);
    expect(ref(root, tracking), tip);
    final state = await git.readStatus();
    expect(state.head, tip);
    expect(state.branch, branch);
    expect(state.tracking.upstream, 'backup/$branch');
    expect([state.tracking.ahead, state.tracking.behind], [0, 0]);
    expect(output.rows.where((row) => row.command == 'push'), hasLength(1));
    await expectLater(
        plan(),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'tracking', contains('已有上游'))));
    run(['update-ref', '-d', tracking]);
    await expectLater(plan(), throwsA(isA<GitError>()));
    checkUpstream(linked: true);
  });

  test('cancel, same-tip branch switch and detached HEAD cannot publish',
      () async {
    final selected = await plan();
    await expectLater(
        git.publish(selected, current: () => false), throwsA(isA<GitError>()));
    expect(output.rows.where((row) => row.command == 'push'), isEmpty);
    run(['switch', '-qc', 'elsewhere']);
    await expectLater(
        git.publish(selected, current: current), throwsA(isA<GitError>()));
    run(['switch', '-q', '--detach']);
    await expectLater(plan(), throwsA(isA<GitError>()));
    expect(ref(backup, local), isEmpty);
    expect(ref(backup, 'refs/heads/elsewhere'), isEmpty);
    checkUpstream(linked: false);
  });

  test('a conflicting namesake cannot be overwritten or recorded as upstream',
      () async {
    final other = run(
        ['commit-tree', '$base^{tree}', '-p', base, '-m', 'different'],
        cwd: backup);
    run(['update-ref', local, other], cwd: backup);
    await expectLater(
        git.publish(await plan(), current: current),
        throwsA(isA<GitError>().having(
            (e) => e.diagnostic, 'non-fast-forward', 'nonFastForward')));
    expect(ref(backup, local), other);
    expect(ref(root, tracking), isEmpty);
    checkUpstream(linked: false);
    expect((await git.readStatus()).tracking.upstream, isNull);
    expect(output.rows.where((row) => row.command == 'push'), hasLength(1));
  });

  test('remote pre-receive denial leaves the branch unpublished', () async {
    hook('pre-receive', 'echo fixture-leak >&2\nexit 1');
    await expectLater(
        git.publish(await plan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'remote rejection', 'hookRejected')
            .having((e) => e.message, 'redaction',
                isNot(contains('fixture-leak')))));
    expect(ref(backup, local), isEmpty);
    expect(ref(root, tracking), isEmpty);
    checkUpstream(linked: false);
  });

  test(
      'a lock introduced after acceptance reports partial completion without retry',
      () async {
    // Receive hooks run in the temporary bare repository, next to client.
    hook('post-receive', 'printf locked > ../client/.git/config.lock');
    await expectLater(
        git.publish(await plan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'partial publication',
                'publicationIncomplete')
            .having((e) => e.message, 'what succeeded', contains('远端已接受'))));
    expect(
        File(p.join(root, '.git', 'config.lock')).readAsStringSync(), 'locked');
    expect(ref(backup, local), tip);
    checkUpstream(linked: false);
    expect(output.rows.where((row) => row.command == 'push'), hasLength(1));
  });
}
