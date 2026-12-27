import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart' show GitRunFailure;
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_ignore.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/git/git_worktree_link.dart';
import 'package:alula_app/workbench/explorer_view_rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root;
  late File target;
  final refused = throwsA(isA<GitError>());

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-ignore-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    target = File(p.join(root, '.gitignore'));
  });

  GitStatusStore store(GitStatusRead read) {
    final result = GitStatusStore(
      read: read,
      onChanged: (_) => fail('automatic refresh'),
      onError: (_, error) => fail(error.toString()),
      onDiscover: () async => fail('discovery'),
    )
      ..configure(false, [root])
      ..reconcile([root]);
    addTearDown(result.clear);
    return result;
  }

  const after = (
    branch: 'main',
    head: null,
    entries: [GitStatusEntry(x: ' ', y: 'M', path: '.gitignore')],
    tracking: GitBranchStatus(),
    metadata: <String>[],
  );

  test(
      'one unavailable status read after saving can recover on the same version',
      () async {
    var reads = 0;
    final status = store((path, _) async {
      expect(path, root);
      if (++reads == 1) throw const GitRunFailure('unavailable');
      return after;
    });
    final result = await status.refresh(root, retryUnavailable: () => true);
    expect(result!.version, 1);
    expect(result.entries.single.path, '.gitignore');
    expect(status[root], same(result));
    expect(reads, 2);
  });

  test('read recovery is opt-in, bounded and never replays cancellation',
      () async {
    var reads = 0;
    var reason = 'unavailable';
    final status = store((_, __) async {
      reads++;
      throw GitRunFailure(reason);
    });
    final failed =
        throwsA(isA<GitRunFailure>().having((e) => e.status, 'status', reason));
    await expectLater(status.refresh(root), failed);
    expect(reads, 1);
    await expectLater(
        status.refresh(root, retryUnavailable: () => true), failed);
    expect(reads, 3);
    for (reason in ['cancelled', 'invalid', 'outputLimit', 'timeout', 'busy']) {
      final before = reads;
      await expectLater(
          status.refresh(root, retryUnavailable: () => true),
          throwsA(
              isA<GitRunFailure>().having((e) => e.status, 'status', reason)));
      expect(reads, before + 1);
    }
    expect(status[root], isNull);
  });

  test('closing the workspace or superseding the read retires recovery',
      () async {
    var reads = 0;
    final status = store((_, __) async {
      if (++reads <= 2) throw const GitRunFailure('unavailable');
      return after;
    });
    expect(await status.refresh(root, retryUnavailable: () => false), isNull);
    expect(reads, 1);
    final older = status.refresh(root, retryUnavailable: () => true);
    await Future<void>.delayed(Duration.zero);
    final newer = await status.refresh(root);
    expect(await older, isNull);
    expect(status[root], same(newer));
    expect(newer!.version, 3);
    expect(reads, 3);
  });

  void init() {
    for (final args in [
      ['init', '-q', '--template='],
      ['config', '--local', 'core.excludesFile', p.join(root, '.git', 'empty')]
    ]) {
      final result = Process.runSync('git', args, workingDirectory: root);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }
  }

  // Pass names as NUL-delimited data. Git can evaluate wildcard examples
  // even on hosts that cannot create a file literally named "one?.md".
  Future<List<String>> ignored(List<String> names) async {
    final process = await Process.start(
        'git', ['check-ignore', '--no-index', '-z', '--stdin'],
        workingDirectory: root);
    final stdout = process.stdout.transform(utf8.decoder).join();
    final stderr = process.stderr.transform(utf8.decoder).join();
    process.stdin.add(utf8.encode('${names.join('\x00')}\x00'));
    await process.stdin.close();
    expect(await process.exitCode, 0, reason: await stderr);
    return (await stdout).split('\x00').where((s) => s.isNotEmpty).toList();
  }

  test('EOF insertion preserves duplicate rules, nesting, spaces and brackets',
      () async {
    init();
    const original = 'old.txt';
    const name = '目录/文件 名 [1].txt';
    const plain = 'note 😀.txt';
    target.writeAsStringSync(original);
    final insertion = GitIgnoreEdit.append(
        original, [r'目录\文件 名 [1].txt', plain, plain, original]);
    expect(insertion, '\n目录/文件 名 \\[1].txt\n$plain\n$plain\nold.txt\n');
    target.writeAsStringSync(insertion, mode: FileMode.append);
    expect(target.readAsStringSync(), original + insertion);
    expect(
        await ignored([
          original,
          name,
          '目录/文件 名 1.txt',
          'deeper/$name',
          plain,
          'deeper/$plain'
        ]),
        [original, name, plain, 'deeper/$plain']);
  });

  test('leading ! and # retain Git semantics while * and ? match more paths',
      () async {
    init();
    const original = 'keep.log\n';
    const names = [
      '!keep.log',
      '#comment',
      'wild*.txt',
      'one?.md',
      'dir/#file'
    ];
    final insertion = GitIgnoreEdit.append(original, names);
    expect(insertion, '!keep.log\n#comment\nwild*.txt\none?.md\ndir/#file\n');
    target.writeAsStringSync(original + insertion);
    expect(
        await ignored([
          ...names,
          'keep.log',
          'wild.txt',
          'sub/wild7.txt',
          'one.md',
          'one1.md',
          'one12.md'
        ]),
        [
          'wild*.txt',
          'one?.md',
          'dir/#file',
          'wild.txt',
          'sub/wild7.txt',
          'one1.md'
        ]);
  });

  test('UTF-8 BOM and CRLF survive exact insertion at a decoded editor EOF',
      () async {
    init();
    final bytes = utf8.encode('\ufeffold.log\r\n');
    target.writeAsBytesSync(bytes);
    final insertion = GitIgnoreEdit.append(
        utf8.decode(bytes), ['中文.log', 'other'],
        eol: '\r\n');
    expect(insertion, '中文.log\r\nother\r\n');
    target.writeAsBytesSync(utf8.encode(insertion), mode: FileMode.append);
    expect(target.readAsBytesSync(), [...bytes, ...utf8.encode(insertion)]);
    expect(await ignored(['old.log', '中文.log', 'other', 'keep']),
        ['old.log', '中文.log', 'other']);
  });

  test('Explorer keeps literal brackets and existing character classes', () {
    const original = 'logs/[ab].txt\n\\[old\\].md\n';
    const literal = '目录/文件 [1] 😀.txt';
    target.writeAsStringSync(
        original + GitIgnoreEdit.append(original, [literal, 'file].txt']));
    final rules = ExplorerIgnoreFile.read(target.path, caseSensitive: true)!;
    bool hidden(String name) => rules.ignores(name, isDirectory: false) == true;
    expect(hidden(literal), isTrue);
    expect(hidden('目录/文件 1 😀.txt'), isFalse);
    expect(hidden('file].txt'), isTrue);
    expect(hidden('logs/a.txt'), isTrue);
    expect(hidden('logs/c.txt'), isFalse);
    expect(hidden('[old].md'), isTrue);
  });

  test('empty, whitespace-only and dirty final lines mirror editor insertion',
      () {
    expect(GitIgnoreEdit.append('', ['file']), 'file\n');
    expect(GitIgnoreEdit.append('a\n  \t', ['file']), 'file\n');
    expect(GitIgnoreEdit.append('a\n# dirty', ['file']), '\nfile\n');
    expect(GitIgnoreEdit.append('a', ['file'], eol: '\r\n'), '\r\nfile\r\n');
    expect(GitIgnoreEdit.append('a', []), isEmpty);
  });

  test('invalid entries reject the whole selection before any file is opened',
      () {
    for (final path in [
      '',
      '..',
      '../outside',
      r'folder\..\other',
      '.git',
      '.GIT/config',
      r'dir\.git\HEAD',
      '/absolute',
      r'C:\root',
      r'\\host\share',
      'a\nb',
      'a\rb',
      'a\x00b'
    ]) {
      expect(() => GitIgnoreEdit.append('draft', ['good', path]), refused);
    }
    expect(
        () => GitIgnoreEdit.append('', ['good'], eol: '\n#injected'), refused);
    expect(target.existsSync(), isFalse);
  });

  test('preflight has no write side effects and refuses a read-only file',
      () async {
    expect(await GitIgnoreEdit.checkTarget(root), isFalse);
    expect(target.existsSync(), isFalse);
    final original = utf8.encode('\ufeffexisting 😀\r\n');
    target.writeAsBytesSync(original);
    expect(await GitIgnoreEdit.checkTarget(root), isTrue);
    expect(target.readAsBytesSync(), original);
    void readOnly(bool enabled) {
      final result = Platform.isWindows
          ? Process.runSync('attrib.exe', [enabled ? '+R' : '-R', target.path])
          : Process.runSync('chmod', [enabled ? '444' : '644', target.path]);
      expect(result.exitCode, 0);
    }

    readOnly(true);
    addTearDown(() => readOnly(false));
    await expectLater(GitIgnoreEdit.checkTarget(root), refused);
    expect(target.readAsBytesSync(), original);
  });

  test('missing roots, directories and directory links cannot become documents',
      () async {
    await expectLater(
        GitIgnoreEdit.checkTarget(p.join(root, 'missing')), refused);
    Directory(target.path).createSync();
    await expectLater(GitIgnoreEdit.checkTarget(root), refused);
    Directory(target.path).deleteSync();
    final destination = Directory(p.join(root, 'rules'))..createSync();
    await createWorktreeDirectoryLink(destination.path, target.path);
    await expectLater(GitIgnoreEdit.checkTarget(root), refused);
    expect(destination.existsSync(), isTrue);
  });

  test('file symlinks and broken links are never followed', () async {
    final destination = File(p.join(root, 'private'))
      ..writeAsStringSync('keep');
    Link(target.path).createSync(destination.path);
    await expectLater(GitIgnoreEdit.checkTarget(root), refused);
    expect(destination.readAsStringSync(), 'keep');
    destination.deleteSync();
    await expectLater(GitIgnoreEdit.checkTarget(root), refused);
  }, skip: Platform.isWindows);
}
