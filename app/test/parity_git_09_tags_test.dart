import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late Directory profile, root;
  late GitCli git;
  late GitCommitDetails reader;
  late String first, head;
  const name = 'release';
  const tag = 'refs/tags/$name';
  const branch = 'refs/heads/$name';
  const remote = 'refs/remotes/origin/$name';

  String run(List<String> args, {String? cwd}) {
    final result = Process.runSync('git', args,
        workingDirectory: cwd ?? root.path, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String oid(String ref) => run(['rev-parse', '--verify', ref]);
  String refs([List<String> groups = const [], String? cwd]) => run([
        'for-each-ref',
        '--format=%(refname) %(objectname) %(upstream)',
        ...groups
      ], cwd: cwd);
  GitRefChoice pick(GitReferenceCatalog catalog, String id) =>
      catalog.rows.singleWhere((item) => item.ref.id == id);
  bool current() => true;
  Future<void> rejected(Future<void> action) =>
      expectLater(action, throwsA(isA<GitError>()));

  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-local-tags-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(p.join(profile.path, 'repo'))..createSync();
    run(['init', '-q', '-b', 'main']);
    // The production runner invokes Git separately to create annotated tags.
    for (final option in {
      'user.name': 'Alice',
      'user.email': 'alice@example.invalid',
      'commit.gpgSign': 'false',
      'tag.gpgSign': 'false',
      'core.autocrlf': 'false',
    }.entries) {
      run(['config', '--local', option.key, option.value]);
    }
    final file = File(p.join(root.path, '中文 😀.txt'))
      ..writeAsStringSync('\uFEFFfirst 👩‍💻\r\n');
    run(['add', '.']);
    run(['commit', '-qm', 'first']);
    first = oid('HEAD');
    run(['commit', '--allow-empty', '-qm', 'second']);
    head = oid('HEAD');
    run(['branch', '--no-track', name]);
    run(['remote', 'add', 'origin', p.join(profile.path, 'local.git')]);
    run(['update-ref', remote, first]);
    run(['branch', '--set-upstream-to=origin/$name', 'main']);
    git = GitCli(root: root.path);
    reader = GitCommitDetails(git);
    addTearDown(reader.close);

    file.writeAsStringSync('staged\n');
    run(['add', '.']);
    file.writeAsStringSync('\uFEFFunsaved on disk 👩‍💻\r\n');
    final notes = File(p.join(root.path, 'notes.txt'))
      ..writeAsStringSync('keep');
    final bytes = file.readAsBytesSync();
    final index = run(['ls-files', '--stage', '-z']);
    const groups = ['refs/heads', 'refs/remotes'];
    final original = refs(groups);
    addTearDown(() {
      expect(oid('HEAD'), head);
      expect(refs(groups), original);
      expect(run(['ls-files', '--stage', '-z']), index);
      expect(file.readAsBytesSync(), bytes);
      expect(notes.readAsStringSync(), 'keep');
    });
  });

  test(
      'a lightweight tag at HEAD refreshes and deletes independently of its namesake branch',
      () async {
    final catalog = await reader.referenceCatalog();
    await git.createTag(catalog, name, current: current);
    expect(run(['cat-file', '-t', tag]), 'commit');
    expect(oid(tag), head);
    final tagged = await reader.referenceCatalog();
    final item = pick(tagged, tag);
    expect(item.name, name);
    expect(item.ref.tip, head);
    expect(pick(tagged, branch).ref.tip, head);
    expect(pick(tagged, remote).ref.tip, first);
    await git.deleteTag(tagged, item, current: current);
    expect(refs(['refs/tags']), isEmpty);
    expect((await reader.referenceCatalog()).group(GitRefKind.tags), isEmpty);
    expect(run(['symbolic-ref', 'HEAD']), 'refs/heads/main');
  });

  test(
      'an annotated tag records the history commit and Unicode message exactly',
      () async {
    const message = '发布 😀\n\n第二行 · 👩‍💻';
    await git.createTag(await reader.referenceCatalog(), name,
        history: first, message: message, current: current);
    expect(run(['cat-file', '-t', tag]), 'tag');
    expect(oid(tag), isNot(first));
    expect(oid('$tag^{commit}'), first);
    expect(run(['for-each-ref', '--format=%(contents)', tag]), message);
    final tagged = await reader.referenceCatalog();
    final item = pick(tagged, tag);
    expect(item.ref.tip, first);
    expect(item.summary?.subject, 'first');
    expect(pick(tagged, branch).ref.tip, head);
    await git.deleteTag(tagged, item, current: current);
    expect(refs(['refs/tags']), isEmpty);
  });

  test(
      'invalid, conflicting, cancelled and missing targets cannot overwrite a tag',
      () async {
    final before = await reader.referenceCatalog();
    run(['tag', '-a', '-m', 'existing', name, first]);
    final original = refs();
    // An external creation after opening the dialog must also win.
    await rejected(git.createTag(before, name, current: current));
    final catalog = await reader.referenceCatalog();
    for (final value in [name, '$name/sub', 'bad//name', '-f', 'bad..name']) {
      await rejected(git.createTag(catalog, value, current: current));
    }
    await rejected(git.createTag(catalog, 'cancelled', current: () => false));
    await rejected(git.createTag(catalog, 'missing',
        history: 'f' * head.length, current: current));
    await rejected(
        git.deleteTag(catalog, pick(catalog, tag), current: () => false));
    for (final id in [branch, remote]) {
      await rejected(
          git.deleteTag(catalog, pick(catalog, id), current: current));
    }
    expect(refs(), original);
  });

  test(
      'a replacement annotation at the same commit invalidates an old delete selection',
      () async {
    run(['tag', '-a', '-m', 'old', name, first]);
    final catalog = await reader.referenceCatalog();
    final item = pick(catalog, tag);
    final previous = oid(tag);
    run(['tag', '-fa', '-m', 'replacement', name, first]);
    final replacement = oid(tag);
    expect(replacement, isNot(previous));
    expect(oid('$tag^{commit}'), item.ref.tip);
    await rejected(git.deleteTag(catalog, item, current: current));
    expect(oid(tag), replacement);
    expect(run(['for-each-ref', '--format=%(contents)', tag]), 'replacement');
  });

  test(
      'the same tag in another checkout and a changed symbolic HEAD reject writes',
      () async {
    run(['tag', name, first]);
    final catalog = await reader.referenceCatalog();
    final item = pick(catalog, tag);
    final clone = p.join(profile.path, 'clone');
    run(['clone', '-q', '--no-local', root.path, clone]);
    final other = GitCli(root: clone);
    final otherRefs = refs(const [], clone);
    await rejected(other.createTag(catalog, 'other', current: current));
    await rejected(other.deleteTag(catalog, item, current: current));
    expect(refs(const [], clone), otherRefs);

    final original = refs();
    run(['symbolic-ref', 'HEAD', branch]);
    expect(oid('HEAD'), head);
    await rejected(git.createTag(catalog, 'stale', current: current));
    await rejected(git.deleteTag(catalog, item, current: current));
    expect(run(['symbolic-ref', 'HEAD']), branch);
    expect(refs(), original);
  });
}
