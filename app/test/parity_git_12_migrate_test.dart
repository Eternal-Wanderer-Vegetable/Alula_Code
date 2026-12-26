import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late GitCli target, source;
  late AlulaGitRunner commands;
  late String prior;
  const tracked = '中文 😀.txt', loose = 'nested/loose.txt';
  const ignored = 'local/config.copy', excluded = 'local/private.bin';
  const base = '\uFEFFbase 👩‍💻\r\nlast\r\n';
  const staged = '\uFEFFstaged 👩‍💻\r\nlast\r\n';
  const disk = '\uFEFFstaged 👩‍💻\r\n未暂存 😀\r\n';
  const extra = '\uFEFF未跟踪 🧪\r\n';

  File file(GitCli repo, String path) => File(p.join(repo.root, path));
  void put(GitCli repo, String path, String text) {
    final output = file(repo, path);
    output.parent.createSync(recursive: true);
    output.writeAsBytesSync(utf8.encode(text));
  }

  String git(GitCli repo, List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: repo.root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(GitCli repo, String ref) =>
      git(repo, ['rev-parse', '--verify', ref]);
  String index(GitCli repo) => git(repo, ['ls-files', '--stage', '-z']);
  String status(GitCli repo) =>
      git(repo, ['status', '--porcelain', '--untracked-files=all', '-z']);
  List<String> stashes() => const LineSplitter()
      .convert(git(target, ['stash', 'list', '--format=%H']));
  List<Object?> snapshot(GitCli repo) => [
        oid(repo, 'HEAD'),
        index(repo),
        status(repo),
        for (final name in [
          tracked,
          loose,
          ignored,
          excluded,
          'source-only.txt'
        ])
          file(repo, name).existsSync()
              ? file(repo, name).readAsBytesSync()
              : null
      ];
  void partial() {
    put(source, tracked, staged);
    git(source, ['add', '--', tracked]);
    put(source, tracked, disk);
    put(source, loose, extra);
    expect(status(source), 'MM $tracked\x00?? $loose\x00');
  }

  Future<void> migrate() async {
    final plan = await target.planWorktreeMigration(source);
    await target.migrateWorktreeChanges(plan, current: () => true);
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-migrate-');
    addTearDown(() => deleteWatchedFixture(temp));
    final profile = temp.resolveSymbolicLinksSync();
    commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    target = GitCli(root: p.join(profile, 'main'), commands: commands);
    source = GitCli(root: p.join(profile, 'source 中文'), commands: commands);
    Directory(target.root).createSync();
    git(target, ['init', '-q', '-b', 'main']);
    for (final setting in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'core.autocrlf': 'false',
      'merge.conflictStyle': 'merge',
      'rerere.enabled': 'false',
      'stash.index': 'false',
    }.entries) {
      git(target, ['config', '--local', setting.key, setting.value]);
    }
    put(target, tracked, base);
    put(target, '.gitignore', '/local/\n');
    git(target, ['add', '.']);
    git(target, ['commit', '-qm', 'base']);
    put(target, tracked, 'unrelated stash\n');
    git(target, ['stash', 'push', '-qm', 'keep me']);
    prior = oid(target, 'refs/stash');
    git(target, ['worktree', 'add', '-q', '-b', 'topic', source.root, 'main']);
    put(source, 'source-only.txt', 'committed only on topic\n');
    git(source, ['add', 'source-only.txt']);
    git(source, ['commit', '-qm', 'source branch']);
    for (final repo in [target, source]) {
      final owner = repo == target ? 'target' : 'source';
      put(repo, ignored, '$owner matching ignored\n');
      put(repo, excluded, '$owner ignored\n');
    }
  });

  for (final withIndex in [false, true]) {
    test(
        'migrating ${withIndex ? "partially staged" : "unstaged"} and untracked bytes leaves ignored files in place',
        () async {
      if (withIndex) {
        partial();
      } else {
        put(source, tracked, disk);
        put(source, loose, extra);
      }
      final main = oid(target, 'HEAD'), topic = oid(source, 'HEAD');
      final before = index(target);
      final stagedBlob = oid(source, ':$tracked');
      await migrate();
      expect(oid(target, 'HEAD'), main);
      expect(oid(source, 'HEAD'), topic);
      expect(index(target), before);
      expect(status(target), ' M $tracked\x00?? $loose\x00');
      expect(file(target, tracked).readAsBytesSync(), utf8.encode(disk));
      expect(file(target, loose).readAsBytesSync(), utf8.encode(extra));
      expect(file(target, 'source-only.txt').existsSync(), isFalse);
      expect(status(source), isEmpty);
      expect(oid(source, ':$tracked'), oid(source, 'HEAD:$tracked'));
      expect(file(source, tracked).readAsBytesSync(), utf8.encode(base));
      expect(file(source, loose).existsSync(), isFalse);
      for (final repo in [target, source]) {
        final owner = repo == target ? 'target' : 'source';
        expect(file(repo, ignored).readAsStringSync(),
            '$owner matching ignored\n');
        expect(file(repo, excluded).readAsStringSync(), '$owner ignored\n');
      }
      final remaining = stashes();
      expect(remaining.last, prior);
      if (!withIndex) {
        expect(remaining, [prior]);
      } else if (remaining.first != prior) {
        expect(oid(target, '${remaining.first}^2:$tracked'), stagedBlob);
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }

  for (final collision in ['working', 'staged', 'untracked', 'ignored']) {
    test('rejects a $collision target collision before moving any source file',
        () async {
      partial();
      if (collision == 'ignored') {
        put(target, '.gitignore', '/local/\n/$loose\n');
        git(target, ['commit', '-qam', 'exclude the incoming path here only']);
      }
      final trackedCollision = collision == 'working' || collision == 'staged';
      put(target, trackedCollision ? tracked : loose, 'keep target changes\n');
      if (collision == 'staged') git(target, ['add', '--', tracked]);
      if (collision == 'ignored') {
        expect(status(target), isEmpty);
        expect(git(target, ['check-ignore', '--', loose]), loose);
      }
      final original = snapshot(source), destination = snapshot(target);
      await expectLater(
          target.planWorktreeMigration(source), throwsA(isA<GitError>()));
      expect(snapshot(source), original);
      expect(snapshot(target), destination);
      expect(stashes(), [prior]);
    });
  }

  test(
      'changing only the source index during confirmation invalidates the plan',
      () async {
    partial();
    final plan = await target.planWorktreeMigration(source);
    final oldIndex = index(source), oldStatus = status(source);
    // Replace only the index blob, leaving working bytes and timestamps intact.
    final replacement = oid(source, '$prior:$tracked');
    git(source,
        ['update-index', '--cacheinfo', '100644', replacement, tracked]);
    expect(index(source), isNot(oldIndex));
    expect(oid(source, ':$tracked'), replacement);
    expect(status(source), oldStatus);
    final original = snapshot(source), destination = snapshot(target);
    await expectLater(target.migrateWorktreeChanges(plan, current: () => true),
        throwsA(isA<GitError>()));
    expect(snapshot(source), original);
    expect(snapshot(target), destination);
    expect(stashes(), [prior]);
  });

  test('rejects an unrelated source, self, wrong destination and cancellation',
      () async {
    // The only local files here are ignored.
    await expectLater(
        target.planWorktreeMigration(source), throwsA(isA<GitError>()));
    partial();
    final original = snapshot(source), destination = snapshot(target);
    final outside = GitCli(
        root: p.join(p.dirname(target.root), 'outside'), commands: commands);
    git(target, ['clone', '-q', '--no-local', target.root, outside.root]);
    put(outside, tracked, 'unrelated\n');
    for (final invalid in [outside, target]) {
      await expectLater(
          target.planWorktreeMigration(invalid), throwsA(isA<GitError>()));
    }
    final plan = await target.planWorktreeMigration(source);
    await expectLater(outside.migrateWorktreeChanges(plan, current: () => true),
        throwsA(isA<GitError>()));
    await expectLater(target.migrateWorktreeChanges(plan, current: () => false),
        throwsA(isA<GitError>()));
    expect(file(outside, tracked).readAsStringSync(), 'unrelated\n');
    expect(snapshot(source), original);
    expect(snapshot(target), destination);
    expect(stashes(), [prior]);
  });

  test(
      'diverged target keeps all conflict stages while the source index and untracked bytes recover from the retained stash',
      () async {
    partial();
    put(target, tracked, '\uFEFFtarget version\r\nlast\r\n');
    git(target, ['commit', '-qam', 'diverge on the same line']);
    final original = snapshot(source);
    final targetHead = oid(target, 'HEAD');
    final stagedBlob = oid(source, ':$tracked');
    final workBlob = git(source, ['hash-object', '--', tracked]);
    final looseBlob = git(source, ['hash-object', '--', loose]);
    final plan = await target.planWorktreeMigration(source);
    await expectLater(
        target.migrateWorktreeChanges(plan, current: () => true),
        throwsA(isA<GitError>()
            .having((error) => error.diagnostic, 'conflict', 'stashConflict')));
    expect(snapshot(source), original);
    expect(oid(target, 'HEAD'), targetHead);
    expect(status(target), contains('UU $tracked\x00'));
    expect(oid(target, ':1:$tracked'), oid(source, 'HEAD:$tracked'));
    expect(oid(target, ':2:$tracked'), oid(target, 'HEAD:$tracked'));
    expect(oid(target, ':3:$tracked'), workBlob);
    expect(
        file(target, tracked).readAsStringSync(),
        stringContainsInOrder(
            ['<<<<<<<', 'target version', '=======', '未暂存 😀', '>>>>>>>']));
    final remaining = stashes();
    expect(remaining, hasLength(2));
    expect(remaining.last, prior);
    final recovery = remaining.first;
    expect(oid(target, '$recovery^1'), oid(source, 'HEAD'));
    expect(oid(target, '$recovery^2:$tracked'), stagedBlob);
    expect(oid(target, '$recovery:$tracked'), workBlob);
    expect(oid(target, '$recovery^3:$loose'), looseBlob);
    expect(
        (await target.status(expandUntracked: true))
            .singleWhere((entry) => entry.path == tracked)
            .isConflict,
        isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
