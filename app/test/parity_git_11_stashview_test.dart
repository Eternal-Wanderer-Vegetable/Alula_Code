import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_multi_diff.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late Directory profile;
  late String root, base;
  late GitCli client;
  const branch = 'topic/one';
  const description = '相同说明: 👩‍💻';
  const tracked = 'both.txt', renamed = '改名 😀.txt', loose = 'nested/未跟踪.txt';
  String text(String value) => '👩‍💻 e\u0301\r\n$value\r\n';
  File file(String path) => File(p.join(root, path));
  void put(String path, String value) {
    final target = file(path);
    target.parent.createSync(recursive: true);
    target.writeAsStringSync('\uFEFF${text(value)}');
  }

  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String push({bool include = false, String? message = description}) {
    git([
      'stash',
      'push',
      if (include) '-u',
      if (message != null) ...['-m', message]
    ]);
    return git(['rev-parse', 'refs/stash']);
  }

  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-stash-view-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = p.join(profile.resolveSymbolicLinksSync(), 'repo');
    Directory(root).createSync();
    git(['init', '-q', '-b', branch]);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    put(tracked, 'base');
    put('old.txt', 'rename');
    put('removed.txt', 'removed');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    base = git(['rev-parse', 'HEAD']);
    final commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    client = GitCli(root: root, commands: commands);
  });

  Future<GitMultiInput> open(GitStashEntry entry) async {
    final (entry: current, :changes) = await client.stashChanges(entry);
    expect(changes.info.id, entry.id);
    expect(changes.parent, entry.parents.first);
    final input = GitMultiInput.stash(current, changes);
    expect(input.root, root);
    expect(input.id, 'stash-${entry.id}');
    expect(input.title, 'Git Stash ${current.label}');
    expect(input.group, isNull);
    return input;
  }

  Future<GitMultiSnapshot> read(GitMultiInput input, String path) async {
    final item = input.files.singleWhere((f) => f.path == path);
    final reader = GitMultiReader(client);
    try {
      final snapshot = await reader.read(input, item,
          (_) => fail('A stored version must not consult an editor buffer'));
      expect(snapshot.editable, isFalse);
      expect(snapshot.dirty, isFalse);
      return snapshot;
    } finally {
      reader.close();
    }
  }

  test(
      'renames, partial staging and nested untracked files use immutable read-only sides',
      () async {
    git(['mv', 'old.txt', renamed]);
    git(['rm', '-q', 'removed.txt']);
    put(tracked, 'index\r\ntail');
    git(['add', '--', tracked]);
    put(tracked, 'index\r\nworking');
    put(loose, 'untracked');
    final stash = push(include: true);
    final entry = (await client.listStashes()).single;
    expect(entry.root, root);
    expect(entry.id, stash);
    expect(entry.branch, branch);
    expect(entry.description, description);
    expect(entry.label, '#0: $description');
    expect(entry.parents, git(['log', '-1', '--format=%P', stash]).split(' '));
    expect(entry.parents, hasLength(3));
    expect(entry.parents.first, base);
    expect(
        git(['show', '$stash^2:$tracked']), text('index\r\ntail').trimRight());

    // A newer HEAD, staged edit, and same-named files on disk cannot replace
    // the stored versions. The reader also must not stage or restore a file.
    put(tracked, 'later commit');
    git(['commit', '-qam', 'later']);
    put(tracked, 'live index');
    git(['add', '--', tracked]);
    put(tracked, 'live disk');
    put(loose, 'live loose');
    final index = git(['ls-files', '--stage', '-z']);
    final head = git(['rev-parse', 'HEAD']);
    final input = await open(entry);
    expect(input.files.map((f) => f.label),
        unorderedEquals([tracked, 'old.txt → $renamed', 'removed.txt', loose]));
    final both = await read(input, tracked);
    expect((both.leftLabel, both.rightLabel), (base, stash));
    expect((both.left, both.right), (text('base'), text('index\r\nworking')));
    final moved = await read(input, renamed);
    expect((moved.left, moved.right), (text('rename'), text('rename')));
    final removed = await read(input, 'removed.txt');
    expect((removed.left, removed.right), (text('removed'), null));
    final added = await read(input, loose);
    expect((added.leftLabel, added.rightLabel), (null, entry.parents[2]));
    expect((added.left, added.right), (null, text('untracked')));
    expect(git(['ls-files', '--stage', '-z']), index);
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['rev-parse', 'refs/stash']), stash);
    expect(file(tracked).readAsBytesSync(),
        utf8.encode('\uFEFF${text('live disk')}'));
    expect(file(loose).readAsBytesSync(),
        utf8.encode('\uFEFF${text('live loose')}'));
    expect(file(renamed).existsSync(), isFalse);
    expect(file('removed.txt').existsSync(), isTrue);
  });

  test(
      'same-name stashes follow the object across external pushes and reject dropped entries',
      () async {
    expect(await client.listStashes(), isEmpty);
    put(tracked, 'older');
    final older = push();
    final selected = (await client.listStashes()).single;
    put(tracked, 'newer');
    final newer = push();
    final rows = await client.listStashes();
    expect(rows.map((r) => (r.index, r.id)), [(0, newer), (1, older)]);
    expect(rows.map((r) => r.label), ['#0: $description', '#1: $description']);
    final previous = await open(selected);
    final latest = await open(rows.first);
    expect(previous.title, 'Git Stash #1: $description');
    expect(previous.id, isNot(latest.id));
    expect((await read(previous, tracked)).right, text('older'));
    expect((await read(latest, tracked)).right, text('newer'));
    git(['stash', 'drop', '-q', 'stash@{1}']);
    // The commit is still in the object database, but no longer a stash.
    expect(git(['cat-file', '-t', older]), 'commit');
    await expectLater(client.stashChanges(selected), throwsA(isA<GitError>()));
    expect((await client.listStashes()).single.id, newer);
    git(['stash', 'drop', '-q', 'stash@{0}']);
    expect(await client.listStashes(), isEmpty);
    await expectLater(
        client.stashChanges(rows.first), throwsA(isA<GitError>()));
  });

  test('an untracked-only WIP can be reopened with a fresh reader', () async {
    put(loose, 'only');
    final id = push(include: true, message: null);
    final entry = (await client.listStashes()).single;
    expect(entry.branch, branch);
    expect(entry.description, startsWith('WIP ('));
    expect(entry.description, endsWith(' base)'));
    for (var i = 0; i < 2; i++) {
      final input = await open(entry);
      expect(input.files.single.path, loose);
      final added = await read(input, loose);
      expect(added.left, isNull);
      expect(added.right, text('only'));
      expect(added.rightLabel, git(['rev-parse', '$id^3']));
    }
    expect(file(loose).existsSync(), isFalse);
  });

  test('another worktree cannot open a selection from the original root',
      () async {
    put(tracked, 'shared stash');
    final stash = push();
    final original = (await client.listStashes()).single;
    final linked = p.join(profile.resolveSymbolicLinksSync(), 'linked');
    git(['worktree', 'add', '-q', '--detach', linked, 'HEAD']);
    final commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    final other = GitCli(root: linked, commands: commands);
    expect((await other.listStashes()).single.id, stash);
    await expectLater(other.stashChanges(original), throwsA(isA<GitError>()));
  });
}
