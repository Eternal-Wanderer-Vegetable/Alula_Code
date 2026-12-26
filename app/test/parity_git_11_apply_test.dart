import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root;
  late GitCli client;
  const path = 'tracked CANARY.txt';
  const partial = '部分暂存.txt';
  const loose = 'nested/loose CANARY.txt';
  File file(String name) => File(p.join(root, name));
  void put(String name, String value) {
    final target = file(name);
    target.parent.createSync(recursive: true);
    target.writeAsStringSync(value);
  }

  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String ref) => git(['rev-parse', '--verify', ref]);
  String index() => git(['ls-files', '--stage', '-z']);
  String push({bool untracked = false}) {
    git(['stash', 'push', if (untracked) '-u', '-m', '同名 👩‍💻 CANARY']);
    return oid('refs/stash');
  }

  Future<void> expectList(List<String> ids) async {
    expect(git(['stash', 'list', '--format=%H']), ids.join('\n'));
    expect((await client.listStashes()).map((e) => e.id), ids);
  }

  Future<void> reject(GitStashEntry entry,
          {required bool pop, bool active = true}) =>
      expectLater(
          client.applyStash(entry, pop: pop, current: () => active),
          throwsA(isA<GitError>().having(
              (e) => e.message,
              'safe failure',
              allOf(isNot(contains(root)), isNot(contains('CANARY')),
                  isNot(contains('CONFLICT (content)'))))));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-stash-apply-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    git(['init', '-q', '-b', 'main']);
    for (final setting in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'core.autocrlf': 'false',
      'merge.conflictStyle': 'merge',
      'rerere.enabled': 'false',
      'stash.index': 'false',
    }.entries) {
      git(['config', '--local', setting.key, setting.value]);
    }
    put(path, 'base\n');
    put(partial, 'first\nsecond\n');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    final commands = AlulaGitRunner(AlulaCore.load());
    final output = GitOutput()
      ..configure(['stash', 'log', 'status', 'rev-parse']);
    addTearDown(commands.close);
    addTearDown(output.dispose);
    client = GitCli(root: root, commands: commands, output: output);
    addTearDown(() {
      expect(output.running, isEmpty);
      final log = [
        output.exportDiagnostics(),
        ...output.rows.map((r) => r.text)
      ].join('\n');
      for (final raw in [
        'CANARY',
        root,
        'stash@{',
        'Auto-merging',
        'CONFLICT (content)',
        'Dropped refs/stash',
        'already exists, no checkout',
        'The stash entry is kept'
      ]) {
        expect(log, isNot(contains(raw)));
      }
    });
  });

  test(
      'native restore checks the selected slot against its full stash identity',
      () async {
    put(path, 'selected\n');
    final selected = push();
    put(path, 'replacement\n');
    final replacement = push();
    expect(selected, isNot(replacement));
    final before = index();
    final core = AlulaCore.load();
    final installation = await GitDiscovery(core).resolve();
    final runner = AlulaGitRunner(core);
    addTearDown(runner.close);

    // Bypass GitCli.resolveStash. Both IDs still exist, but a push has
    // moved the original selection out of slot zero before native dispatch.
    for (final verb in ['apply', 'pop']) {
      for (final (slot, stamp, reason) in [
        (0, selected, 'writeChanged'),
        (1, replacement, 'writeChanged'),
        (2, selected, 'writeChanged'),
        (0, null, 'invalid'),
        (GitStashEntry.limit, selected, 'invalid'),
      ]) {
        await expectLater(
            runner.execute(
                installation.executable, root, ['stash', verb, 'stash@{$slot}'],
                retryStamp: stamp),
            throwsA(isA<GitRunFailure>().having((e) => e.status,
                '$verb slot $slot, stamp present ${stamp != null}', reason)));
        expect(file(path).readAsStringSync(), 'base\n');
        expect(index(), before);
        expect(
            git(['stash', 'list', '--format=%H']), '$replacement\n$selected');
      }
    }
    expect(git(['status', '--porcelain']), isEmpty);
  });

  for (final pop in [false, true]) {
    final verb = pop ? 'pop' : 'apply';
    test(
        '$verb follows a shifted middle entry and restores bytes without reinstating the index',
        () async {
      put(path, 'oldest\n');
      final oldest = push();
      const staged = '\uFEFF暂存 👩‍💻\r\n';
      const working = 'staged\nunstaged 😀\n';
      const extra = '\uFEFF未跟踪 CANARY\r\n';
      put(path, staged);
      put(partial, 'staged\nsecond\n');
      git(['add', '--', path, partial]);
      final stagedBlob = oid(':$partial');
      put(partial, working);
      put(loose, extra);
      final chosen = push(untracked: true);
      final entry = (await client.listStashes()).first;
      expect(entry.index, 0);
      expect(entry.id, chosen);
      expect(oid('$chosen^2:$partial'), stagedBlob);

      // An external push has reused the selected reflog position and title.
      put(path, 'newest\n');
      final newest = push();
      final before = index(), head = oid('HEAD');
      await client.applyStash(entry, pop: pop, current: () => true);
      await expectList([newest, if (!pop) chosen, oldest]);
      expect(oid('HEAD'), head);
      expect(index(), before);
      expect(git(['diff', '--cached', '--name-only']), isEmpty);
      expect(file(path).readAsBytesSync(), utf8.encode(staged));
      expect(file(partial).readAsBytesSync(), utf8.encode(working));
      expect(file(loose).readAsBytesSync(), utf8.encode(extra));
      expect(git(['ls-files', '--others', '--exclude-standard', '-z']),
          '$loose\x00');
    });

    test(
        '$verb keeps conflict markers, all three index stages and the selected stash',
        () async {
      put(path, 'incoming CANARY\n');
      final stored = push();
      final entry = (await client.listStashes()).single;
      put(path, 'local CANARY\n');
      git(['commit', '-qam', 'diverged']);
      final head = oid('HEAD');
      await reject(entry, pop: pop);
      await expectList([stored]);
      expect(oid('HEAD'), head);
      expect(oid(':1:$path'), oid('$stored^1:$path'));
      expect(oid(':2:$path'), oid('HEAD:$path'));
      expect(oid(':3:$path'), oid('$stored:$path'));
      expect(
          file(path).readAsStringSync(),
          stringContainsInOrder([
            '<<<<<<<',
            'local CANARY',
            '=======',
            'incoming CANARY',
            '>>>>>>>'
          ]));
    });

    test(
        '$verb never overwrites a colliding untracked file or drops the recovery point',
        () async {
      put(loose, 'saved CANARY\n');
      final stored = push(untracked: true);
      final entry = (await client.listStashes()).single;
      put(loose, 'local CANARY\n');
      final before = index();
      await reject(entry, pop: pop);
      await expectList([stored]);
      expect(file(loose).readAsStringSync(), 'local CANARY\n');
      expect(git(['show', '$stored^3:$loose']), 'saved CANARY');
      expect(index(), before);
    });
  }

  test(
      'cancelled and externally dropped selections cannot apply or pop the replacement',
      () async {
    put(path, 'original\n');
    final original = push();
    final entry = (await client.listStashes()).single;
    final before = index();
    await reject(entry, pop: true, active: false);
    await expectList([original]);
    git(['stash', 'drop', '-q', 'stash@{0}']);
    put(path, 'replacement\n');
    final replacement = push();
    // The old commit still exists, so checking object existence alone is unsafe.
    expect(git(['cat-file', '-t', original]), 'commit');
    for (final pop in [false, true]) {
      await reject(entry, pop: pop);
      await expectList([replacement]);
      expect(index(), before);
      expect(file(path).readAsStringSync(), 'base\n');
    }
  });
}
