import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String profile, root, first, head;
  late GitCli client;
  late GitReferenceCatalog catalog;
  const tracked = '中文 😀.txt';
  const local = 'topic/old';
  const localRef = 'refs/heads/$local';
  const remote = 'refs/remotes/origin/other';
  const tag = 'refs/tags/release';
  const newBranch = 'feature/CANARY';
  const original = '\uFEFFfirst 👩‍💻\r\n', latest = '\uFEFFlatest 👩‍💻\r\n';

  String target(String name) => p.join(profile, '中文 CANARY $name');
  String git(List<String> args, {String? at, int exit = 0}) {
    final result = Process.runSync('git', args,
        workingDirectory: at ?? root, stdoutEncoding: utf8);
    expect(result.exitCode, exit, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String ref, {String? at}) =>
      git(['rev-parse', '--verify', ref], at: at);
  String porcelain() => git(['worktree', 'list', '--porcelain', '-z']);
  String refs() => git(['for-each-ref', '--format=%(refname) %(objectname)']);
  Future<GitWorktree> create(String path,
          {String? source, String? branch, bool active = true}) =>
      client.createWorktree(
          path,
          (
            catalog: catalog,
            source: source == null
                ? null
                : catalog.rows.singleWhere((r) => r.ref.id == source)
          ),
          branch: branch,
          current: () => active);

  setUp(() async {
    final temp = Directory.systemTemp.createTempSync('alula-worktree-');
    addTearDown(() => deleteWatchedFixture(temp));
    profile = temp.resolveSymbolicLinksSync();
    root = p.join(profile, 'repo');
    Directory(root).createSync();
    git(['init', '-q', '-b', 'main']);
    for (final option in {
      'user.name': 'Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgSign': 'false',
      'tag.gpgSign': 'false',
      'core.autocrlf': 'false',
    }.entries) {
      git(['config', '--local', option.key, option.value]);
    }
    final file = File(p.join(root, tracked))..writeAsStringSync(original);
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    first = oid('HEAD');
    git(['branch', '--no-track', local]);
    git(['remote', 'add', 'origin', p.join(profile, 'local.git')]);
    git(['update-ref', remote, first]);
    git(['tag', '-a', 'release', '-m', 'annotated']);
    file.writeAsStringSync(latest);
    git(['commit', '-qam', 'latest']);
    head = oid('HEAD');

    file.writeAsStringSync('staged\n');
    git(['add', '.']);
    file.writeAsStringSync('\uFEFFunstaged CANARY 👩‍💻\r\n');
    final extra = File(p.join(root, 'extra.txt'))..writeAsStringSync('keep');
    final index = git(['ls-files', '--stage', '-z']);
    final disk = file.readAsBytesSync();
    final runner = AlulaGitRunner(AlulaCore.load());
    final output = GitOutput()
      ..configure(['worktree', 'check-ref-format', 'log', 'rev-parse']);
    addTearDown(runner.close);
    addTearDown(output.dispose);
    client = GitCli(root: root, commands: runner, output: output);
    final reader = GitCommitDetails(client);
    addTearDown(reader.close);
    catalog = await reader.referenceCatalog();
    addTearDown(() {
      expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
      expect(oid('HEAD'), head);
      expect(git(['ls-files', '--stage', '-z']), index);
      expect(file.readAsBytesSync(), disk);
      expect(extra.readAsStringSync(), 'keep');
      expect(output.running, isEmpty);
      final logs = [
        output.exportDiagnostics(),
        ...output.rows.map((r) => r.text)
      ].join('\n');
      for (final secret in [
        'CANARY',
        profile,
        profile.replaceAll('\\', '/'),
        'Preparing worktree',
        'HEAD is now at',
        'fatal:'
      ]) {
        expect(logs, isNot(contains(secret)));
      }
    });
  });

  Future<void> verify(
      GitWorktree created, String path, String id, String? branch) async {
    expect(p.equals(created.path, path), isTrue);
    expect((created.head, created.branch), (id, branch));
    final rows = await client.listWorktrees();
    final linked = rows.singleWhere((r) => p.equals(r.path, path));
    final main = rows.singleWhere((r) => p.equals(r.path, root));
    expect((main.head, main.branch), (head, 'main'));
    expect((linked.head, linked.branch), (id, branch));
    final record = porcelain()
        .split('\x00\x00')
        .map((s) => s.split('\x00'))
        .singleWhere((fields) =>
            fields.first.startsWith('worktree ') &&
            p.equals(fields.first.substring('worktree '.length), path));
    expect(record, contains('HEAD $id'));
    expect(record,
        contains(branch == null ? 'detached' : 'branch refs/heads/$branch'));
    expect(oid('HEAD', at: path), id);
    expect(
        git(['symbolic-ref', '--quiet', 'HEAD'],
            at: path, exit: branch == null ? 1 : 0),
        branch == null ? '' : 'refs/heads/$branch');
    expect(oid(':$tracked', at: path), oid('$id:$tracked'));
    expect(File(p.join(path, tracked)).readAsBytesSync(),
        utf8.encode(id == first ? original : latest));
    expect(File(p.join(path, 'extra.txt')).existsSync(), isFalse);
  }

  test(
      'a new branch starts at committed HEAD in an existing empty directory with its own index',
      () async {
    final path = target('new');
    Directory(path).createSync();
    final result = await create(path, branch: newBranch);
    await verify(result, path, head, newBranch);
    expect(oid('refs/heads/$newBranch'), head);
    final sourceBlob = oid(':$tracked');
    File(p.join(path, tracked)).writeAsStringSync('linked only\n');
    git(['add', '--', tracked], at: path);
    expect(git(['show', ':$tracked'], at: path), 'linked only');
    expect(oid(':$tracked'), sourceBlob);
  });

  test(
      'existing local branch attaches without moving its tip; both occupied branches are rejected',
      () async {
    final path = target('existing');
    final before = refs();
    await verify(await create(path, source: localRef), path, first, local);
    final list = porcelain();
    for (final id in [localRef, 'refs/heads/main']) {
      await expectLater(
          create(target('occupied'), source: id), throwsA(isA<GitError>()));
      expect(porcelain(), list);
      expect(Directory(target('occupied')).existsSync(), isFalse);
    }
    expect(refs(), before);
  });

  test(
      'remote refs and annotated tags create detached worktrees without local branches',
      () async {
    final before = refs();
    for (final id in [remote, tag]) {
      final path = target(id.split('/').last);
      await verify(await create(path, source: id), path, first, null);
    }
    expect(refs(), before);
    expect(await client.listWorktrees(), hasLength(3));
  });

  test(
      'a nonempty destination, a duplicate branch and cancellation leave no branch or registration',
      () async {
    final existing = target('nonempty');
    Directory(existing).createSync();
    final keep = File(p.join(existing, '.keep'))
      ..writeAsStringSync('user CANARY');
    final before = refs(), list = porcelain();
    await expectLater(
        create(existing, branch: newBranch), throwsA(isA<GitError>()));
    expect(keep.readAsStringSync(), 'user CANARY');
    expect(Directory(existing).listSync().map((f) => f.path), [keep.path]);
    final fresh = target('unused');
    await expectLater(create(fresh, branch: local), throwsA(isA<GitError>()));
    await expectLater(create(fresh, branch: newBranch, active: false),
        throwsA(isA<GitError>()));
    expect(refs(), before);
    expect(porcelain(), list);
    expect(Directory(fresh).existsSync(), isFalse);
  });

  test('changing the chosen ref or HEAD after selection invalidates the start',
      () async {
    final path = target('stale');
    git(['update-ref', localRef, head, first]);
    final before = refs();
    await expectLater(create(path, source: localRef), throwsA(isA<GitError>()));
    expect(refs(), before);
    expect(Directory(path).existsSync(), isFalse);
    git(['update-ref', 'refs/heads/main', first, head]);
    head = first;
    final moved = refs(), list = porcelain();
    await expectLater(
        create(path, branch: newBranch), throwsA(isA<GitError>()));
    expect(refs(), moved);
    expect(porcelain(), list);
    expect(Directory(path).existsSync(), isFalse);
  });
}
