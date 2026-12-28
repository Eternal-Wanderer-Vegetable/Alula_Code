import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

class _InitRunner extends AlulaGitRunner {
  _InitRunner(super.core);
  final writes = <List<String>>[];
  bool denyWrite = false, failStatus = false;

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
    if (args.first == 'init') {
      writes.add(args);
      expect(logStdout, isFalse);
      expect(nonInteractive, isTrue);
      if (denyWrite) {
        return (
          pid: 0,
          exitCode: 128,
          stdout: '',
          diagnostic: 'permission',
          stdoutPreview: null,
          retryStamp: null
        );
      }
    }
    if (failStatus && args.contains('status')) {
      throw const GitRunFailure('outputLimit');
    }
    return super.execute(executable, root, args,
        binaryOutput: binaryOutput,
        logStdout: logStdout,
        nonInteractive: nonInteractive,
        retryStamp: retryStamp,
        onStarted: onStarted,
        cloneControl: cloneControl,
        edit: edit,
        timeout: timeout);
  }
}

void main() {
  late String root;
  late _InitRunner runner;
  late GitOutput output;
  late GitCli git;
  late List<String> writes;
  bool current() => true;
  String path(String name) => p.join(root, name);
  GitCli cli(String directory, {Future<GitInstallation> Function()? resolve}) =>
      GitCli(
          root: directory,
          commands: runner,
          output: output,
          resolveInstallation: resolve);

  String run(List<String> args, {int exit = 0}) {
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
        workingDirectory: root,
        stdoutEncoding: utf8,
        environment: {
          'GIT_CONFIG_NOSYSTEM': '1',
          'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
          'GIT_TERMINAL_PROMPT': '0',
          'GIT_ALLOW_PROTOCOL': 'file',
        });
    expect(result.exitCode, exit, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  Matcher failure(String code) =>
      throwsA(isA<GitError>().having((e) => e.diagnostic, 'reason', code));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-init-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), '中文 目录 😀');
    Directory(root).createSync();
    runner = _InitRunner(AlulaCore.load());
    addTearDown(runner.close);
    writes = [];
    output = GitOutput(onWrite: writes.add)..configure(['init']);
    addTearDown(output.dispose);
    git = cli(root);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows.every((r) => r.stdout == null), isTrue);
      expect(output.exportDiagnostics(), isNot(contains(p.dirname(root))));
    });
  });

  test(
      'existing bytes survive, HEAD is unborn and status enumerates untracked files',
      () async {
    Directory(path('子 目录')).createSync();
    const note = '子 目录/笔记 😀.txt';
    final bytes = utf8.encode('\ufeff现有内容 😀\r\n');
    final file = File(path(note))..writeAsBytesSync(bytes);
    File(path('.gitignore')).writeAsStringSync('ignored\n');
    File(path('ignored')).writeAsStringSync('preserve');
    final state = await git.initRepository(current: current);
    expect(runner.writes.single, ['init', '-b', 'main']);
    expect(writes, [root]);
    expect(output.rows.where((r) => r.command == 'init').single.state, '成功');
    expect(p.normalize(run(['rev-parse', '--show-toplevel'])), root);
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(run(['rev-parse', '--verify', '--quiet', 'HEAD'], exit: 1), isEmpty);
    expect(run(['ls-files', '--stage']), isEmpty);
    expect(state.branch, 'main');
    expect(state.head, isNull);
    expect(state.tracking.upstream, isNull);
    expect(state.entries.every((e) => e.isUntracked), isTrue);
    expect(state.entries.map((e) => e.path),
        unorderedEquals(['.gitignore', note]));
    expect(state.didHitLimit, isFalse);
    expect(file.readAsBytesSync(), bytes);
    expect(File(path('ignored')).readAsStringSync(), 'preserve');
  });

  test('custom default branch and a limited page keep real untracked state',
      () async {
    for (final name in ['a.txt', 'b.txt', 'c.txt']) {
      File(path(name)).writeAsStringSync(name);
    }
    const expected = 'topic/初始_😀';
    final state = await git.initRepository(
        current: current,
        defaultBranchName: ' ---topic/初始 😀 ',
        branchWhitespaceChar: '_',
        statusLimit: 2);
    expect(state.branch, expected);
    expect(runner.writes.single, ['init', '-b', expected]);
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/$expected');
    expect(state.entries, hasLength(2));
    expect(state.didHitLimit, isTrue);
    expect(state.statusLimit, 2);
    expect((await git.readStatus()).entries, hasLength(3));
  });

  for (final legacy in [false, true]) {
    test(
        'Git chooses the branch with an empty setting or legacy Git (legacy=$legacy)',
        () async {
      final installation = await GitDiscovery(AlulaCore.load()).resolve();
      final selected = cli(root,
          resolve: () async => GitInstallation('ok',
              path: installation.executable,
              version: legacy ? '2.27.1.windows.1' : '2.28.0'));
      final state = await selected.initRepository(
          defaultBranchName: legacy ? 'custom' : '', current: current);
      expect(runner.writes.single, ['init']);
      expect(state.branch, run(['symbolic-ref', '--short', 'HEAD']));
      expect(state.head, isNull);
      expect(state.entries, isEmpty);
    });
  }

  test(
      'cancel before and during discovery and reject invalid names without writing',
      () async {
    await expectLater(
        git.initRepository(current: () => false), failure('cancelled'));
    var active = true;
    final installation = await GitDiscovery(AlulaCore.load()).resolve();
    final stale = cli(root, resolve: () async {
      active = false;
      return installation;
    });
    await expectLater(
        stale.initRepository(current: () => active), failure('cancelled'));
    for (final name in [
      '---',
      'HEAD',
      'a//b',
      'bad?name',
      'bad\u0000name',
      '😀' * 260
    ]) {
      await expectLater(
          git.initRepository(current: current, defaultBranchName: name),
          failure('invalidBranch'));
    }
    expect(writes, isEmpty);
    expect(runner.writes, isEmpty);
    expect(Directory(root).listSync(), isEmpty);
  });

  test('a pre-existing repo and a nested selection keep HEAD, config and edits',
      () async {
    run(['init', '-qb', 'existing']);
    final note = File(path('existing'))..writeAsStringSync('committed');
    run(['add', 'existing']);
    run(['commit', '-qm', 'base']);
    note.writeAsStringSync('staged');
    run(['add', 'existing']);
    note.writeAsStringSync('edited');
    final head = run(['rev-parse', 'HEAD']);
    final config = File(path('.git/config')).readAsBytesSync();
    final index = File(path('.git/index')).readAsBytesSync();
    final child = Directory(path('nested/child'))..createSync(recursive: true);
    await expectLater(
        git.initRepository(current: current), failure('existingRepository'));
    await expectLater(cli(child.path).initRepository(current: current),
        failure('parentRepository'));
    expect(child.listSync(), isEmpty);
    expect(run(['rev-parse', 'HEAD']), head);
    expect(run(['symbolic-ref', '--short', 'HEAD']), 'existing');
    expect(File(path('.git/config')).readAsBytesSync(), config);
    expect(File(path('.git/index')).readAsBytesSync(), index);
    expect(note.readAsStringSync(), 'edited');
    expect(writes, isEmpty);
  });

  test('even broken administration data protects its directory and descendants',
      () async {
    final marker = File(path('.git'))..writeAsStringSync('gitdir: missing\n');
    final child = Directory(path('nested'))..createSync();
    await expectLater(
        git.initRepository(current: current), failure('existingRepository'));
    await expectLater(cli(child.path).initRepository(current: current),
        failure('parentRepository'));
    expect(marker.readAsStringSync(), 'gitdir: missing\n');
    expect(child.listSync(), isEmpty);
    expect(writes, isEmpty);
  });

  test('bare repositories and their subdirectories cannot become worktrees',
      () async {
    run(['init', '-q', '--bare']);
    final head = File(path('HEAD')).readAsBytesSync();
    await expectLater(
        git.initRepository(current: current), failure('existingRepository'));
    await expectLater(cli(path('objects')).initRepository(current: current),
        failure('parentRepository'));
    expect(File(path('HEAD')).readAsBytesSync(), head);
    expect(Directory(path('.git')).existsSync(), isFalse);
    expect(Directory(path('objects/.git')).existsSync(), isFalse);
    expect(writes, isEmpty);
  });

  test('a missing or redirected selection cannot initialize another directory',
      () async {
    final alias = Link(p.join(p.dirname(root), 'alias'))..createSync(root);
    addTearDown(() => alias.deleteSync());
    for (final selected in [path('missing'), alias.path, 'relative']) {
      await expectLater(cli(selected).initRepository(current: current),
          failure('writeChanged'));
    }
    expect(Directory(root).listSync(), isEmpty);
    expect(writes, isEmpty);
  });

  test('permission failure never reports a successful creation', () async {
    if (Platform.isWindows) {
      // A Windows folder's read-only attribute is not an ACL. Inject only the
      // denied reply, rather than changing a user's ACL or assuming privileges.
      runner.denyWrite = true;
    } else {
      expect(Process.runSync('chmod', ['555', root]).exitCode, 0);
      addTearDown(() => Process.runSync('chmod', ['755', root]));
    }
    await expectLater(
        git.initRepository(current: current), failure('permission'));
    expect(output.rows.where((r) => r.command == 'init').single.state, '失败');
    expect(Directory(root).listSync(), isEmpty);
    expect(writes, isEmpty);
  });

  test(
      'a status failure after creation reports the write, never retries or deletes it',
      () async {
    runner.failStatus = true;
    await expectLater(
        git.initRepository(current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'readback', 'initReadFailed')
            .having((e) => e.message, 'created', contains('仓库已创建'))));
    expect(runner.writes, hasLength(1));
    expect(writes, [root]);
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    runner.failStatus = false;
    final actual = await git.readStatus();
    expect(actual.branch, 'main');
    expect(actual.head, isNull);
    expect(actual.entries, isEmpty);
    expect(runner.writes, hasLength(1));
  });
}
