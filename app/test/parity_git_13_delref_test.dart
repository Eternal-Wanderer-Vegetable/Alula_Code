import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const shared = 'release/中文-😀';
  const branch = 'refs/heads/$shared';
  const tag = 'refs/tags/$shared';
  const tracking = 'refs/remotes/backup/$shared';
  late String root, origin, backup, head, tagObject, index;
  late GitCli git;
  late GitOutput output;
  late GitRemoteCatalog catalog;
  late GitRemote selected;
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
          ...args,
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

  String ref(String repo, String reference) =>
      run(['for-each-ref', '--format=%(objectname)', reference], cwd: repo);

  String bare(String name) {
    final path = p.join(p.dirname(root), '远端 $name 😀.git');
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
    run(['fetch', '--no-tags', '-q', name]);
    run(['symbolic-ref', 'refs/remotes/$name/HEAD', 'refs/remotes/$name/main']);
    return path;
  }

  Future<GitRemoteDeletePlan> branchPlan() async =>
      (await git.remoteBranchesForDeletion(catalog, current: current))
          .singleWhere((r) => r.remote == selected && r.ref == branch);

  Future<GitRemoteDeletePlan> tagPlan() async =>
      (await git.remoteTagsForDeletion(catalog, selected, current: current))
          .singleWhere((r) => r.ref == tag);

  setUp(() async {
    final temp = Directory.systemTemp.createTempSync('alula-delref-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'client');
    Directory(root).createSync();
    run(['init', '-qb', 'main']);
    final note = File(p.join(root, 'note'))..writeAsStringSync('base\r\n');
    run(['add', 'note']);
    run(['commit', '-qm', 'base']);
    head = ref(root, 'refs/heads/main');
    run(['branch', shared]);
    run(['tag', '-a', shared, '-m', 'original tag', 'HEAD']);
    tagObject = ref(root, tag);
    expect(tagObject, isNot(head));
    origin = bare('origin');
    backup = bare('backup');
    run(['branch', '--set-upstream-to=origin/main', 'main']);
    note.writeAsStringSync('暂存\r\n');
    run(['add', 'note']);
    index = run(['ls-files', '--stage', '-z']);
    note.writeAsStringSync('工作树 😀\r\n');
    final commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    output = GitOutput()
      ..configure(['ls-remote', 'push', 'config --get-regexp']);
    addTearDown(output.dispose);
    git = GitCli(root: root, commands: commands, output: output);
    catalog = await git.remotes();
    selected = catalog.entries.singleWhere((r) => r.name == 'backup');
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.rows.every((row) => row.stdout == null), isTrue);
      final text = output.exportDiagnostics();
      expect(text, isNot(contains('fixture-leak')));
      expect(text, isNot(contains('file:///')));
      expect(ref(root, branch), head);
      expect(ref(root, tag), tagObject);
      expect(ref(root, 'refs/heads/main'), head);
      expect(ref(root, 'refs/remotes/origin/$shared'), head);
      expect(ref(origin, branch), head);
      expect(ref(origin, tag), tagObject);
      expect(run(['ls-files', '--stage', '-z']), index);
      expect(note.readAsStringSync(), '工作树 😀\r\n');
    });
  });

  test(
      'remote branch excludes symbolic refs and current upstream; only its tracking ref disappears',
      () async {
    final rows = await git.remoteBranchesForDeletion(catalog,
        current: current, alphabetical: true);
    expect(rows.map((r) => '${r.remote.name}/${r.name}'),
        ['backup/main', 'backup/$shared', 'origin/$shared']);
    final plan =
        rows.singleWhere((r) => r.remote == selected && r.ref == branch);
    expect(plan.isTag, isFalse);
    expect(plan.root, root);
    expect(plan.summary?.subject, 'base');
    expect(plan.objectId, head);
    await git.verifyRemoteBranch(plan, current: current);
    await git.deleteRemoteRef(plan, current: current);
    expect(ref(backup, branch), isEmpty);
    expect(ref(backup, tag), tagObject);
    expect(ref(root, tracking), isEmpty);
    expect((await git.readStatus()).tracking.upstream, 'origin/main');
    expect(output.rows.where((r) => r.command == 'push'), hasLength(1));
  });

  test(
      'remote tag listing includes remote-only objects and never uses a peeled commit',
      () async {
    run(['tag', 'light', head], cwd: backup);
    run(['tag', 'blob', 'HEAD:note'], cwd: backup);
    final tags =
        await git.remoteTagsForDeletion(catalog, selected, current: current);
    expect(tags.map((r) => r.name), unorderedEquals([shared, 'light', 'blob']));
    final plan = tags.singleWhere((r) => r.name == shared);
    expect(plan.isTag, isTrue);
    expect(plan.ref, tag);
    expect(plan.objectId, tagObject);
    expect(tags.singleWhere((r) => r.name == 'blob').objectId,
        ref(backup, 'refs/tags/blob'));
    await git.deleteRemoteRef(plan, current: current);
    expect(ref(backup, tag), isEmpty);
    expect(ref(backup, 'refs/tags/light'), head);
    expect(ref(backup, branch), head);
    expect(ref(root, tracking), head);
    expect(ref(root, 'refs/tags/light'), isEmpty);
  });

  test(
      'cancellation and a different catalog cannot redirect an approved target',
      () async {
    final plan = await tagPlan();
    await expectLater(git.deleteRemoteRef(plan, current: () => false),
        throwsA(isA<GitError>()));
    await expectLater(
        git.remoteTagsForDeletion(await git.remotes(), selected,
            current: current),
        throwsA(isA<GitError>()));
    expect(output.rows.where((r) => r.command == 'push'), isEmpty);
    run(['config', 'remote.backup.pushurl', origin]);
    await expectLater(
        git.deleteRemoteRef(plan, current: current), throwsA(isA<GitError>()));
    expect(ref(backup, tag), tagObject);
    expect(ref(backup, branch), head);
  });

  test('tag lookup uses the selected push URL and never the fetch-only side',
      () async {
    run(['config', 'remote.backup.url', origin]);
    run(['config', 'remote.backup.pushurl', backup]);
    run(['tag', 'receiver-only', head], cwd: backup);
    final fresh = await git.remotes();
    final target = fresh.entries.singleWhere((r) => r.name == 'backup');
    final tags =
        await git.remoteTagsForDeletion(fresh, target, current: current);
    final plan = tags.singleWhere((row) => row.name == 'receiver-only');
    await git.deleteRemoteRef(plan, current: current);
    expect(ref(backup, 'refs/tags/receiver-only'), isEmpty);
    expect(ref(backup, tag), tagObject);
    final branches =
        await git.remoteBranchesForDeletion(fresh, current: current);
    expect(branches.any((row) => row.remote == target), isFalse);
    expect(ref(root, tracking), head);
  });

  test('a branch that becomes the active upstream is protected after selection',
      () async {
    final plan = await branchPlan();
    await git.verifyRemoteBranch(plan, current: current);
    run(['branch', '--set-upstream-to=$tracking', 'main']);
    await expectLater(
        git.deleteRemoteRef(plan, current: current), throwsA(isA<GitError>()));
    expect(ref(backup, branch), head);
    expect(ref(root, tracking), head);
    expect((await git.readStatus()).tracking.upstream, 'backup/$shared');
  });

  test('a changed branch fails both live verification and the write-time lease',
      () async {
    final plan = await branchPlan();
    await git.verifyRemoteBranch(plan, current: current);
    final changed = run(['commit-tree', 'HEAD^{tree}', '-p', head, '-m', 'new'],
        cwd: backup);
    run(['update-ref', branch, changed], cwd: backup);
    await expectLater(
        git.verifyRemoteBranch(plan, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'changed', contains('引用已变化'))));
    await expectLater(
        git.deleteRemoteRef(plan, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'CAS', 'leaseRejected')));
    expect(ref(backup, branch), changed);
    expect(ref(backup, tag), tagObject);
    expect(ref(root, tracking), head);
    expect(output.rows.where((r) => r.command == 'push'), hasLength(1));
  });

  test(
      'changed annotation at the same commit and an already removed remote tag both fail closed',
      () async {
    final plan = await tagPlan();
    run(['tag', '-f', '-a', shared, '-m', 'new annotation', head], cwd: backup);
    final changed = ref(backup, tag);
    expect(changed, isNot(plan.objectId));
    expect(run(['rev-parse', '$tag^{}'], cwd: backup), head);
    await expectLater(
        git.deleteRemoteRef(plan, current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'CAS', 'leaseRejected')));
    expect(ref(backup, tag), changed);
    final fresh = await tagPlan();
    run(['update-ref', '-d', tag, changed], cwd: backup);
    await expectLater(
        git.deleteRemoteRef(fresh, current: current), throwsA(isA<GitError>()));
    expect(ref(backup, branch), head);
    expect(ref(backup, tag), isEmpty);
  });

  test('a hook and a protected branch reject deletion, with no forced retry',
      () async {
    final plan = await branchPlan();
    run(['config', 'receive.denyDeletes', 'true'], cwd: backup);
    await expectLater(
        git.deleteRemoteRef(plan, current: current), throwsA(isA<GitError>()));
    expect(ref(backup, branch), head);
    expect(ref(root, tracking), head);
    final hook = File(p.join(backup, 'hooks', 'pre-receive'))
      ..writeAsStringSync('#!/bin/sh\necho fixture-leak >&2\nexit 1\n');
    if (!Platform.isWindows) {
      expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
    }
    await expectLater(
        git.deleteRemoteRef(await tagPlan(), current: current),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'hook', 'hookRejected')
            .having((e) => e.message, 'redaction',
                isNot(contains('fixture-leak')))));
    expect(ref(backup, tag), tagObject);
    expect(output.rows.where((r) => r.command == 'push'), hasLength(2));
  });

  test('unsafe mapping into local tags is rejected before deleting any ref',
      () async {
    final plan = await tagPlan();
    run(['config', 'remote.backup.fetch', '+refs/tags/*:refs/tags/*']);
    await expectLater(
        git.deleteRemoteRef(plan, current: current), throwsA(isA<GitError>()));
    expect(ref(backup, tag), tagObject);
    expect(ref(backup, branch), head);
    expect(ref(root, tracking), head);
  });
}
