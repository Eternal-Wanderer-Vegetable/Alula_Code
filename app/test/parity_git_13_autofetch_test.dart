import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_autofetch.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const success = GitAutoFetchOutcome.success;
  const failed = GitAutoFetchOutcome.failed;
  const cancelled = GitAutoFetchOutcome.cancelled;
  final core = AlulaCore.load();
  late String launcher, folder, root, head;
  late GitCli git;
  late AlulaGitRunner runner;
  late int checks, prompts;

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
          'core.hooksPath=disabled-hooks',
          ...args,
        ],
        workingDirectory: cwd ?? root,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String bare(String name) {
    final path = p.join(folder, '本地 $name 😀.git');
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

  String advance(String repo, String message) {
    final oid = run(['commit-tree', 'main^{tree}', '-p', 'main', '-m', message],
        cwd: repo);
    run(['update-ref', 'refs/heads/main', oid], cwd: repo);
    return oid;
  }

  String ref(String name) =>
      run(['for-each-ref', '--format=%(objectname)', 'refs/remotes/$name']);
  bool active() => core.runtime
      .processSnapshot()
      .any((row) => row.kind == 'git' && row.workspace == root);

  Future<GitAutoFetchOutcome> tick({bool all = false, bool prune = false}) =>
      git.autoFetch(all: all, prune: prune, current: () => true);

  void ssh(String mode) {
    // Git itself runs the probe as the SSH transport. Never allow a process
    // override to substitute an external command or to start a real client.
    expect(Platform.environment.containsKey('GIT_SSH_COMMAND'), isFalse);
    final path = launcher.replaceAll('\\', '/').replaceAll("'", r"'\''");
    run(['config', 'core.sshCommand', "'$path' --autofetch"]);
    run(['config', 'ssh.variant', 'ssh']);
    run([
      'remote',
      'add',
      '--',
      'origin',
      'ssh://git@127.0.0.1:23333/repo.git'
    ]);
    File(p.join(root, '.git', 'fixture-ssh-mode')).writeAsStringSync(mode);
  }

  setUpAll(() {
    final tools = Directory.systemTemp.createTempSync('alula-auto-tools-');
    addTearDown(() => deleteWatchedFixture(tools));
    launcher = p.join(tools.resolveSymbolicLinksSync(),
        Platform.isWindows ? 'ssh-probe.exe' : 'ssh-probe');
    final build = Process.runSync('rustc', [
      '--edition',
      '2021',
      '../tools/vscode-parity/fixtures/git-14/ssh_probe.rs',
      '-o',
      launcher,
    ]);
    expect(build.exitCode, 0, reason: build.stderr.toString());
  });

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-auto-');
    addTearDown(() => deleteWatchedFixture(temp));
    folder = temp.resolveSymbolicLinksSync();
    root = p.join(folder, 'alula-auto-client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    run(['commit', '-q', '--allow-empty', '-m', 'base']);
    head = run(['rev-parse', 'HEAD']);
    checks = prompts = 0;
    // Even with Askpass installed and enabled, no stage of an automatic fetch
    // (including catalog and upstream discovery) should try to start it.
    runner = AlulaGitRunner(core,
        askpass: GitAskpass(enabled: (_) {
          ++checks;
          return true;
        }, prompt: (_) async {
          ++prompts;
          return null;
        }));
    addTearDown(runner.close);
    git = GitCli(root: root, commands: runner);
  });

  tearDown(() {
    expect(checks, 0);
    expect(prompts, 0);
    expect(active(), isFalse);
  });

  test('only changed or partially updated refs request a view refresh',
      () async {
    run(['remote', 'add', '--', 'absent', p.join(folder, 'missing.git')]);
    final live = bare('live');
    var refreshes = 0;
    Future<GitAutoFetchOutcome> fetchAll() => git.autoFetch(
        all: true,
        prune: false,
        current: () => true,
        onReferencesChanged: () => refreshes++);
    expect(await fetchAll(), failed);
    expect(refreshes, 1);
    expect(await fetchAll(), failed);
    expect(refreshes, 1);
    run(['remote', 'remove', 'absent']);
    expect(await fetchAll(), success);
    expect(refreshes, 1);
    final next = advance(live, 'new commit');
    expect(await fetchAll(), success);
    expect(ref('live/main'), next);
    expect(refreshes, 2);
  });

  test('no remote is a separate idle outcome and a sole non-origin is eligible',
      () async {
    expect(await tick(), GitAutoFetchOutcome.noRemote);
    expect(await tick(all: true), GitAutoFetchOutcome.noRemote);
    bare('partner');
    expect(await git.autoFetch(all: false, prune: false, current: () => false),
        cancelled);
    expect(ref('partner/main'), isEmpty);
    expect(await tick(), success);
    expect(ref('partner/main'), head);
  });

  test(
      'default, configured upstream and all remotes update distinct refs and tracking counts',
      () async {
    final team = bare('team');
    final origin = bare('origin');
    run(['update-ref', 'refs/heads/gone', head], cwd: team);
    expect(await tick(), success);
    expect(ref('origin/main'), head);
    expect(ref('team/main'), isEmpty);
    expect(await tick(all: true), success);
    expect(ref('team/gone'), head);
    run(['branch', '--set-upstream-to=team/main', 'main']);
    run(['commit', '--allow-empty', '-qm', 'local']);
    final local = run(['rev-parse', 'HEAD']);
    final inspector = AlulaGitRunner(core);
    addTearDown(inspector.close);
    final status = GitCli(root: root, commands: inspector);
    final before = (await status.readStatus()).tracking;
    expect((before.upstream, before.ahead, before.behind), ('team/main', 1, 0));
    final nextTeam = advance(team, 'upstream');
    final nextOrigin = advance(origin, 'unrelated');
    run(['update-ref', '-d', 'refs/heads/gone'], cwd: team);
    expect(await tick(prune: true), success);
    expect(ref('team/gone'), isEmpty);
    expect(ref('team/main'), nextTeam);
    expect(ref('origin/main'), head);
    final after = (await status.readStatus()).tracking;
    expect((after.upstream, after.ahead, after.behind), ('team/main', 1, 1));
    expect(await tick(all: true), success);
    expect(ref('origin/main'), nextOrigin);
    expect(run(['rev-parse', 'HEAD']), local);
    expect(run(['status', '--porcelain']), isEmpty);
  });

  test(
      'no default is guessed and a missing remote does not block a later healthy one',
      () async {
    run(['remote', 'add', '--', 'missing', p.join(folder, 'absent.git')]);
    bare('healthy');
    expect(await tick(), failed);
    expect(ref('healthy/main'), isEmpty);
    expect(await tick(all: true), failed);
    expect(ref('healthy/main'), head);
    expect(ref('missing/main'), isEmpty);
  });

  test(
      'silent SSH credential denial stops retries but an offline transport only fails this tick',
      () async {
    ssh('denied');
    bare('healthy');
    expect(await tick(all: true), GitAutoFetchOutcome.authenticationFailed);
    expect(ref('healthy/main'), head);
    File(p.join(root, '.git', 'fixture-ssh-mode')).writeAsStringSync('offline');
    expect(await tick(), failed);
    expect(ref('origin/main'), isEmpty);
  });

  test(
      'closing a runner during a supervised SSH fetch reaps Git and skips the next repository',
      () async {
    ssh('wait');
    bare('later');
    final started = File(p.join(root, '.git', 'fixture-ssh-started'));
    var done = false;
    final fetch = tick(all: true).whenComplete(() => done = true);
    final watch = Stopwatch()..start();
    while (!done &&
        !started.existsSync() &&
        watch.elapsed < const Duration(seconds: 8)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    try {
      expect(started.existsSync(), isTrue);
      expect(active(), isTrue);
    } finally {
      runner.close();
      expect(await fetch.timeout(const Duration(seconds: 6)), cancelled);
    }
    expect(active(), isFalse);
    expect(ref('later/main'), isEmpty);
    expect(await tick(), cancelled);
  });
}
