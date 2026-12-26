import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

const _description = '同名 👩‍💻 CANARY';
const _disk = '\uFEFF未暂存 CANARY\r\n';

class _Repo {
  _Repo(this.root) {
    Directory(root).createSync(recursive: true);
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    tracked.writeAsStringSync('base\n');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    for (final content in ['oldest', 'middle', 'newest']) {
      tracked.writeAsStringSync('$content\n');
      git(['stash', 'push', '-q', '-m', _description]);
    }
    ids = const LineSplitter().convert(git(['stash', 'list', '--format=%H']));
    expect(ids.toSet(), hasLength(3));

    tracked.writeAsStringSync('staged\n');
    git(['add', '.']);
    tracked.writeAsStringSync(_disk);
    loose.writeAsStringSync('keep CANARY\n');
    final index = git(['ls-files', '--stage', '-z']);
    final head = git(['rev-parse', 'HEAD']);
    final output = GitOutput()..configure(['stash', 'log', 'rev-parse']);
    client = GitCli(root: root, output: output);
    addTearDown(output.dispose);
    addTearDown(() {
      expect(git(['rev-parse', 'HEAD']), head);
      expect(git(['ls-files', '--stage', '-z']), index);
      expect(tracked.readAsBytesSync(), utf8.encode(_disk));
      expect(loose.readAsStringSync(), 'keep CANARY\n');
      expect(output.running, isEmpty);
      final logs = [
        output.exportDiagnostics(),
        ...output.rows.map((r) => r.text)
      ].join('\n');
      for (final raw in [
        'CANARY',
        root,
        'stash@{',
        'Dropped refs/stash',
        'cannot lock ref',
        'fatal:',
        ...ids
      ]) {
        expect(logs, isNot(contains(raw)));
      }
    });
  }
  final String root;
  late final GitCli client;
  late final List<String> ids;
  File get tracked => File(p.join(root, 'tracked.txt'));
  File get loose => File(p.join(root, 'loose CANARY.txt'));

  String git(List<String> args) {
    // Identical roots by display name, branch, timestamps and content produce
    // identical stash IDs. Only the selected repository path distinguishes them.
    const date = '2025-01-01T12:00:00+00:00';
    final result = Process.runSync('git', args,
        workingDirectory: root,
        environment: const {
          'GIT_AUTHOR_DATE': date,
          'GIT_COMMITTER_DATE': date
        },
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  Future<void> expectList(List<String> expected) async {
    expect(const LineSplitter().convert(git(['stash', 'list', '--format=%H'])),
        expected);
    expect((await client.listStashes()).map((entry) => entry.id), expected);
  }

  Future<void> reject(GitStashDeletion plan, {bool active = true}) =>
      expectLater(
          client.dropStash(plan, current: () => active),
          throwsA(isA<GitError>().having(
              (e) => e.message,
              'safe failure',
              allOf(isNot(contains('CANARY')), isNot(contains(root)),
                  isNot(contains('cannot lock ref'))))));
}

void main() {
  late _Repo repo;
  late String profile;
  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-stash-drop-');
    addTearDown(() => deleteWatchedFixture(temp));
    profile = temp.resolveSymbolicLinksSync();
    repo = _Repo(p.join(profile, 'left', 'same'));
  });

  test(
      'single and all confirmations are scoped even when repository and stash names and IDs match',
      () async {
    final other = _Repo(p.join(profile, 'right', 'same'));
    expect(other.ids, repo.ids);
    final entries = await repo.client.listStashes();
    expect(entries.map((row) => row.description), everyElement(_description));
    final selected = entries[1];
    final one = await repo.client.planStashDrop(entry: selected);
    expect((one.root, one.count), (repo.root, 3));
    expect((one.entry?.id, one.entry?.index), (repo.ids[1], 1));
    await expectLater(
        other.client.planStashDrop(entry: selected), throwsA(isA<GitError>()));
    await other.reject(one);
    await other.reject(await repo.client.planStashDrop());

    await repo.client.dropStash(one, current: () => true);
    await repo.expectList([repo.ids.first, repo.ids.last]);
    final all = await repo.client.planStashDrop();
    expect((all.root, all.count), (repo.root, 2));
    expect(all.entry, isNull);
    await repo.client.dropStash(all, current: () => true);
    await repo.expectList([]);
    await other.expectList(other.ids);
  });

  test('cancellation and a held stash lock preserve both deletion scopes',
      () async {
    final one = await repo.client
        .planStashDrop(entry: (await repo.client.listStashes())[1]);
    final all = await repo.client.planStashDrop();
    for (final plan in [one, all]) {
      await repo.reject(plan, active: false);
      await repo.expectList(repo.ids);
    }

    final lock = File(p.join(repo.root, '.git', 'refs', 'stash.lock'))
      ..createSync(exclusive: true)
      ..writeAsStringSync('fixture-owned');
    for (final plan in [one, all]) {
      await repo.reject(plan);
      expect(lock.readAsStringSync(), 'fixture-owned');
      await repo.expectList(repo.ids);
    }
    lock.deleteSync();
    final fresh = await repo.client.planStashDrop(entry: one.entry);
    await repo.client.dropStash(fresh, current: () => true);
    await repo.expectList([repo.ids.first, repo.ids.last]);
  });

  test(
      'removing a middle entry leaves the tip intact but invalidates pending confirmation',
      () async {
    final entries = await repo.client.listStashes();
    final one = await repo.client.planStashDrop(entry: entries.last);
    final all = await repo.client.planStashDrop();
    repo.git(['stash', 'drop', '-q', 'stash@{1}']);
    expect(repo.git(['rev-parse', 'refs/stash']), repo.ids.first);
    await repo.reject(one);
    await repo.reject(all);
    await expectLater(
        repo.client.planStashDrop(entry: entries[1]), throwsA(isA<GitError>()));
    await repo.expectList([repo.ids.first, repo.ids.last]);
  });

  test(
      'reordering below the same tip and count cannot redirect a confirmed deletion',
      () async {
    final entries = await repo.client.listStashes();
    final one = await repo.client.planStashDrop(entry: entries[1]);
    final all = await repo.client.planStashDrop();
    final [newest, middle, oldest] = repo.ids;
    repo.git(['stash', 'drop', '-q', 'stash@{2}']);
    repo.git(['stash', 'drop', '-q', 'stash@{0}']);
    for (final id in [oldest, newest]) {
      repo.git(['stash', 'store', '-m', 'On main: $_description', id]);
    }
    final reordered = [newest, oldest, middle];
    await repo.expectList(reordered);
    await repo.reject(one);
    await repo.reject(all);
    await repo.expectList(reordered);
  });
}
