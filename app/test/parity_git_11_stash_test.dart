import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late GitCli client;
  late GitOutput output;
  late String root, head;
  late File tracked, extra, ignored;
  const path = 'tracked CANARY.txt';
  const untracked = '未跟踪 CANARY.txt';
  const message = '临时修改 👩‍💻 CANARY';
  String content({bool staged = false, bool unstaged = false}) {
    final lines = List.generate(32, (i) => 'line $i');
    if (staged) lines[3] = 'index 😀';
    if (unstaged) lines[27] = 'working tree 👩‍💻';
    return '\uFEFF${lines.join('\r\n')}\r\n';
  }

  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String rev) => git(['rev-parse', '--verify', rev]);
  String blob(String name) => git(['hash-object', '--', name]);

  void edit() {
    tracked.writeAsStringSync(content(staged: true));
    git(['add', '--', path]);
    tracked.writeAsStringSync(content(staged: true, unstaged: true));
    extra.writeAsStringSync('extra CANARY\n');
  }

  void unchanged(String index) {
    expect(oid(':$path'), index);
    expect(tracked.readAsBytesSync(),
        utf8.encode(content(staged: true, unstaged: true)));
    expect(extra.readAsStringSync(), 'extra CANARY\n');
    expect(ignored.readAsStringSync(), 'ignored CANARY\n');
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-stash-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    git(['init', '-q', '-b', 'main']);
    for (final entry in {
      'user.name': 'Alice',
      'user.email': 'alice@example.invalid',
      'core.autocrlf': 'false',
      'core.whitespace': 'cr-at-eol',
      'commit.gpgSign': 'false',
    }.entries) {
      git(['config', '--local', entry.key, entry.value]);
    }
    tracked = File(p.join(root, path))..writeAsStringSync(content());
    extra = File(p.join(root, untracked));
    File(p.join(root, '.gitignore')).writeAsStringSync('ignored.txt\n');
    ignored = File(p.join(root, 'ignored.txt'))
      ..writeAsStringSync('ignored CANARY\n');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    head = oid('HEAD');
    final runner = AlulaGitRunner(AlulaCore.load());
    output = GitOutput()..configure(['stash', 'status', 'rev-parse']);
    addTearDown(output.dispose);
    addTearDown(runner.close);
    client = GitCli(root: root, commands: runner, output: output);
    addTearDown(() {
      expect(oid('HEAD'), head);
      expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
      expect(ignored.readAsStringSync(), 'ignored CANARY\n');
      expect(output.running, isEmpty);
      final logs = [
        output.exportDiagnostics(),
        ...output.rows.map((row) => row.text)
      ].join('\n');
      for (final value in [
        'CANARY',
        root,
        '--include-untracked',
        '--staged',
        '--message',
        'Saved working directory',
        'No local changes to save'
      ]) {
        expect(logs, isNot(contains(value)));
      }
    });
  });

  for (final mode in [
    GitStashMode.tracked,
    GitStashMode.includeUntracked,
    GitStashMode.staged
  ]) {
    test(
        '${mode.name} preserves the right parts of a partially staged file and restores them',
        () async {
      edit();
      final index = oid(':$path'), disk = blob(path), loose = blob(untracked);
      final staged = mode == GitStashMode.staged;
      final include = mode == GitStashMode.includeUntracked;
      final stash = await client.createStash(mode,
          message: message, head: head, current: () => true);
      expect(stash, oid('refs/stash'));
      expect(git(['log', '-1', '--format=%s', stash]), endsWith(message));
      expect(git(['log', '-1', '--format=%P', stash]).split(' '),
          hasLength(include ? 3 : 2));
      expect(oid('$stash^1'), head);
      expect(oid('$stash^2:$path'), index);
      expect(oid('$stash:$path'), staged ? index : disk);
      expect(oid(':$path'), oid('HEAD:$path'));
      expect(tracked.readAsBytesSync(), utf8.encode(content(unstaged: staged)));
      expect(extra.existsSync(), !include);
      if (include) {
        expect(git(['ls-tree', '-z', '--name-only', '$stash^3']),
            '$untracked\x00');
        expect(oid('$stash^3:$untracked'), loose);
      } else {
        expect(blob(untracked), loose);
      }
      expect(ignored.readAsStringSync(), 'ignored CANARY\n');
      expect(output.rows.any((r) => r.command == 'stash' && r.exitCode == 0),
          isTrue);

      // Save the remaining hunk separately so Git can apply the original
      // index to a clean tree, then merge back that disjoint worktree edit.
      if (staged) git(['stash', 'push', '-q', '-m', 'remainder']);
      git(['stash', 'apply', '-q', '--index', stash]);
      if (staged) git(['stash', 'apply', '-q', 'refs/stash']);
      unchanged(index);
    });
  }

  test(
      'ignored files and ineligible untracked files do not reuse a previous stash',
      () async {
    edit();
    final previous = await client.createStash(GitStashMode.tracked,
        head: head, current: () => true);
    expect(previous, oid('refs/stash'));
    expect(git(['log', '-1', '--format=%s', previous]), contains('base'));
    for (final mode in [
      GitStashMode.tracked,
      GitStashMode.staged,
      GitStashMode.includeUntracked
    ]) {
      if (mode == GitStashMode.includeUntracked) extra.deleteSync();
      await expectLater(
          client.createStash(mode, head: head, current: () => true),
          throwsA(isA<GitError>()));
      expect(git(['stash', 'list', '--format=%H']), previous);
    }
  });

  test(
      'the staged command requires released Git 2.35 and never falls back to a full stash',
      () async {
    for (final version in [
      null,
      'unknown',
      '2.34.9',
      '2.35.0-rc1',
      '2.35.0.rc1'
    ]) {
      expect(gitSupportsStagedStash(version), isFalse, reason: version);
    }
    for (final version in ['2.35', '2.35.0.windows.1', '2.46.1', '3.0.0']) {
      expect(gitSupportsStagedStash(version), isTrue, reason: version);
    }
    edit();
    final index = oid(':$path');
    final legacy = GitCli(
        root: root,
        runner: processRunnerUtf8,
        resolveInstallation: () async =>
            const GitInstallation('ready', path: 'git', version: '2.34.9'));
    await expectLater(
        legacy.createStash(GitStashMode.staged,
            head: head, current: () => true),
        throwsA(isA<GitError>()
            .having((e) => e.message, 'minimum', contains('2.35'))));
    unchanged(index);
    expect(git(['stash', 'list']), isEmpty);
  });

  test('a template alone never becomes a stash message', () {
    String fromInput(bool use, String? template) => gitStashPrefill(
        useCommitInput: use, input: message, template: template);
    expect(fromInput(false, null), isEmpty);
    expect(fromInput(true, message), isEmpty);
    expect(fromInput(true, ''), message);
    expect(fromInput(true, 'other'), message);
    expect(gitStashMessageError('😀' * 2048), isNull);
    expect(gitStashMessageError('😀' * 2049), isNotNull);
    expect(gitStashMessageError('a\x00b'), isNotNull);
  });

  test('cancellation, stale HEAD and a Git lock preserve edits and allow retry',
      () async {
    edit();
    final index = oid(':$path');
    Future<String> save({String? expected, bool active = true}) =>
        client.createStash(GitStashMode.includeUntracked,
            head: expected ?? head, message: message, current: () => active);
    Future<void> reject(Future<String> attempt) async {
      await expectLater(
          attempt,
          throwsA(isA<GitError>().having(
              (e) => e.message, 'safe message', isNot(contains('CANARY')))));
      expect(git(['stash', 'list']), isEmpty);
      unchanged(index);
    }

    await reject(save(active: false));
    await reject(save(expected: 'f' * head.length));
    final lock = File(p.join(root, '.git', 'index.lock'))
      ..writeAsStringSync('owned lock');
    await reject(save());
    expect(lock.readAsStringSync(), 'owned lock');
    lock.deleteSync();
    final stash = await save();
    expect(git(['log', '-1', '--format=%s', stash]), endsWith(message));
    git(['stash', 'apply', '-q', '--index', stash]);
    unchanged(index);
  });

  test('overlapping edits report a stored stash when staged cleanup fails',
      () async {
    final staged = content(staged: true);
    tracked.writeAsStringSync(staged);
    git(['add', '--', path]);
    final index = oid(':$path');
    // Git stores the index before reversing its patch in the working tree.
    // Replacing the very same line makes that reverse patch inapplicable.
    final disk = staged.replaceFirst('index 😀', 'later CANARY 👩‍💻');
    tracked.writeAsStringSync(disk);
    await expectLater(
        client.createStash(GitStashMode.staged,
            head: head, message: message, current: () => true),
        throwsA(isA<GitError>().having(
            (e) => e.message,
            'partial failure',
            allOf(contains('已写入储藏'), isNot(contains('CANARY')),
                isNot(contains('patch failed')), isNot(contains(root))))));

    final stash = oid('refs/stash');
    expect(git(['stash', 'list', '--format=%H']), stash);
    expect(oid('$stash^1'), head);
    expect(oid('$stash:$path'), index);
    expect(oid('$stash^2:$path'), index);
    expect(tracked.readAsBytesSync(), utf8.encode(disk));
    git(['restore', '--source=$stash^2', '--staged', '--', path]);
    expect(oid(':$path'), index);
    expect(tracked.readAsBytesSync(), utf8.encode(disk));
  });
}
