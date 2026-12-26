import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root;
  late GitCli client;
  const path = '中文 CANARY/😀 [x].txt';
  const other = '中文 CANARY/😀 x.txt';
  File file(String name) => File(p.join(root, name));
  void put(String name, String text) {
    final target = file(name);
    target.parent.createSync(recursive: true);
    target.writeAsStringSync(text);
  }

  String git(List<String> args, {int exit = 0}) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, exit, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String ref) => git(['rev-parse', '--verify', ref]);
  String index() => git(['ls-files', '-u', '-z']);
  void commit(String name) {
    git(['add', '-A']);
    git(['commit', '-qm', name]);
  }

  void diverge(void Function() current, void Function() incoming) {
    commit('base');
    git(['checkout', '-qb', 'topic']);
    incoming();
    commit('topic');
    git(['checkout', '-q', 'main']);
    current();
    commit('main');
  }

  final refused = throwsA(isA<GitError>()
      .having((e) => e.message, 'safe message', isNot(contains('CANARY'))));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-merge-editor-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    git(['init', '-q', '-b', 'main']);
    for (final setting in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'core.autocrlf': 'false',
      'core.safecrlf': 'false',
      'merge.conflictStyle': 'merge',
      'rerere.enabled': 'false',
    }.entries) {
      git(['config', '--local', setting.key, setting.value]);
    }
    final commands = AlulaGitRunner(AlulaCore.load());
    final output = GitOutput()
      ..configure(['ls-files', 'cat-file', 'rev-parse']);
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
    put(path, 'base\n');
  });

  test('literal path reads exact blobs and notices a replaced stage', () async {
    put(other, 'another base\n');
    diverge(() {
      put(path, '\ufeff当前 CANARY 😀\r\n');
      put(other, 'current neighbour\n');
    }, () {
      put(path, '传入 👋\n');
      put(other, 'incoming neighbour\n');
    });
    git(['merge', 'topic'], exit: 1);
    final before = index(), bytes = file(path).readAsBytesSync();
    final snapshot = await client.mergeSnapshot(path);
    expect(snapshot.root, root);
    expect(snapshot.path, path);
    expect(snapshot.resultPath, p.normalize(file(path).path));
    expect(snapshot.resultText, utf8.decode(bytes));
    expect(snapshot.rebasing, isFalse);
    expect(snapshot.input1, same(snapshot.theirs));
    expect(snapshot.input2, same(snapshot.ours));
    expect(snapshot.ours.commit, oid('HEAD'));
    expect(snapshot.theirs.commit, oid('MERGE_HEAD'));
    final stages = [snapshot.base!, snapshot.ours, snapshot.theirs];
    expect(
        stages.map((s) => s.text), ['base\n', '当前 CANARY 😀\r\n', '传入 👋\n']);
    expect(stages.map((s) => s.title), ['Base', 'Current', 'Incoming']);
    for (final (i, stage) in stages.indexed) {
      expect(stage.stage, i + 1);
      expect(stage.id, oid(':${i + 1}:$path'));
      expect(stage.mode, '100644');
    }
    expect(await client.isMergeSnapshotCurrent(snapshot), isTrue);
    await expectLater(client.mergeDeleteStages(path), refused);
    await expectLater(client.mergeSnapshot('../$path'), refused);
    await expectLater(client.mergeSnapshot(snapshot.resultPath), refused);
    expect(index(), before);
    expect(file(path).readAsBytesSync(), bytes);

    // Keep the same path, HEADs and UU status but replace the incoming ID.
    final update = await Process.start(
        'git', ['update-index', '-z', '--index-info'],
        workingDirectory: root);
    final replacement = oid(':3:$other');
    update.stdin.add(utf8.encode('100644 $replacement 3\t$path\x00'));
    await update.stdin.close();
    expect(await update.exitCode, 0);
    expect(oid(':3:$path'), replacement);
    expect(await client.isMergeSnapshotCurrent(snapshot), isFalse);
    final next = await client.mergeSnapshot(path);
    expect(next.theirs.text, 'incoming neighbour\n');
    expect(snapshot.theirs.text, '传入 👋\n');
    git(['add', '-A']);
    expect(await client.isMergeSnapshotCurrent(next), isFalse);
    await expectLater(client.mergeSnapshot(path), refused);
  });

  test('both-added has no base, modify/delete only compares real stages',
      () async {
    const added = 'both-added.txt';
    put(other, 'other base\n');
    diverge(() {
      put(added, 'current addition\n');
      put(path, 'current modification\n');
      file(other).deleteSync();
    }, () {
      put(added, 'incoming addition\n');
      file(path).deleteSync();
      put(other, 'incoming modification\n');
    });
    git(['merge', 'topic'], exit: 1);
    final before = index();
    final result = await client.mergeSnapshot(added);
    expect(result.base, isNull);
    expect(result.ours.text, 'current addition\n');
    expect(result.theirs.text, 'incoming addition\n');
    await expectLater(client.mergeDeleteStages(added), refused);
    for (final (name, stage, text) in [
      (path, 2, 'current modification\n'),
      (other, 3, 'incoming modification\n')
    ]) {
      await expectLater(client.mergeSnapshot(name), refused);
      final pair = await client.mergeDeleteStages(name);
      expect(pair.base.id, oid(':1:$name'));
      expect(pair.remaining.stage, stage);
      expect(pair.remaining.id, oid(':$stage:$name'));
      expect(pair.remaining.text, text);
      expect(file(name).readAsStringSync(), text);
    }
    expect(index(), before);
  });

  test('rebase keeps stage 2 on the left and stage 3 on the right', () async {
    diverge(() => put(path, 'replayed\n'), () => put(path, 'onto\n'));
    git(['rebase', '--merge', 'topic'], exit: 1);
    final result = await client.mergeSnapshot(path);
    expect(result.rebasing, isTrue);
    expect(result.input1, same(result.ours));
    expect(result.input2, same(result.theirs));
    expect(result.ours.commit, oid('HEAD'));
    expect(result.theirs.commit, oid('REBASE_HEAD'));
    expect(result.input1.text, 'onto\n');
    expect(result.input2.text, 'replayed\n');
  });

  test('first stash marker supplies the label without a MERGE_HEAD', () async {
    commit('base');
    put(path, 'stashed\n');
    git(['stash', 'push']);
    put(path, 'current\n');
    commit('current');
    git(['stash', 'apply'], exit: 1);
    final result = await client.mergeSnapshot(path);
    expect(result.input1.title, 'Stashed Changes');
    expect(result.input1.text, 'stashed\n');
    expect(result.theirs.commit, isNull);
    expect(result.input2.text, 'current\n');
  });

  test('separate rename/rename paths are never paired as a merge', () async {
    const left = 'renamed here.txt', right = 'renamed there.txt';
    diverge(() => file(path).renameSync(file(left).path),
        () => file(path).renameSync(file(right).path));
    git(['merge', 'topic'], exit: 1);
    final before = index();
    for (final name in [path, left, right]) {
      await expectLater(client.mergeSnapshot(name), refused);
      await expectLater(client.mergeDeleteStages(name), refused);
    }
    expect(index(), before);
  });

  test('binary input and invalid or oversized output fail closed', () async {
    put(other, 'text\n');
    diverge(() {
      put(path, 'ours\n');
      put(other, 'ours\n');
    }, () {
      put(path, 'CANARY\x00theirs\n');
      put(other, 'theirs\n');
    });
    git(['merge', 'topic'], exit: 1);
    final before = index();
    put(path, 'valid result\n');
    await expectLater(client.mergeSnapshot(path), refused);
    for (final bytes in [
      [0],
      [0xff],
      List.filled(2000001, 65)
    ]) {
      file(other).writeAsBytesSync(bytes);
      await expectLater(client.mergeSnapshot(other), refused);
      expect(file(other).lengthSync(), bytes.length);
    }
    expect(index(), before);
  });
}
