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
  late GitOutput output;
  late GitMergeSnapshot snapshot;
  void Function()? afterWrite;
  const path = '-中文 CANARY 😀 [x].txt';
  const other = '-中文 CANARY 😀 x.txt';
  final saved = utf8.encode('\ufeff手动合并 CANARY 👋\r\n');
  File file(String name) => File(p.join(root, name));

  String git(List<String> args, {int exit = 0}) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, exit, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String name) => git(['rev-parse', '--verify', ':0:$name']);
  String unmerged(String name) =>
      git(['--literal-pathspecs', 'ls-files', '-u', '-z', '--', name]);
  void commit(String value) {
    file(path).writeAsStringSync('first $value\n');
    file(other).writeAsStringSync('second $value\n');
    git(['add', '-A']);
    git(['commit', '-qm', value]);
  }

  Future<({String stagedId, int remainingConflicts})> complete({
    bool Function()? current,
    List<int>? expected,
    GitCli? git,
  }) =>
      (git ?? client).completeMerge(snapshot,
          savedBytes: expected ?? saved, current: current ?? () => true);

  final refused = throwsA(isA<GitError>()
      .having((e) => e.message, 'redacted message', isNot(contains('CANARY'))));

  setUp(() async {
    final temp = Directory.systemTemp.createTempSync('alula-complete-');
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
    file('.gitattributes').writeAsStringSync('*.txt text eol=lf\n');
    commit('base');
    git(['checkout', '-qb', 'topic']);
    commit('incoming');
    git(['checkout', '-q', 'main']);
    commit('ours');
    git(['merge', 'topic'], exit: 1);

    afterWrite = null;
    final commands = AlulaGitRunner(AlulaCore.load());
    output = GitOutput(onWrite: (_) => afterWrite?.call())
      ..configure(['add', 'status', 'hash-object', 'ls-files', 'rev-parse']);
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
    client = GitCli(root: root, commands: commands, output: output);
    snapshot = await client.mergeSnapshot(path);
    file(path).writeAsBytesSync(saved);
  });

  test(
      'stages exactly one saved file with Git normalization and counts conflicts',
      () async {
    final neighbour = unmerged(other);
    final second = await client.mergeSnapshot(other);
    final first = await complete();
    expect(first.stagedId, oid(path));
    expect(first.remainingConflicts, 1);
    expect(unmerged(path), isEmpty);
    expect(unmerged(other), neighbour);
    expect(file(path).readAsBytesSync(), saved);
    final blob = Process.runSync('git', ['cat-file', 'blob', first.stagedId],
        workingDirectory: root, stdoutEncoding: null);
    expect(blob.exitCode, 0);
    expect(blob.stdout, utf8.encode('\ufeff手动合并 CANARY 👋\n'));

    // Choosing ours resolves the final conflict without a status row.
    final ours = utf8.encode(second.ours.text);
    file(other).writeAsBytesSync(ours);
    final last = await client.completeMerge(second,
        savedBytes: ours, current: () => true);
    expect(last.stagedId, second.ours.id);
    expect(last.remainingConflicts, 0);
    expect(git(['ls-files', '-u', '-z']), isEmpty);
    expect((await client.status()).any((e) => e.path == other), isFalse);
  });

  test('cancellation, wrong owner or mismatched raw disk bytes never add',
      () async {
    final before = unmerged(path);
    await expectLater(complete(current: () => false), refused);
    await expectLater(complete(git: GitCli(root: p.dirname(root))), refused);
    await expectLater(complete(expected: saved.sublist(3)), refused);
    await expectLater(
        complete(expected: utf8.encode('\ufeff手动合并 CANARY 👋\n')), refused);
    expect(unmerged(path), before);
    expect(file(path).readAsBytesSync(), saved);
    expect(output.rows.any((r) => r.command == 'add'), isFalse);
  });

  test('index lock keeps the saved result and the same snapshot can retry',
      () async {
    final before = unmerged(path);
    final lock = file('.git/index.lock')..createSync();
    await expectLater(
        complete(),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'diagnostic', 'indexLocked')));
    expect(unmerged(path), before);
    expect(file(path).readAsBytesSync(), saved);
    lock.deleteSync();
    expect((await complete()).remainingConflicts, 1);
    expect(unmerged(path), isEmpty);
  });

  test('an external resolution cannot be replaced by the old editor', () async {
    file(path).writeAsStringSync('external\n');
    git(['--literal-pathspecs', 'add', '--', path]);
    final external = oid(path);
    file(path).writeAsBytesSync(saved);
    await expectLater(complete(), refused);
    expect(oid(path), external);
    expect(file(path).readAsBytesSync(), saved);
    expect(unmerged(other), isNotEmpty);
    expect(output.rows.any((r) => r.command == 'add'), isFalse);
  });

  test('native receipt catches a disk rewrite immediately before add',
      () async {
    final before = unmerged(path);
    // The runner calls current after installation discovery, just before
    // handing add to Rust. No timing assumptions or filesystem polling.
    await expectLater(complete(current: () {
      if (output.running.any((op) => op.command == 'add')) {
        file(path).writeAsStringSync('external race\n');
      }
      return true;
    }), refused);
    expect(file(path).readAsStringSync(), 'external race\n');
    expect(unmerged(path), before);
  });

  test('post-write verification catches a replaced stage zero even when clean',
      () async {
    afterWrite = () {
      git(['update-index', '--cacheinfo', '100644', snapshot.theirs.id, path]);
      git(['update-index', '--assume-unchanged', '--', path]);
    };
    await expectLater(complete(), refused);
    expect(oid(path), snapshot.theirs.id);
    expect(unmerged(path), isEmpty);
    expect(file(path).readAsBytesSync(), saved);
    expect(
        (await client.status())
            .any((e) => e.path == path && e.hasUnstagedChanges),
        isFalse);
  });
}
