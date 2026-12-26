import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String profile;
  late AlulaGitRunner commands;
  late GitCli main, linked;
  const tracked = '中文 😀.txt', loose = '未跟踪 😀.txt';
  const ignored = 'local/private.txt';
  const base = '\uFEFFbase 👩‍💻\r\nlast\r\n';
  const staged = '\uFEFFstaged 👩‍💻\r\nlast\r\n';
  const edited = '\uFEFFstaged 👩‍💻\r\n未暂存 😀\r\n';
  const extra = '\uFEFF未跟踪 🧪\r\n';

  GitCli client(String name) =>
      GitCli(root: p.join(profile, name), commands: commands);
  File file(GitCli tree, String name) => File(p.join(tree.root, name));
  void put(GitCli tree, String name, String text) {
    final out = file(tree, name);
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(utf8.encode(text));
  }

  String git(GitCli repo, List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: repo.root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  String refs() => git(main,
      ['for-each-ref', '--format=%(refname) %(objectname)', 'refs/heads']);
  String index(GitCli repo) => git(repo, ['ls-files', '--stage', '-z']);
  String status(GitCli repo) =>
      git(repo, ['status', '--porcelain', '--untracked-files=all', '-z']);
  String registrations() =>
      git(main, ['worktree', 'list', '--porcelain', '-z']);
  GitCli sibling() {
    final other = client('another');
    git(main,
        ['worktree', 'add', '-q', '-b', 'keep', '--', other.root, 'main']);
    put(other, tracked, edited);
    put(other, loose, extra);
    return other;
  }

  Future<void> verifyRemoved(GitCli other, String branches) async {
    expect(FileSystemEntity.typeSync(linked.root, followLinks: false),
        FileSystemEntityType.notFound);
    final trees = await main.listWorktrees();
    expect(trees.map((row) => row.branch), unorderedEquals(['main', 'keep']));
    expect(trees.any((row) => p.equals(row.path, other.root)), isTrue);
    expect(refs(), branches);
    expect(file(other, tracked).readAsBytesSync(), utf8.encode(edited));
    expect(file(other, loose).readAsBytesSync(), utf8.encode(extra));
    expect(status(other), ' M $tracked\x00?? $loose\x00');
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-worktree-remove-');
    addTearDown(() => deleteWatchedFixture(temp));
    profile = temp.resolveSymbolicLinksSync();
    commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    main = client('main');
    linked = client('待移除 中文 😀');
    Directory(main.root).createSync();
    git(main, ['init', '-q', '-b', 'main']);
    git(main, ['config', '--local', 'core.autocrlf', 'false']);
    put(main, tracked, base);
    put(main, '.gitignore', '/local/\n');
    git(main, ['add', '.']);
    git(main, [
      '-c',
      'user.name=Fixture',
      '-c',
      'user.email=fixture@example.invalid',
      '-c',
      'commit.gpgSign=false',
      'commit',
      '-qm',
      'base',
    ]);
    git(main, [
      'worktree',
      'add',
      '-q',
      '-b',
      'remove/topic',
      '--',
      linked.root,
      'main'
    ]);
    final mainIndex = index(main);
    addTearDown(() {
      expect(file(main, tracked).readAsBytesSync(), utf8.encode(base));
      expect(index(main), mainIndex);
      expect(git(main, ['symbolic-ref', 'HEAD']).trim(), 'refs/heads/main');
      expect(git(main, ['rev-parse', '--verify', 'refs/heads/remove/topic']),
          git(main, ['rev-parse', '--verify', 'refs/heads/main']));
    });
  });

  test('only the selected clean linked directory and registration disappear',
      () async {
    final other = sibling(), branches = refs(), before = registrations();
    final plan = await main.planWorktreeRemoval(linked);
    expect(p.equals(plan.row.path, linked.root), isTrue);
    expect(plan.row.branch, 'remove/topic');
    expect(plan.dirty, isFalse);
    expect(plan.changes, isEmpty);
    await expectLater(
        main.removeWorktree(plan, force: false, current: () => false),
        throwsA(isA<GitError>()));
    expect(registrations(), before);
    expect(file(linked, tracked).readAsBytesSync(), utf8.encode(base));

    final fresh = await main.planWorktreeRemoval(linked);
    await main.removeWorktree(fresh, force: false, current: () => true);
    await verifyRemoved(other, branches);
  });

  test('rejects main, foreign repositories and a lock acquired after selection',
      () async {
    final unrelated = client('unrelated');
    git(main, ['clone', '-q', '--no-local', '--', main.root, unrelated.root]);
    put(unrelated, tracked, edited);
    for (final invalid in [main, unrelated]) {
      await expectLater(
          main.planWorktreeRemoval(invalid), throwsA(isA<GitError>()));
    }
    final plan = await main.planWorktreeRemoval(linked);
    await expectLater(
        unrelated.removeWorktree(plan, force: false, current: () => true),
        throwsA(isA<GitError>()));
    git(main,
        ['worktree', 'lock', '--reason', 'held by fixture', '--', linked.root]);
    final before = registrations();
    await expectLater(
        main.planWorktreeRemoval(linked), throwsA(isA<GitError>()));
    await expectLater(
        main.removeWorktree(plan, force: false, current: () => true),
        throwsA(isA<GitError>()));
    expect(registrations(), before);
    expect(
        (await main.listWorktrees())
            .singleWhere((row) => p.equals(row.path, linked.root))
            .locked,
        isTrue);
    expect(file(linked, tracked).readAsBytesSync(), utf8.encode(base));
    expect(file(unrelated, tracked).readAsBytesSync(), utf8.encode(edited));
  });

  test('a reused path cannot authorize removal of a replacement repository',
      () async {
    final plan = await main.planWorktreeRemoval(linked);
    final parked = client('parked');
    // Leave the old registration pointing at a new repository with the same path.
    Directory(linked.root).renameSync(parked.root);
    git(main, ['clone', '-q', '--no-local', '--', main.root, linked.root]);
    final before = registrations();
    await expectLater(
        main.planWorktreeRemoval(linked), throwsA(isA<GitError>()));
    await expectLater(
        main.removeWorktree(plan, force: false, current: () => true),
        throwsA(isA<GitError>()));
    expect(registrations(), before);
    expect(Directory(p.join(linked.root, '.git')).existsSync(), isTrue);
    expect(file(linked, tracked).readAsBytesSync(), utf8.encode(base));
    expect(file(parked, tracked).readAsBytesSync(), utf8.encode(base));
  });

  test('ignored bytes block a new plan and invalidate an earlier clean plan',
      () async {
    final plan = await main.planWorktreeRemoval(linked);
    final before = registrations();
    put(linked, ignored, extra);
    expect(status(linked), isEmpty);
    expect(git(linked, ['check-ignore', '--', ignored]).trim(), ignored);
    await expectLater(
        main.planWorktreeRemoval(linked), throwsA(isA<GitError>()));
    await expectLater(
        main.removeWorktree(plan, force: false, current: () => true),
        throwsA(isA<GitError>()));
    expect(registrations(), before);
    expect(file(linked, ignored).readAsBytesSync(), utf8.encode(extra));
  });

  test(
      'untracked-only changes require consent and changed bytes invalidate consent',
      () async {
    put(linked, loose, extra);
    final plan = await main.planWorktreeRemoval(linked);
    expect(plan.dirty, isTrue);
    expect(plan.changes, ['?? $loose']);
    final before = registrations();
    await expectLater(
        main.removeWorktree(plan, force: false, current: () => true),
        throwsA(isA<GitError>()));
    expect(file(linked, loose).readAsBytesSync(), utf8.encode(extra));
    put(linked, loose, edited);
    expect(status(linked), '?? $loose\x00');
    await expectLater(
        main.removeWorktree(plan, force: true, current: () => true),
        throwsA(isA<GitError>()));
    expect(file(linked, loose).readAsBytesSync(), utf8.encode(edited));
    expect(registrations(), before);
  });

  test(
      'partial staging and loose bytes survive cancellation until explicitly confirmed',
      () async {
    final other = sibling(), branches = refs(), before = registrations();
    put(linked, tracked, staged);
    git(linked, ['add', '--', tracked]);
    put(linked, tracked, edited);
    put(linked, loose, extra);
    final stagedIndex = index(linked);
    final plan = await main.planWorktreeRemoval(linked);
    expect(plan.dirty, isTrue);
    expect(plan.changes, unorderedEquals(['MM $tracked', '?? $loose']));
    await expectLater(
        main.removeWorktree(plan, force: false, current: () => true),
        throwsA(isA<GitError>()));
    await expectLater(
        main.removeWorktree(plan, force: true, current: () => false),
        throwsA(isA<GitError>()));
    expect(registrations(), before);
    expect(index(linked), stagedIndex);
    expect(status(linked), 'MM $tracked\x00?? $loose\x00');
    expect(file(linked, tracked).readAsBytesSync(), utf8.encode(edited));
    expect(file(linked, loose).readAsBytesSync(), utf8.encode(extra));

    // Explicit confirmation is scoped to this test's disposable linked tree.
    final confirmed = await main.planWorktreeRemoval(linked);
    expect(confirmed.changes, unorderedEquals(['MM $tracked', '?? $loose']));
    await main.removeWorktree(confirmed, force: true, current: () => true);
    await verifyRemoved(other, branches);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
