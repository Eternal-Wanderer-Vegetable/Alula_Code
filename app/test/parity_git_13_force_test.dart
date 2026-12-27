import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root, origin, backup, before, after, index;
  late GitCli git;
  late AlulaGitRunner commands;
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
          'GIT_TERMINAL_PROMPT': '0'
        });
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String ref(String repo, [String reference = 'heads/main']) =>
      run(['for-each-ref', '--format=%(objectname)', 'refs/$reference'],
          cwd: repo);

  String bare(String name) {
    final path = p.join(p.dirname(root), '裸仓 $name 😀.git');
    run([
      'clone',
      '-q',
      '--local',
      '--no-hardlinks',
      '--bare',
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

  // A separate clone advances the local bare remote while a prompt is open.
  String advance() {
    final other = p.join(p.dirname(root), 'other');
    run(['clone', '-q', '--local', '--no-hardlinks', '--', origin, other]);
    run(['commit', '-qm', 'elsewhere', '--allow-empty'], cwd: other);
    run(['push', '--', origin, 'refs/heads/main:refs/heads/main'], cwd: other);
    return ref(other);
  }

  Future<GitPushPlan> plan(
          {bool includes = true, bool followTags = false}) async =>
      git.planForcePush(await git.remotes(),
          allowForcePush: true,
          useForcePushIfIncludes: includes,
          followTags: followTags);

  Iterable<GitReport> pushes() =>
      output.rows.where((row) => row.command == 'push');

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-force-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    final note = File(p.join(root, 'note'))..writeAsStringSync('before\r\n');
    run(['add', 'note']);
    run(['commit', '-qm', 'before']);
    before = ref(root);
    origin = bare('origin');
    backup = bare('backup');
    run(['update-ref', 'refs/remotes/origin/main', before]);
    run(['branch', '--set-upstream-to=origin/main', 'main']);
    note.writeAsStringSync('rewritten\r\n');
    run(['commit', '--amend', '-qam', 'after']);
    after = ref(root);
    expect(after, isNot(before));
    note.writeAsStringSync('暂存\r\n');
    run(['add', 'note']);
    index = run(['ls-files', '--stage', '-z']);
    note.writeAsStringSync('工作树 😀\r\n');
    commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    output = GitOutput()..configure(['push', 'config', 'config --get-regexp']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: commands, output: output);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows.every((row) => row.stdout == null), isTrue);
      expect(output.exportDiagnostics(), isNot(contains('裸仓 origin')));
      expect(output.exportDiagnostics(), isNot(contains('file:///')));
      expect(ref(root), after);
      expect(ref(backup), before);
      expect(run(['ls-files', '--stage', '-z']), index);
      expect(note.readAsStringSync(), '工作树 😀\r\n');
    });
  });

  test('disabled, cancelled and cross-command plans never reach push',
      () async {
    final catalog = await git.remotes();
    await expectLater(
        git.planForcePush(catalog, allowForcePush: false),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'gate', contains('allowForcePush'))));
    final normal = await git.planPush(catalog);
    final force = await git.planForcePush(catalog, allowForcePush: true);
    expect(force.forceMode, GitForcePushMode.leaseIfIncludes);
    expect(force.lease, before);
    await expectLater(
        git.forcePush(normal, current: current), throwsA(isA<GitError>()));
    await expectLater(
        git.push(force, current: current), throwsA(isA<GitError>()));
    await expectLater(
        git.publish(force, current: current), throwsA(isA<GitError>()));
    await expectLater(
        git.forcePush(force, current: () => false), throwsA(isA<GitError>()));
    expect(pushes(), isEmpty);
    expect(ref(origin), before);
  });

  test('only a known pre-2.30 installation omits requested includes protection',
      () async {
    final detected = await GitDiscovery(AlulaCore.load()).resolve();
    final catalog = await git.remotes();
    Future<GitPushPlan> withVersion(String? version) => GitCli(
        root: root,
        commands: commands,
        resolveInstallation: () async => GitInstallation('ok',
            path: detected.executable,
            version: version)).planForcePush(catalog, allowForcePush: true);
    expect((await withVersion('2.29.3')).forceMode, GitForcePushMode.lease);
    expect((await withVersion('2.30.0.windows.1')).forceMode,
        GitForcePushMode.leaseIfIncludes);
    await expectLater(withVersion(null), throwsA(isA<GitError>()));
    expect(pushes(), isEmpty);
    expect(ref(origin), before);
  });

  test('amended history contains the old tip and follows only annotated tags',
      () async {
    run(['tag', '-a', 'release/中文', '-m', 'release', after]);
    run(['tag', 'light', after]);
    final selected = await plan(followTags: true);
    expect(selected.remote.name, 'origin');
    expect(selected.branch, 'main');
    expect(selected.lease, before);
    expect(selected.forceMode, GitForcePushMode.leaseIfIncludes);
    expect(await git.forcePush(selected, current: current), isTrue);
    expect(ref(origin), after);
    expect(ref(root, 'remotes/origin/main'), after);
    expect(ref(origin, 'tags/release/中文'), ref(root, 'tags/release/中文'));
    expect(ref(origin, 'tags/light'), isEmpty);
    expect((await git.readStatus()).tracking.ahead, 0);
    expect(pushes(), hasLength(1));
  });

  test('unsupported atomic updates never fall back to partial force pushes',
      () async {
    run(['config', 'receive.advertiseAtomic', 'false'], cwd: origin);
    run(['tag', '-a', 'release', '-m', 'release', after]);
    final selected = await plan(followTags: true);
    await expectLater(
        git.forcePush(selected, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'atomic', 'atomicPushUnsupported')
            .having((e) => e.message, 'recovery', contains('原子推送'))));
    expect(pushes(), hasLength(1));
    expect(ref(origin), before);
    expect(ref(origin, 'tags/release'), isEmpty);
    expect(ref(root, 'remotes/origin/main'), before);
  });

  test('another clone invalidates a lease after confirmation opens', () async {
    final selected = await plan(includes: false);
    expect(selected.forceMode, GitForcePushMode.lease);
    final newer = advance();
    await expectLater(
        git.forcePush(selected, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'lease', 'leaseRejected')
            .having((e) => e.message, 'recovery', contains('获取'))));
    expect(ref(origin), newer);
    expect(ref(root, 'remotes/origin/main'), before);
    expect(pushes(), hasLength(1));
  });

  test('a concurrent fetch cannot silently substitute a newer lease', () async {
    final selected = await plan();
    final newer = advance();
    run(['fetch', '-q', 'origin']);
    expect(ref(root, 'remotes/origin/main'), newer);
    expect(selected.lease, before);
    await expectLater(
        git.forcePush(selected, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'tracking changed', 'leaseRejected')));
    expect(ref(origin), newer);
    expect(pushes(), hasLength(1));
  });

  test(
      'fetched but unintegrated work blocks includes without relaxing the lease',
      () async {
    final newer = advance();
    run(['fetch', '-q', 'origin']);
    final strict = await plan();
    expect(strict.lease, newer);
    await expectLater(
        git.forcePush(strict, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'includes', 'includesRejected')
            .having((e) => e.message, 'recovery', contains('拉取'))));
    expect(pushes(), hasLength(1));
    expect(ref(origin), newer);
    // Only a new request with deliberately different options can replace it.
    final leaseOnly = await plan(includes: false);
    expect(leaseOnly.lease, newer);
    expect(await git.forcePush(leaseOnly, current: current), isTrue);
    expect(pushes(), hasLength(2));
    expect(ref(origin), after);
  });

  test(
      'an absent tracking ref leases creation only, even on an explicit target',
      () async {
    final catalog = await git.remotes();
    final remote = catalog.entries.singleWhere((r) => r.name == 'backup');
    final occupied = await git.planForcePush(catalog,
        remote: remote,
        allowForcePush: true,
        branch: 'main',
        useForcePushIfIncludes: false);
    expect(occupied.lease, '');
    await expectLater(
        git.forcePush(occupied, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'lease', 'leaseRejected')));
    expect(ref(backup), before);
    final fresh = await git.planForcePush(catalog,
        remote: remote,
        allowForcePush: true,
        branch: 'review',
        useForcePushIfIncludes: false);
    expect(await git.forcePush(fresh, current: current), isTrue);
    expect(ref(backup, 'heads/review'), after);
    expect(ref(origin), before);
  });

  test(
      'with leases off includes has no effect and the explicit target is pinned',
      () async {
    run(['update-ref', 'refs/heads/review/中文', before], cwd: backup);
    final catalog = await git.remotes();
    final selected = await git.planForcePush(catalog,
        allowForcePush: true,
        remote: catalog.entries.singleWhere((r) => r.name == 'backup'),
        branch: 'review/中文',
        useForcePushWithLease: false,
        useForcePushIfIncludes: true);
    expect(selected.forceMode, GitForcePushMode.force);
    expect(selected.lease, isNull);
    expect(await git.forcePush(selected, current: current), isTrue);
    expect(ref(backup, 'heads/review/中文'), after);
    expect(ref(origin), before);
    expect((await git.readStatus()).tracking.upstream, 'origin/main');
    expect(pushes(), hasLength(1));
  });

  test('remote non-fast-forward protection still rejects an enabled force push',
      () async {
    run(['config', 'receive.denyNonFastForwards', 'true'], cwd: origin);
    final plain = await git.planForcePush(await git.remotes(),
        allowForcePush: true, useForcePushWithLease: false);
    await expectLater(
        git.forcePush(plain, current: current),
        throwsA(isA<GitError>().having((e) => e.diagnostic, 'server policy',
            anyOf('pushRejected', 'nonFastForward'))));
    expect(pushes(), hasLength(1));
    expect(ref(origin), before);
    expect(ref(root, 'remotes/origin/main'), before);
    expect((await git.readStatus()).tracking.ahead, 1);
  });
}
