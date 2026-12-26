import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const path = '共享 CANARY 😀.txt';
  const author = 'Source Author <source@example.invalid>';
  const message = '拣选 CANARY 👋\n\n正文';
  const local = '\ufeff无关内容 😀\r\n';
  late String root, base, source, head;
  late GitCli client;
  late GitOutput output;
  File file(String name) => File(p.join(root, name));

  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String ref) => git(['rev-parse', '--verify', ref]);
  String index() => git(['ls-files', '--stage', '-z']);
  String commit(String name, String text, {bool original = false}) {
    file(name).writeAsStringSync('$text\n');
    git(['add', '--', name]);
    git([
      'commit',
      if (original) '--author=$author',
      '-qm',
      original ? message : text
    ]);
    return oid('HEAD');
  }

  Future<GitCherryPickOutcome> pick(String hash, {bool Function()? current}) =>
      client.cherryPick(hash,
          expectedHead: head,
          expectedBranch: 'main',
          current: current ?? () => true);
  final refused = throwsA(isA<GitError>()
      .having((e) => e.message, 'redacted', isNot(contains('CANARY'))));

  void verifyPick(String text) {
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(git(['log', '-1', '--format=%P']), head);
    expect(git(['log', '-1', '--format=%an <%ae>']), author);
    expect(git(['log', '-1', '--format=%B']), message);
    expect(oid('refs/heads/source'), source);
    expect(file(path).readAsStringSync(), text);
    expect(oid(':0:$path'), oid('HEAD:$path'));
    expect(git(['ls-files', '-u']), isEmpty);
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-pick-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    git(['init', '-q', '-b', 'main']);
    for (final setting in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'tag.gpgSign': 'false',
      'core.autocrlf': 'false',
      'rerere.enabled': 'false',
    }.entries) {
      git(['config', '--local', setting.key, setting.value]);
    }
    file('keep').writeAsStringSync('base\n');
    git(['add', '--', 'keep']);
    base = commit(path, 'base');
    git(['checkout', '-qb', 'source']);
    source = commit(path, 'incoming', original: true);
    git(['checkout', '-q', 'main']);
    head = commit('ours', 'main');
    final commands = AlulaGitRunner(AlulaCore.load());
    output = GitOutput()
      ..configure(['cherry-pick', 'commit', 'status', 'log', 'rev-parse']);
    client = GitCli(root: root, commands: commands, output: output);
    addTearDown(commands.close);
    addTearDown(output.dispose);
    addTearDown(() {
      expect(output.running, isEmpty);
      final log = [
        output.exportDiagnostics(),
        ...output.rows.map((r) => r.text)
      ].join('\n');
      expect(log, isNot(contains('CANARY')));
      expect(log, isNot(contains(root)));
    });
  });

  test('abbreviated object beats a namesake branch and preserves local edits',
      () async {
    final abbreviation = source.substring(0, 12);
    git(['branch', abbreviation, base]);
    file('keep').writeAsStringSync(local);
    file('untracked').writeAsStringSync('extra');
    expect(
        await pick(abbreviation.toUpperCase()), GitCherryPickOutcome.completed);
    verifyPick('incoming\n');
    expect(oid('refs/heads/$abbreviation'), base);
    expect(file('keep').readAsBytesSync(), utf8.encode(local));
    expect(file('untracked').readAsStringSync(), 'extra');
    expect((await client.operationState()).operation, isNull);
  });

  test('a resolved conflict continues with the source author and message',
      () async {
    head = commit(path, 'local');
    expect(await pick(source), GitCherryPickOutcome.conflicts);
    expect(oid('HEAD'), head);
    expect(oid('CHERRY_PICK_HEAD'), source);
    final snapshot = await client.mergeSnapshot(path);
    expect(snapshot.ours.text, 'local\n');
    expect(snapshot.theirs.text, 'incoming\n');
    final bytes = utf8.encode('resolution\n');
    file(path).writeAsBytesSync(bytes);
    final done = await client.completeMerge(snapshot,
        savedBytes: bytes, current: () => true);
    expect(done.remainingConflicts, 0);
    final template = await client.commitTemplate(automatic: true);
    expect(template, message);
    await client.commit(template!);
    verifyPick('resolution\n');
    expect((await client.operationState()).operation, isNull);
  });

  test('a second pick is blocked and abort restores the original checkout',
      () async {
    head = commit(path, 'local');
    file('keep').writeAsStringSync(local);
    final before = index();
    expect(await pick(source), GitCherryPickOutcome.conflicts);
    final conflict = index();
    await expectLater(pick(source), refused);
    expect(index(), conflict);
    expect((await client.operationState()).head, source);
    await client.abortOperation(GitInProgress.cherryPick,
        expectedHead: source, current: () => true);
    expect(oid('HEAD'), head);
    expect(index(), before);
    expect(file(path).readAsStringSync(), 'local\n');
    expect(file('keep').readAsBytesSync(), utf8.encode(local));
    expect((await client.operationState()).operation, isNull);
  });

  test('an already applied change is empty and cleanup preserves other files',
      () async {
    git(['cherry-pick', source]);
    head = oid('HEAD');
    file('keep').writeAsStringSync(local);
    file('untracked').writeAsStringSync('extra');
    final before = index();
    expect(await pick(source), GitCherryPickOutcome.empty);
    expect(oid('HEAD'), head);
    expect(index(), before);
    expect(file('keep').readAsBytesSync(), utf8.encode(local));
    expect(file('untracked').readAsStringSync(), 'extra');
    expect((await client.operationState()).operation, isNull);
    expect(file('.git/CHERRY_PICK_HEAD').existsSync(), isFalse);
  });

  test('a root commit can be picked onto a detached checkout', () async {
    git(['switch', '--orphan', 'orphan']);
    final rootCommit = commit('root addition', 'new');
    git(['checkout', '-q', '--detach', head]);
    expect(
        await client.cherryPick(rootCommit,
            expectedHead: head, expectedBranch: 'HEAD', current: () => true),
        GitCherryPickOutcome.completed);
    expect(file('root addition').readAsStringSync(), 'new\n');
    expect(oid('HEAD^'), head);
    expect(oid('refs/heads/main'), head);
    expect(await client.currentBranch(), 'HEAD');
  });

  test('a failing prepare hook leaves the staged pick available for recovery',
      () async {
    git(['config', '--local', 'core.hooksPath', '.git/hooks']);
    final hook = file('.git/hooks/prepare-commit-msg');
    hook.parent.createSync(recursive: true);
    hook.writeAsStringSync('#!/bin/sh\necho CANARY >&2\nexit 1\n');
    if (!Platform.isWindows) {
      expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
    }
    await expectLater(pick(source), refused);
    expect(oid('HEAD'), head);
    expect(oid(':0:$path'), oid('$source:$path'));
    expect((await client.operationState()).head, source);
    expect(output.rows.where((r) => r.command == 'cherry-pick'), hasLength(1));
  });

  test('a changed branch after an empty pick prevents automatic abort',
      () async {
    git(['cherry-pick', source]);
    head = oid('HEAD');
    git(['branch', 'other']);
    var switched = false;
    output.addListener(() {
      if (!switched && output.rows.any((r) => r.command == 'cherry-pick')) {
        switched = true;
        git(['symbolic-ref', 'HEAD', 'refs/heads/other']);
      }
    });
    await expectLater(pick(source), refused);
    expect(switched, isTrue);
    expect(oid('HEAD'), head);
    expect((await client.operationState()).head, source);
    expect(output.rows.where((r) => r.command == 'cherry-pick'), hasLength(1));
  });

  test('ambiguous object prefixes stop before any object is selected',
      () async {
    expect(GitCherryPick.validateHash('ABCD'), isNull);
    expect(GitCherryPick.validateHash('f' * 64), isNull);
    expect(GitCherryPick.validateHash(' abc'), isNotNull);
    // Inject the multi-match response so the test does not depend on a
    // particular Git object database or hash algorithm.
    var calls = 0;
    final ambiguous = GitCli(
        root: root,
        runner: (_, args, {workingDirectory}) async {
          calls++;
          expect(args, ['rev-parse', '--disambiguate=abcd']);
          return ProcessResult(1, 0, 'abcd${'0' * 36}\nabcd${'1' * 36}\n', '');
        });
    await expectLater(
        ambiguous.cherryPick('ABCD',
            expectedHead: head, expectedBranch: 'main', current: () => true),
        refused);
    expect(calls, 1);
  });

  test('rejects revision syntax, tags, blobs and merges before dispatch',
      () async {
    git(['tag', '-a', '-m', 'annotated', 'tagged', source]);
    git(['merge', '--no-edit', '--no-ff', 'source']);
    head = oid('HEAD');
    final before = index();
    for (final invalid in [
      '',
      'abc',
      '0' * 65,
      'HEAD',
      '--abort',
      '$source^',
      '$source\n',
      '0' * 40,
      oid('refs/tags/tagged'),
      oid('HEAD:$path'),
      head
    ]) {
      await expectLater(pick(invalid), refused);
    }
    expect(oid('HEAD'), head);
    expect(index(), before);
    expect(output.rows.any((r) => r.command == 'cherry-pick'), isFalse);
  });

  test('cancellation, stale branch, changed HEAD or staged work cannot pick',
      () async {
    await expectLater(pick(source, current: () => false), refused);
    await expectLater(
        client.cherryPick(source,
            expectedHead: base, expectedBranch: 'main', current: () => true),
        refused);
    await expectLater(
        client.cherryPick(source,
            expectedHead: head, expectedBranch: 'other', current: () => true),
        refused);
    file('keep').writeAsStringSync('staged\n');
    git(['add', '--', 'keep']);
    final before = index();
    await expectLater(pick(source), refused);
    expect(oid('HEAD'), head);
    expect(index(), before);
    expect(output.rows.any((r) => r.command == 'cherry-pick'), isFalse);
  });

  test('native dispatch detects a branch switch at the very same HEAD',
      () async {
    git(['branch', 'other']);
    await expectLater(
        pick(source, current: () {
          if (output.running.any((op) => op.command == 'cherry-pick')) {
            git(['symbolic-ref', 'HEAD', 'refs/heads/other']);
          }
          return true;
        }),
        refused);
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/other');
    expect(oid('HEAD'), head);
    expect(file(path).readAsStringSync(), 'base\n');
    expect((await client.operationState()).operation, isNull);
  });

  test('native dispatch protects work staged after the initial status read',
      () async {
    await expectLater(
        pick(source, current: () {
          if (output.running.any((op) => op.command == 'cherry-pick')) {
            file('keep').writeAsStringSync('staged now\n');
            git(['add', '--', 'keep']);
          }
          return true;
        }),
        refused);
    expect(oid('HEAD'), head);
    expect(git(['show', ':0:keep']), 'staged now');
    expect(file(path).readAsStringSync(), 'base\n');
    expect((await client.operationState()).operation, isNull);
    expect(output.rows.singleWhere((r) => r.command == 'cherry-pick').exitCode,
        isNull);
  });
}
