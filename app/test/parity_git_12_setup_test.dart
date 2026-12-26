import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String profile, root, destination;
  late GitCli source, target;
  const bytes = [0xef, 0xbb, 0xbf, 0, 255, 13, 10];
  const name = '中文 😀.private';

  String git(List<String> args, {String? at}) {
    final result = Process.runSync('git', args,
        workingDirectory: at ?? root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  File put(String path, {String? at, List<int> data = bytes}) =>
      File(p.join(at ?? root, path))
        ..createSync(recursive: true)
        ..writeAsBytesSync(data);
  File result(String path) => File(p.join(destination, path));
  String index(String dir) => git(['ls-files', '--stage', '-z'], at: dir);
  Future<List<String>> setup({
    List<String> include = const [],
    List<String> links = const [],
    bool Function()? current,
  }) =>
      source.setupWorktree(target,
          include: include, symlinks: links, current: current ?? () => true);

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-worktree-setup-');
    addTearDown(() => deleteWatchedFixture(temp));
    profile = temp.resolveSymbolicLinksSync();
    root = p.join(profile, 'repo');
    destination = p.join(profile, 'tree 测试 😀');
    Directory(root).createSync();
    git(['init', '-q', '-b', 'main']);
    git(['config', 'core.autocrlf', 'false']);
    File(p.join(root, '.gitignore')).writeAsStringSync(
        'cache/\npartial/\n*.private\nmixed/*\n\\#comment\n\\#keep\n\\!keep\n');
    put('tracked.txt', data: [1]);
    put('mixed/tracked.txt', data: [2]);
    git(['add', '-f', '.gitignore', 'tracked.txt', 'mixed/tracked.txt']);
    git([
      '-c',
      'user.name=Fixture',
      '-c',
      'user.email=test@example.invalid',
      '-c',
      'commit.gpgSign=false',
      'commit',
      '-qm',
      'base'
    ]);
    git(['worktree', 'add', '-q', '-b', 'linked', '--', destination, 'HEAD']);
    put('tracked.txt', data: [3]);
    git(['add', 'tracked.txt']);
    put('tracked.txt', data: [4]);
    put('plain.txt');
    final before = index(root);
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    source = GitCli(root: root, commands: runner);
    target = GitCli(root: destination, commands: runner);
    addTearDown(() {
      expect(index(root), before);
      expect(File(p.join(root, 'tracked.txt')).readAsBytesSync(), [4]);
      expect(File(p.join(root, 'plain.txt')).readAsBytesSync(), bytes);
      expect(result('tracked.txt').readAsBytesSync(), [1]);
    });
  });

  test('links first, copies selected ignored bytes and keeps both indexes',
      () async {
    final before = index(destination);
    final shared = put('cache/lib/item');
    final copied = put(name);
    for (final path in [
      '#comment',
      '#keep',
      '!keep',
      'partial/yes',
      'partial/no',
      'mixed/local'
    ]) {
      put(path);
    }
    final warnings = await setup(
      links: ['cache/', 'cache/lib/', 'partial/yes', 'mixed/'],
      include: [
        'cache/**',
        'partial/*',
        '!partial/no',
        'mixed/*',
        'plain.txt',
        'tracked.txt',
        '*.private  ',
        '',
        '  ',
        '#comment',
        r'\#keep',
        r'\!keep'
      ],
    );
    expect(warnings, isEmpty);
    expect(
        FileSystemEntity.typeSync(p.join(destination, 'cache'),
            followLinks: false),
        FileSystemEntityType.link);
    expect(
        FileSystemEntity.identicalSync(
            shared.path, result('cache/lib/item').path),
        isTrue);
    for (final path in [name, 'partial/yes', 'mixed/local', '#keep', '!keep']) {
      expect(result(path).readAsBytesSync(), bytes);
      expect(
          FileSystemEntity.identicalSync(p.join(root, path), result(path).path),
          isFalse);
    }
    for (final path in ['#comment', 'partial/no', 'plain.txt']) {
      expect(result(path).existsSync(), isFalse);
    }
    expect(result('mixed/tracked.txt').readAsBytesSync(), [2]);
    expect(index(destination), before);
    if (Platform.isWindows) {
      expect(git(['status', '--porcelain', '--', 'cache'], at: destination),
          isEmpty,
          reason: 'A junction must remain ignored under cache/');
    }
    expect(shared.readAsBytesSync(), bytes);
    expect(copied.readAsBytesSync(), bytes);
  });

  test('protects tracked names and parent shapes even after paths vanish',
      () async {
    for (final path in [
      'a.private',
      'b.private',
      'c.private/child',
      'cache/tracked'
    ]) {
      put(path, at: destination, data: [9]);
    }
    git(['add', '-f', 'a.private', 'b.private', 'c.private', 'cache'],
        at: destination);
    final before = index(destination);
    result('a.private').deleteSync();
    result('b.private').deleteSync();
    for (final dir in ['c.private', 'cache']) {
      Directory(p.join(destination, dir)).deleteSync(recursive: true);
    }
    put('d.private', at: destination, data: [10]);
    final files = [
      'a.private',
      'b.private/child',
      'c.private',
      'cache/share',
      'd.private',
      'z.private'
    ].map((path) => put(path)).toList();
    final warnings = await setup(links: ['cache/'], include: ['*.private']);
    for (final path in [
      'a.private',
      'b.private',
      'c.private',
      'cache',
      'd.private'
    ]) {
      expect(warnings.join(' '), contains(path));
      if (path != 'd.private') {
        expect(
            FileSystemEntity.typeSync(p.join(destination, path),
                followLinks: false),
            FileSystemEntityType.notFound);
      }
    }
    expect(result('d.private').readAsBytesSync(), [10]);
    expect(result('z.private').readAsBytesSync(), bytes);
    expect(index(destination), before);
    for (final file in files) {
      expect(file.readAsBytesSync(), bytes);
    }
  });

  test('unsupported links warn and independent file copies still run',
      () async {
    final original = put('cache/data');
    put(name);
    var attempts = 0;
    final warnings = await source.setupWorktree(target,
        symlinks: ['cache/'],
        include: [name],
        current: () => true,
        linkDirectory: (source, destination) async {
          attempts++;
          throw UnsupportedError('links unavailable');
        });
    expect(attempts, 1);
    expect(warnings.join(), contains('cache'));
    expect(result('cache/data').existsSync(), isFalse);
    expect(original.readAsBytesSync(), bytes);
    expect(result(name).readAsBytesSync(), bytes);
  });

  test('refuses linked parents, linked sources and multiline patterns',
      () async {
    final outside = Directory(p.join(profile, 'outside'))..createSync();
    final external = put('secret', at: outside.path);
    Link(p.join(destination, 'partial')).createSync(outside.path);
    Link(p.join(root, 'alias.private')).createSync(outside.path);
    put('partial/new');
    put('partial/cache/child');
    put(name);
    final warnings = await setup(
        links: ['partial/cache/'],
        include: ['partial/new', '*.private', 'invalid\n!*.private']);
    expect(warnings, isNotEmpty);
    expect(File(p.join(outside.path, 'new')).existsSync(), isFalse);
    expect(Directory(p.join(outside.path, 'cache')).existsSync(), isFalse);
    expect(external.readAsBytesSync(), bytes);
    expect(result('alias.private/secret').existsSync(), isFalse);
    expect(result(name).readAsBytesSync(), bytes);
  });

  test(
      'a stale operation stops after the completed file and keeps both sources',
      () async {
    final first = put('a.private'), second = put('b.private');
    final warnings = await setup(
        include: ['*.private'],
        current: () => !result('a.private').existsSync());
    expect(warnings, isNotEmpty);
    expect(result('a.private').readAsBytesSync(), bytes);
    expect(result('b.private').existsSync(), isFalse);
    expect(first.readAsBytesSync(), bytes);
    expect(second.readAsBytesSync(), bytes);
  });

  test('rejects metadata and parent segments even in a malformed Git listing',
      () async {
    put('bad.private');
    put(name);
    final marker = result('.git').readAsBytesSync();
    source = GitCli(
        root: root,
        runner: (executable, args, {workingDirectory}) async {
          if (args.first == 'ls-files') {
            return ProcessResult(
                1, 0, '.git/config\x00sub/../bad.private\x00$name\x00', '');
          }
          return processRunnerUtf8(executable, args,
              workingDirectory: workingDirectory);
        });
    final warnings = await setup(include: ['*']);
    expect(warnings.join(), contains('.git/config'));
    expect(warnings.join(), contains('bad.private'));
    expect(result('.git').readAsBytesSync(), marker);
    expect(result('bad.private').existsSync(), isFalse);
    expect(result(name).readAsBytesSync(), bytes);
  });

  test('stale worktrees, oversized rule sets and failed listings are safe',
      () async {
    put(name);
    expect(
        await setup(include: ['*.private'], current: () => false), isNotEmpty);
    expect(await setup(include: ['*.private', ...List.filled(128, '!$name')]),
        isNotEmpty);
    expect(await setup(include: ['*.private', '字' * 1366]), isNotEmpty);
    expect(
        await source.setupWorktree(source,
            include: ['*'], symlinks: [], current: () => true),
        isNotEmpty);
    source = GitCli(
        root: root,
        runner: (executable, args, {workingDirectory}) async {
          if (args.first == 'ls-files') {
            return ProcessResult(1, 1, '', 'failed');
          }
          return processRunnerUtf8(executable, args,
              workingDirectory: workingDirectory);
        });
    expect(await setup(include: ['*.private']), isNotEmpty);
    expect(result(name).existsSync(), isFalse);
  });
}
