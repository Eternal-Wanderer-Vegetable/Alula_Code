import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

/// One-shot failures at the client boundary. All other requests still go to
/// the native supervisor, scoped to temporary local repositories.
class _InterruptedGitRunner extends AlulaGitRunner {
  _InterruptedGitRunner(super.core);

  bool dropBeforePush = false, dropAfterPush = false;
  bool failVerification = false, failFetch = false;
  int pushes = 0, queries = 0, fetches = 0;
  bool privateReads = true;

  @override
  Future<GitExecution> execute(
    String executable,
    String root,
    List<String> args, {
    bool binaryOutput = false,
    bool logStdout = false,
    bool nonInteractive = false,
    String? retryStamp,
    void Function(void Function())? onStarted,
    GitCloneControl? cloneControl,
    Future<String?> Function(String)? edit,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final push = args.first == 'push';
    if (push) {
      ++pushes;
      if (dropBeforePush) {
        dropBeforePush = false;
        throw const GitRunFailure('writeUnknown');
      }
    } else if (args.first == 'ls-remote' && args.length == 7) {
      ++queries;
      privateReads &= nonInteractive && !logStdout;
      if (failVerification) {
        failVerification = false;
        throw const GitRunFailure('timeout');
      }
    } else if (args.first == 'fetch') {
      ++fetches;
      if (failFetch) {
        failFetch = false;
        throw const GitRunFailure('timeout');
      }
    }
    final result = await super.execute(executable, root, args,
        binaryOutput: binaryOutput,
        logStdout: logStdout,
        nonInteractive: nonInteractive,
        retryStamp: retryStamp,
        onStarted: onStarted,
        cloneControl: cloneControl,
        edit: edit,
        timeout: timeout);
    if (push && dropAfterPush && result.exitCode == 0) {
      dropAfterPush = false;
      throw const GitRunFailure('writeUnknown');
    }
    return result;
  }
}

void main() {
  late String root, origin, base, tip, index;
  late GitCli git;
  late GitOutput output;
  late _InterruptedGitRunner runner;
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

  String ref(String name, {String? repo}) =>
      run(['for-each-ref', '--format=%(objectname)', 'refs/$name'], cwd: repo);

  String bare(String name) {
    final path = p.join(p.dirname(root), '中断 $name 😀.git');
    run(['clone', '-q', '--bare', '--local', '--no-hardlinks', '--', '.', path],
        cwd: name == 'origin' ? root : origin);
    return path;
  }

  Future<GitPushPlan> plan() async => git.planPush(await git.remotes());

  Future<GitPushInterrupted> interrupted(Future<void> operation) async {
    try {
      await operation;
    } on GitPushInterrupted catch (error) {
      expect(error.retryStamp, isNull);
      expect(error.toString(), isNot(contains(origin)));
      expect(error.toString(), isNot(contains(tip)));
      expect(output.running, isEmpty);
      expect(runner.pushes, 1);
      return error;
    }
    fail('expected a lost acknowledgement');
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-interrupt-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    run(['config', 'pull.rebase', 'false']);
    final note = File(p.join(root, 'note'))..writeAsStringSync('base\r\n');
    run(['add', 'note']);
    run(['commit', '-qm', 'base']);
    base = ref('heads/main');
    origin = bare('origin');
    run(['remote', 'add', 'origin', origin]);
    run(['update-ref', 'refs/remotes/origin/main', base]);
    run(['branch', '--set-upstream-to=origin/main', 'main']);
    note.writeAsStringSync('commit\r\n');
    run(['commit', '-qam', 'local']);
    tip = ref('heads/main');
    note.writeAsStringSync('暂存 😀\r\n');
    run(['add', 'note']);
    index = run(['ls-files', '--stage', '-z']);
    note.writeAsStringSync('修改 😀\r\n');
    runner = _InterruptedGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    output = GitOutput()
      ..configure(['push', 'fetch', 'ls-remote', 'config --get-regexp']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: runner, output: output);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows.every((row) => row.stdout == null), isTrue);
      expect(runner.privateReads, isTrue);
      final report = output.exportDiagnostics();
      expect(report, isNot(contains('中断 origin')));
      expect(report, isNot(contains('中断 backup')));
      expect(report, isNot(contains(tip)));
      expect(ref('heads/main'), tip);
      expect(run(['ls-files', '--stage', '-z']), index);
      expect(note.readAsStringSync(), '修改 😀\r\n');
      expect(File(p.join(root, '.git', 'index.lock')).existsSync(), isFalse);
      for (final directory in [origin, p.join(root, '.git')]) {
        expect(
            Directory(p.join(directory, 'refs'))
                .listSync(recursive: true)
                .where((entry) => entry.path.endsWith('.lock')),
            isEmpty);
      }
    });
  });

  test(
      'lost before receipt, even an apparently current tracking ref cannot prove success',
      () async {
    run(['update-ref', 'refs/remotes/origin/main', tip]);
    runner.dropBeforePush = true;
    final error = await interrupted(git.push(await plan(), current: current));
    expect(error.diagnostic, 'pushNotVerified');
    expect(error.verification, GitPushVerification.differs);
    expect(error.check!.head, tip);
    expect(error.check!.branch, 'main');
    expect(ref('heads/main', repo: origin), base);
    expect(ref('remotes/origin/main'), tip);
    expect(runner.queries, 1);
    expect(output.rows.where((r) => r.command == 'push').single.message,
        contains('写入结果不明'));

    // A distinct user action obtains a fresh plan; verification never writes.
    expect(await git.push(await plan(), current: current), isTrue);
    expect([runner.pushes, runner.queries], [2, 1]);
    expect(ref('heads/main', repo: origin), tip);
  });

  test(
      'lost after receipt checks the actual push URL and explicit destination once',
      () async {
    final backup = bare('backup');
    const branch = 'feature/中文-😀';
    run(['config', 'remote.origin.pushurl', backup]);
    run(['tag', '-a', 'release', '-m', 'annotated']);
    final catalog = await git.remotes();
    final selected = await git.planPush(catalog,
        remote: catalog.entries.single, branch: branch, followTags: true);
    runner.dropAfterPush = true;
    final error = await interrupted(git.push(selected, current: current));
    expect(error.verification, GitPushVerification.matches);
    expect(error.diagnostic, 'pushVerified');
    expect(error.check!.remoteName, 'origin');
    expect(error.check!.branch, branch);
    expect(error.check!.root, root);
    expect(ref('heads/$branch', repo: backup), tip);
    expect(error.message, contains('另行核对附注标签'));
    expect(ref('tags/release', repo: backup), ref('tags/release'));
    expect(ref('heads/$branch', repo: origin), isEmpty);
    expect(ref('heads/main', repo: origin), base);
    expect(runner.queries, 1);
    expect(
        output.rows.where((r) => r.command == 'ls-remote').single.state, '成功');
  });

  test('an unadvertised result cannot establish whether the push succeeded',
      () async {
    run(['config', 'uploadpack.hideRefs', 'refs/heads/main'], cwd: origin);
    runner.dropAfterPush = true;
    final error = await interrupted(git.push(await plan(), current: current));
    expect(error.verification, GitPushVerification.unknown);
    expect(runner.queries, 1);
    expect(
        output.rows.where((r) => r.command == 'ls-remote').single.state, '成功');
    expect(ref('heads/main', repo: origin), tip);
  });

  test(
      'verification timeout stays unknown, a reopened client can recheck without a push',
      () async {
    runner.dropAfterPush = true;
    runner.failVerification = true;
    final error = await interrupted(git.push(await plan(), current: current));
    expect(error.diagnostic, 'pushUnknown');
    expect(error.verification, GitPushVerification.unknown);
    expect(runner.queries, 1);
    expect(ref('heads/main', repo: origin), tip);
    runner.close();
    run(['update-ref', 'refs/remotes/origin/main', base]);
    final next = _InterruptedGitRunner(AlulaCore.load());
    addTearDown(next.close);
    final reopened = GitCli(root: root, commands: next, output: output);
    expect(await reopened.verifyPush(error.check!, current: current),
        GitPushVerification.matches);
    expect([next.queries, next.pushes, next.privateReads], [1, 0, true]);
    expect(ref('remotes/origin/main'), base);
    expect((await reopened.readStatus()).tracking.ahead, 1);
  });

  test('a stale owner or changed config cannot redirect a readback', () async {
    runner.dropBeforePush = true;
    runner.failVerification = true;
    final error = await interrupted(git.push(await plan(), current: current));
    final check = error.check!;
    final other = GitCli(root: origin, commands: runner);
    expect(await other.verifyPush(check, current: current),
        GitPushVerification.unknown);
    expect(await git.verifyPush(check, current: () => false),
        GitPushVerification.unknown);
    final backup = bare('backup');
    run(['config', 'remote.origin.pushurl', backup]);
    expect(await git.verifyPush(check, current: current),
        GitPushVerification.unknown);
    expect([runner.pushes, runner.queries], [1, 1]);
    expect(ref('heads/main', repo: origin), base);
    expect(ref('heads/main', repo: backup), base);
  });

  test('sync preserves successful pull and a lost push acknowledgement',
      () async {
    runner.dropAfterPush = true;
    final selected = await git.planSync(await git.remotes());
    final error = await interrupted(git.sync(selected, current: current));
    expect(error.message, startsWith('拉取已完成。'));
    expect(error.verification, GitPushVerification.matches);
    expect(ref('heads/main', repo: origin), tip);
    expect(
        output.rows
            .map((row) => row.command)
            .where(const {'pull', 'push', 'ls-remote'}.contains),
        ['pull', 'push', 'ls-remote']);
  });

  test('lease-protected push does not relax or replay after an interruption',
      () async {
    final selected = await git.planForcePush(await git.remotes(),
        allowForcePush: true, useForcePushIfIncludes: false);
    runner.dropBeforePush = true;
    final error = await interrupted(git.forcePush(selected, current: current));
    expect(error.verification, GitPushVerification.differs);
    expect(ref('heads/main', repo: origin), base);
    expect(runner.queries, 1);
  });

  test('publication with a lost response cannot certify a changed local config',
      () async {
    run(['branch', '--unset-upstream']);
    final catalog = await git.remotes();
    final selected = await git.planPublish(catalog, catalog.entries.single);
    runner.dropAfterPush = true;
    final error = await interrupted(git.publish(selected, current: current));
    expect(error.verification, GitPushVerification.unknown);
    expect(error.message, contains('本地上游'));
    expect(runner.queries, 0);
    expect(ref('heads/main', repo: origin), tip);
    expect((await git.readStatus()).tracking.upstream, 'origin/main');
  });

  test('a tag-only push is never certified from a branch', () async {
    run(['tag', 'release', tip]);
    final selected = await git.planPush(await git.remotes(), tags: true);
    runner.dropAfterPush = true;
    final error = await interrupted(git.push(selected, current: current));
    expect(error.check, isNull);
    expect(error.verification, GitPushVerification.unknown);
    expect(runner.queries, 0);
    expect(ref('tags/release', repo: origin), tip);
    expect(ref('heads/main', repo: origin), base);
  });

  test(
      'fetch timeout clears progress and a fresh explicit fetch updates tracking once',
      () async {
    final next = run(
        ['commit-tree', '$base^{tree}', '-p', base, '-m', 'incoming'],
        cwd: origin);
    run(['update-ref', 'refs/heads/main', next], cwd: origin);
    Future<GitFetchResult> fetch() async {
      final catalog = await git.remotes();
      return (await git.fetchRemotes(catalog, catalog.entries,
              current: current))
          .single;
    }

    runner.failFetch = true;
    final first = await fetch();
    expect(first.ok, isFalse);
    expect(first.message, contains('超时'));
    expect(first.message, contains('部分引用可能已更新'));
    expect(runner.fetches, 1);
    expect(output.running, isEmpty);
    expect(ref('remotes/origin/main'), base);
    expect((await fetch()).ok, isTrue);
    expect([runner.fetches, runner.pushes], [2, 0]);
    expect(ref('remotes/origin/main'), next);
    expect(ref('heads/main', repo: origin), next);
  });
}
