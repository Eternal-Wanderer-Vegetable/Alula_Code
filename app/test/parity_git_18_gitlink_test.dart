import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const link = '目录/中文 [1] 😀';
  const pending = 'pending';
  late String root, child, base;
  late File note;
  late GitCli parent;
  late GitOutput output;
  late AlulaGitRunner runner;
  late List<String> writes;

  String git(String cwd, List<String> args) {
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
        workingDirectory: cwd,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  String rev(String cwd, [String ref = 'HEAD']) =>
      git(cwd, ['rev-parse', ref]).trim();
  String index(String cwd) => git(cwd, ['ls-files', '--stage', '-z']);
  void point(String path, String oid) =>
      git(root, ['update-index', '--add', '--cacheinfo', '160000,$oid,$path']);

  String commit(String value) {
    note.writeAsStringSync('\uFEFF$value 😀\r\n');
    git(child, ['add', '--', 'note']);
    git(child, ['commit', '-qm', value]);
    return rev(child);
  }

  Matcher rejected(GitlinkUpdateIssue issue) =>
      throwsA(isA<GitlinkUpdateFailure>()
          .having((e) => e.issue, 'issue', issue)
          .having((e) => e.retryStamp, 'retry stamp', isNull));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-gitlink-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = p.join(temp.resolveSymbolicLinksSync(), 'parent');
    child = p.joinAll([root, ...link.split('/')]);
    Directory(child).createSync(recursive: true);
    git(root, ['init', '-qb', 'main']);
    final admin = p.join(root, '.git', 'modules', 'alpha');
    Directory(p.dirname(admin)).createSync(recursive: true);
    git(child, ['init', '-qb', 'topic', '--separate-git-dir=$admin']);
    git(child, ['config', 'core.autocrlf', 'false']);
    note = File(p.join(child, 'note'));
    base = commit('base');
    Directory(p.join(root, pending)).createSync();
    File(p.join(root, '.gitmodules')).writeAsStringSync(
        '[submodule "alpha"]\n\tpath = "$link"\n\turl = ./alpha\n'
        '[submodule "pending"]\n\tpath = $pending\n\turl = ./pending\n');
    git(root, ['add', '--', '.gitmodules']);
    point(link, base);
    point(pending, base);
    git(root, ['commit', '-qm', 'base links']);
    runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    writes = [];
    output = GitOutput(onWrite: writes.add)
      ..configure(['submodule', 'submodule status', 'submodule update']);
    addTearDown(output.dispose);
    parent = GitCli(root: root, commands: runner, output: output);
  });

  test('index and worktree read separate literal patches from the parent',
      () async {
    final staged = commit('staged');
    point(link, staged);
    final current = commit('worktree');
    note.writeAsStringSync('未保存到 Git 😀\r\n');
    git(root, ['config', 'diff.submodule', 'log']);
    final initial = (index(root), index(child));
    for (final cached in [true, false]) {
      final patch = await parent.gitlinkPatch(link, staged: cached);
      expect(
          patch,
          git(root, [
            '--literal-pathspecs',
            'diff',
            '--no-color',
            '--no-ext-diff',
            '--no-textconv',
            '--no-renames',
            '--full-index',
            '--submodule=short',
            '--ignore-submodules=none',
            if (cached) '--cached',
            '--',
            link,
          ]));
      final old = cached ? base : staged;
      final next = cached ? staged : '$current-dirty';
      expect(patch,
          contains('-Subproject commit $old\n+Subproject commit $next\n'));
      expect(patch, isNot(contains('未保存到 Git')));
    }
    final row = (await parent.status()).single;
    expect((row.path, row.hasStagedChanges, row.hasUnstagedChanges),
        (link, true, true));
    expect((await GitCli(root: child, commands: runner).status()).single.path,
        'note');
    expect((index(root), index(child)), initial);
    expect(rev(child), current);
    expect(writes, isEmpty);
  });

  test('new and deleted links render but an ordinary replacement is rejected',
      () async {
    git(root, ['--literal-pathspecs', 'rm', '-q', '--cached', '--', link]);
    final deleted = await parent.gitlinkPatch(link, staged: true);
    expect(deleted, contains('deleted file mode 160000'));
    expect(deleted, contains('-Subproject commit $base'));
    git(root, ['commit', '-qm', 'remove gitlink']);
    point(link, base);
    final added = await parent.gitlinkPatch(link, staged: true);
    expect(added, contains('new file mode 160000'));
    expect(added, contains('+Subproject commit $base'));
    git(root, ['commit', '-qm', 'restore gitlink']);

    Directory(child).renameSync(p.join(p.dirname(root), 'relocated'));
    final replacement = File(child)
      ..writeAsStringSync('Subproject commit $base\n');
    git(root, ['--literal-pathspecs', 'add', '--', link]);
    await expectLater(
        parent.gitlinkPatch(link, staged: true), throwsA(isA<GitError>()));
    git(root, ['commit', '-qm', 'ordinary file']);
    replacement.writeAsStringSync('private text\n');
    await expectLater(
        parent.gitlinkPatch(link, staged: false), throwsA(isA<GitError>()));
    expect(replacement.readAsStringSync(), 'private text\n');
    expect(writes, isEmpty);
  });

  test('confirmed clean restores only the local index target and detaches HEAD',
      () async {
    final target = commit('target');
    point(link, target);
    final head = commit('advanced');
    final unrelated = File(p.join(root, 'local'))..writeAsStringSync('keep');
    final initial = (rev(root), index(root));
    final plan = await parent.inspectGitlinkUpdate(link);
    expect((plan.path, plan.target, plan.current), (link, target, head));
    expect(writes, isEmpty);
    expect(output.rows.last.command, 'submodule status');
    await parent.updateGitlink(plan, current: () => true);
    expect(output.rows.last.command, 'submodule update');
    expect(output.rows.last.state, '成功');
    expect(writes, [root]);
    expect((rev(root), index(root)), initial);
    expect(rev(child), target);
    expect(rev(child, 'refs/heads/topic'), head);
    expect(git(child, ['branch', '--show-current']), isEmpty);
    expect(note.readAsBytesSync(), utf8.encode('\uFEFFtarget 😀\r\n'));
    expect(unrelated.readAsStringSync(), 'keep');
    expect(await parent.gitlinkPatch(link, staged: false), isEmpty);
    expect(await parent.gitlinkPatch(link, staged: true),
        contains('+Subproject commit $target'));
    final report = output.exportDiagnostics();
    for (final hidden in [root, link, head, target, 'gitlink-update:']) {
      expect(report, isNot(contains(hidden)));
    }
    expect(output.rows.every((row) => row.stdout == null), isTrue);
  });

  test('dirty-only, uninitialized and unavailable local targets do not write',
      () async {
    await expectLater(parent.inspectGitlinkUpdate(link),
        rejected(GitlinkUpdateIssue.current));
    final initial = index(child);
    note.writeAsStringSync('local edit');
    expect(await parent.gitlinkPatch(link, staged: false),
        contains('-Subproject commit $base\n+Subproject commit $base-dirty\n'));
    await expectLater(
        parent.inspectGitlinkUpdate(link), rejected(GitlinkUpdateIssue.dirty));
    expect(note.readAsStringSync(), 'local edit');
    await expectLater(parent.inspectGitlinkUpdate(pending),
        rejected(GitlinkUpdateIssue.uninitialized));
    expect(Directory(p.join(root, pending)).listSync(), isEmpty);
    git(child, ['checkout', '--', 'note']);
    point(link, 'f' * base.length);
    final parentIndex = index(root);
    await expectLater(parent.inspectGitlinkUpdate(link),
        rejected(GitlinkUpdateIssue.missing));
    expect(
        (index(root), index(child), rev(child)), (parentIndex, initial, base));
    expect(writes, isEmpty);
  });

  test('stale ownership, parent index and child edits invalidate confirmation',
      () async {
    final head = commit('next');
    final plan = await parent.inspectGitlinkUpdate(link);
    final stale = rejected(GitlinkUpdateIssue.changed);
    await expectLater(parent.updateGitlink(plan, current: () => false), stale);
    await expectLater(
        GitCli(root: child, commands: runner)
            .updateGitlink(plan, current: () => true),
        stale);
    point(link, head);
    await expectLater(parent.updateGitlink(plan, current: () => true), stale);
    expect(output.rows.last.state, '失败');
    point(link, base);
    final fresh = await parent.inspectGitlinkUpdate(link);
    final initial = (index(root), index(child));
    note.writeAsStringSync('later local edit');
    await expectLater(parent.updateGitlink(fresh, current: () => true), stale);
    expect((index(root), index(child)), initial);
    expect(rev(child), head);
    expect(note.readAsStringSync(), 'later local edit');
    expect(writes, isEmpty);
  });
}
