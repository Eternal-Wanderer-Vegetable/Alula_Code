import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late Directory profile, root;
  late GitCli cli;
  late GitCommitDetails reader;
  late String head;
  const mainRef = 'refs/heads/main';
  const topic = 'topic/part';
  const topicRef = 'refs/heads/$topic';
  const remote = 'refs/remotes/origin/upstream';
  const tag = 'refs/tags/release';
  const mergeBase = 'branch.$topic.vscode-merge-base';

  String git(List<String> args, {int code = 0, String? cwd}) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Alice',
          '-c',
          'user.email=a@example.invalid',
          '-c',
          'commit.gpgsign=false',
          '-c',
          'tag.gpgSign=false',
          '-c',
          'core.autocrlf=false',
          ...args
        ],
        workingDirectory: cwd ?? root.path,
        stdoutEncoding: utf8);
    expect(result.exitCode, code, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String refs({String? cwd}) =>
      git(['for-each-ref', '--format=%(refname) %(objectname) %(upstream)'],
          cwd: cwd);
  String tip(String ref) => git(['rev-parse', '--verify', ref]);
  String branch() => git(['symbolic-ref', 'HEAD']);
  GitRefChoice pick(GitReferenceCatalog catalog, String id) =>
      catalog.rows.singleWhere((item) => item.ref.id == id);
  Future<bool> unexpectedPrompt() async =>
      fail('Unexpected force delete prompt');
  Future<bool> remove(GitReferenceCatalog catalog, String id,
          {Future<bool> Function()? confirm}) =>
      cli.deleteBranch(catalog, pick(catalog, id),
          current: () => true, confirmUnmerged: confirm ?? unexpectedPrompt);

  // Make a new unmerged tip without checking it out or consuming staged edits.
  String advanceTopic(String message) {
    final next =
        git(['commit-tree', 'HEAD^{tree}', '-p', topicRef, '-m', message]);
    git(['update-ref', topicRef, next]);
    return next;
  }

  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-manage-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(p.join(profile.path, 'repo'))..createSync();
    git(['init', '-q', '-b', 'main']);
    final file = File(p.join(root.path, '中文 😀.txt'))
      ..writeAsStringSync('\uFEFFfirst 👩‍💻\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    head = tip('HEAD');
    git(['remote', 'add', 'origin', p.join(profile.path, 'local.git')]);
    git(['update-ref', remote, head]);
    git(['branch', '--no-track', topic]);
    git(['tag', 'release']);
    git(['config', '--local', mergeBase, mainRef]);
    cli = GitCli(root: root.path);
    reader = GitCommitDetails(cli);
    addTearDown(reader.close);

    file.writeAsStringSync('staged\n');
    git(['add', '.']);
    file.writeAsStringSync('\uFEFFunstaged 👩‍💻\r\n');
    final notes = File(p.join(root.path, 'notes.txt'))
      ..writeAsStringSync('keep');
    final bytes = file.readAsBytesSync();
    final index = git(['ls-files', '--stage']);
    addTearDown(() {
      expect(tip('HEAD'), head);
      expect(git(['ls-files', '--stage']), index);
      expect(file.readAsBytesSync(), bytes);
      expect(notes.readAsStringSync(), 'keep');
    });
  });

  test(
      'renaming HEAD moves local config and preserves its differently named upstream',
      () async {
    git(['branch', '--set-upstream-to=origin/upstream', 'main']);
    git(['config', '--local', 'branch.main.vscode-merge-base', topicRef]);
    final catalog = await reader.referenceCatalog();
    const name = 'dev/renamed';
    const renamed = 'refs/heads/$name';
    await cli.renameBranch(catalog, pick(catalog, mainRef), name,
        current: () => true);
    expect(branch(), renamed);
    expect(await cli.currentBranch(), name);
    expect(tip(renamed), head);
    expect(tip(remote), head);
    expect(git(['for-each-ref', '--format=%(refname)', mainRef]), isEmpty);
    expect(git(['rev-parse', '--symbolic-full-name', '@{u}']), remote);
    expect(git(['config', '--local', 'branch.$name.remote']), 'origin');
    expect(git(['config', '--local', 'branch.$name.merge']),
        'refs/heads/upstream');
    expect(
        git(['config', '--local', 'branch.$name.vscode-merge-base']), topicRef);
    git(['config', '--local', '--get', 'branch.main.remote'], code: 1);
    final fresh = await reader.referenceCatalog();
    expect(fresh.branch, name);
    expect(pick(fresh, renamed).ref.upstream, remote);
  });

  test(
      'rename rejects conflicts, invalid names, other branches and stale symbolic HEAD',
      () async {
    final catalog = await reader.referenceCatalog();
    final original = refs();
    for (final (id, name, active) in [
      (mainRef, topic, true),
      (mainRef, 'topic', true),
      (mainRef, 'bad//name', true),
      (topicRef, 'other', true),
      (remote, 'other', true),
      (mainRef, 'other', false),
    ]) {
      await expectLater(
          cli.renameBranch(catalog, pick(catalog, id), name,
              current: () => active),
          throwsA(isA<GitError>()));
      expect(branch(), mainRef);
      expect(refs(), original);
    }
    // Both names still point to the same commit.
    git(['symbolic-ref', 'HEAD', topicRef]);
    await expectLater(
        cli.renameBranch(catalog, pick(catalog, mainRef), 'other',
            current: () => true),
        throwsA(isA<GitError>()));
    expect(branch(), topicRef);
    expect(refs(), original);
  });

  test('current, tag, remote and occupied branch never offer forced deletion',
      () async {
    final occupied = p.join(profile.path, 'linked');
    git(['worktree', 'add', '-q', occupied, topic]);
    final catalog = await reader.referenceCatalog();
    final original = refs();
    for (final id in [mainRef, tag, remote, topicRef]) {
      await expectLater(remove(catalog, id), throwsA(isA<GitError>()));
      expect(refs(), original);
    }
    expect(git(['symbolic-ref', 'HEAD'], cwd: occupied), topicRef);
    expect(git(['config', '--local', mergeBase]), mainRef);
    expect(branch(), mainRef);
  });

  test(
      'catalog cannot manage a second repository with identical local names and commits',
      () async {
    final clone = p.join(profile.path, 'other');
    git(['clone', '-q', '--no-local', root.path, clone]);
    git(['branch', '--no-track', topic], cwd: clone);
    final other = GitCli(root: clone);
    final catalog = await reader.referenceCatalog();
    final before = refs(cwd: clone), original = refs();
    await expectLater(
        other.renameBranch(catalog, pick(catalog, mainRef), 'other',
            current: () => true),
        throwsA(isA<GitError>()));
    await expectLater(
        other.deleteBranch(catalog, pick(catalog, topicRef),
            current: () => true, confirmUnmerged: unexpectedPrompt),
        throwsA(isA<GitError>()));
    expect(refs(cwd: clone), before);
    expect(refs(), original);
  });

  test(
      'merged local branch is removed with its config and no extra confirmation',
      () async {
    final catalog = await reader.referenceCatalog();
    expect(await remove(catalog, topicRef), isTrue);
    expect(git(['for-each-ref', '--format=%(refname)', topicRef]), isEmpty);
    git(['config', '--local', '--get', mergeBase], code: 1);
    expect(branch(), mainRef);
    expect(tip(tag), head);
    expect(tip(remote), head);
  });

  test(
      'unmerged deletion preserves the tip and config until explicitly confirmed',
      () async {
    final side = advanceTopic('side');
    final catalog = await reader.referenceCatalog();
    final original = refs();
    var prompts = 0;
    Future<bool> answer(bool agree) async {
      prompts++;
      expect(tip(topicRef), side);
      return agree;
    }

    expect(
        await remove(catalog, topicRef, confirm: () => answer(false)), isFalse);
    expect(prompts, 1);
    expect(refs(), original);
    expect(git(['config', '--local', mergeBase]), mainRef);
    expect(
        await remove(catalog, topicRef, confirm: () => answer(true)), isTrue);
    expect(prompts, 2);
    expect(git(['for-each-ref', '--format=%(refname)', topicRef]), isEmpty);
    git(['config', '--local', '--get', mergeBase], code: 1);
    expect(branch(), mainRef);
  });

  test('force confirmation expires if the selected tip changes before retry',
      () async {
    final stale = await reader.referenceCatalog();
    final side = advanceTopic('side');
    await expectLater(remove(stale, topicRef), throwsA(isA<GitError>()));
    expect(tip(topicRef), side);
    final catalog = await reader.referenceCatalog();
    late String replacement;
    await expectLater(
        remove(catalog, topicRef, confirm: () async {
          replacement = advanceTopic('new work');
          return true;
        }),
        throwsA(isA<GitError>()));
    expect(tip(topicRef), replacement);
    expect(git(['config', '--local', mergeBase]), mainRef);
    expect(branch(), mainRef);
  });
}
