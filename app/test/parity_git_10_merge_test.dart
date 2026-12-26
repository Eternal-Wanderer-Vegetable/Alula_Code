import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root, base;
  late GitCli git;
  late GitOutput output;
  late GitCommitDetails reader;
  const branch = 'refs/heads/topic';
  const tag = 'refs/tags/topic';
  const remote = 'refs/remotes/origin/topic';
  const path = '共享 CANARY 😀.txt';
  const keep = 'unrelated.txt';
  const local = '\ufeff我的修改 CANARY 👋\r\n';
  File file(String name) => File(p.join(root, name));

  String run(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String ref) => run(['rev-parse', '--verify', ref]);
  String index() => run(['ls-files', '--stage', '-z']);
  String commit(String name, String message) {
    file(name).writeAsStringSync('$message\n');
    run(['add', '-f', '--', name]);
    run(['commit', '-qm', message]);
    return oid('HEAD');
  }

  String topic([String name = path]) {
    run(['checkout', '-qb', 'topic']);
    final id = commit(name, 'incoming CANARY');
    run(['checkout', '-q', 'main']);
    return id;
  }

  GitRefChoice pick(GitReferenceCatalog catalog, String id) =>
      catalog.rows.singleWhere((item) => item.ref.id == id);
  Future<GitMergeOutcome> merge(String id) async {
    final catalog = await reader.referenceCatalog();
    return git.mergeReference(catalog, pick(catalog, id), current: () => true);
  }

  final refused = throwsA(isA<GitError>()
      .having((e) => e.message, 'redacted error', isNot(contains('CANARY'))));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-merge-ref-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    run(['init', '-q', '-b', 'main']);
    for (final setting in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'tag.gpgSign': 'false',
      'core.autocrlf': 'false',
      'merge.ff': 'true',
      'merge.autoStash': 'false',
      'rerere.enabled': 'false',
    }.entries) {
      run(['config', '--local', setting.key, setting.value]);
    }
    file(keep).writeAsStringSync('base\n');
    file('.gitignore').writeAsStringSync('ignored.txt\n');
    run(['add', '--', keep, '.gitignore']);
    base = commit(path, 'base');
    final commands = AlulaGitRunner(AlulaCore.load());
    output = GitOutput()..configure(['merge', 'commit', 'status', 'rev-parse']);
    git = GitCli(root: root, commands: commands, output: output);
    reader = GitCommitDetails(git);
    addTearDown(commands.close);
    addTearDown(output.dispose);
    addTearDown(reader.close);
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

  test('fast-forward uses the branch and its namesake tag is already merged',
      () async {
    final tip = topic();
    run(['tag', '-a', '-m', 'base tag', 'topic', base]);
    file(keep).writeAsStringSync(local);
    expect(await merge(branch), GitMergeOutcome.fastForward);
    expect(oid('HEAD'), tip);
    expect(oid(':0:$path'), oid('$tip:$path'));
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    final before = index();
    expect(await merge(tag), GitMergeOutcome.current);
    expect(oid('HEAD'), tip);
    expect(index(), before);
    expect(file(keep).readAsBytesSync(), utf8.encode(local));
    expect((await git.operationState()).operation, isNull);
  });

  test('a remote ref can fast-forward detached HEAD without moving main',
      () async {
    final tip = topic();
    run(['update-ref', remote, tip]);
    run(['checkout', '-q', '--detach', base]);
    expect(await merge(remote), GitMergeOutcome.fastForward);
    expect(oid('HEAD'), tip);
    expect(oid('refs/heads/main'), base);
    expect((await reader.referenceCatalog()).branch, isNull);
  });

  test('merged parents identify the annotated tag despite a newer namesake',
      () async {
    run(['checkout', '-qb', 'topic']);
    final tip = commit('topic.txt', 'incoming');
    commit('later.txt', 'later');
    run(['checkout', '-q', 'main']);
    run(['tag', '-a', '-m', 'annotated', 'topic', tip]);
    final head = commit('ours.txt', 'ours');
    expect(oid(tag), isNot(tip));
    expect(await merge(tag), GitMergeOutcome.merged);
    expect(run(['log', '-1', '--format=%P']), '$head $tip');
    expect(file('later.txt').existsSync(), isFalse);
    expect((await git.readStatus()).entries, isEmpty);
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/main');
  });

  test('a conflict survives failed abort, can retry, resolve and commit',
      () async {
    final tip = topic();
    final head = commit(path, 'ours');
    file(keep).writeAsStringSync(local);
    expect(await merge(branch), GitMergeOutcome.conflicts);
    final conflict = await git.mergeSnapshot(path);
    expect(conflict.ours.commit, head);
    expect(conflict.theirs.commit, tip);
    expect(conflict.resultText, contains('<<<<<<<'));
    final before = index();
    await expectLater(merge(branch), refused);
    Future<void> abort() => git.abortOperation(GitInProgress.merge,
        expectedHead: tip, current: () => true);
    final lock = file('.git/index.lock')..createSync();
    await expectLater(abort(), refused);
    expect(index(), before);
    expect(await git.isMergeSnapshotCurrent(conflict), isTrue);
    lock.deleteSync();
    await abort();
    expect(oid('HEAD'), head);
    expect(run(['ls-files', '-u']), isEmpty);
    expect(file(path).readAsStringSync(), 'ours\n');
    expect(file(keep).readAsBytesSync(), utf8.encode(local));

    expect(await merge(branch), GitMergeOutcome.conflicts);
    final snapshot = await git.mergeSnapshot(path);
    final bytes = utf8.encode('resolved 👋\n');
    file(path).writeAsBytesSync(bytes);
    final done = await git.completeMerge(snapshot,
        savedBytes: bytes, current: () => true);
    expect(done.remainingConflicts, 0);
    expect((await git.operationState()).head, tip);
    await git.commit('resolved merge');
    expect(run(['log', '-1', '--format=%P']), '$head $tip');
    expect(oid('HEAD:$path'), done.stagedId);
    expect((await git.operationState()).operation, isNull);
    expect(file(keep).readAsBytesSync(), utf8.encode(local));
  });

  for (final name in [path, 'ignored.txt', 'untracked.txt']) {
    test('does not overwrite colliding local content at $name', () async {
      topic(name);
      if (name == path) {
        file(name).writeAsStringSync('staged\n');
        run(['add', '--', name]);
      }
      file(name).writeAsStringSync(local);
      final before = index();
      await expectLater(merge(branch), refused);
      expect(index(), before);
      expect(file(name).readAsBytesSync(), utf8.encode(local));
      expect(oid('HEAD'), base);
      expect((await git.operationState()).operation, isNull);
    });
  }

  test('rejects stale or cancelled selections including a replaced tag object',
      () async {
    final tip = topic();
    run(['tag', '-a', '-m', 'first', 'topic', tip]);
    final catalog = await reader.referenceCatalog();
    final item = pick(catalog, branch);
    final other = await reader.referenceCatalog();
    await expectLater(
        git.mergeReference(catalog, item, current: () => false), refused);
    await expectLater(
        git.mergeReference(other, item, current: () => true), refused);
    await expectLater(
        GitCli(root: p.dirname(root))
            .mergeReference(catalog, item, current: () => true),
        refused);
    run(['tag', '-fa', '-m', 'second', 'topic', tip]);
    await expectLater(
        git.mergeReference(catalog, pick(catalog, tag), current: () => true),
        refused);
    run(['checkout', '-qb', 'same-head']);
    await expectLater(
        git.mergeReference(catalog, item, current: () => true), refused);
    expect(oid('HEAD'), base);
    expect(output.rows.any((row) => row.command == 'merge'), isFalse);
    run(['symbolic-ref', 'HEAD', 'refs/heads/unborn']);
    await expectLater(merge(branch), refused);
  });

  test('native precondition rejects a ref moved after catalog validation',
      () async {
    topic();
    run(['checkout', '-qb', 'other']);
    final replacement = commit('other.txt', 'other');
    run(['checkout', '-q', 'main']);
    final catalog = await reader.referenceCatalog();
    await expectLater(
        git.mergeReference(catalog, pick(catalog, branch), current: () {
          if (output.running.any((op) => op.command == 'merge')) {
            run(['update-ref', branch, replacement]);
          }
          return true;
        }),
        refused);
    expect(oid(branch), replacement);
    expect(oid('HEAD'), base);
    expect(file('other.txt').existsSync(), isFalse);
    expect(run(['status', '--porcelain']), isEmpty);
  });
}
