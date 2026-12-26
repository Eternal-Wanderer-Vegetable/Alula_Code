import 'dart:async';
import 'dart:io';

import 'dart:convert';
import 'package:alula_app/git/git_blame.dart';
import 'package:alula_app/git/git_blame_host.dart';
import 'package:alula_app/git/git_cli.dart';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

String text(String version) => '👩‍💻 e\u0301\r\n$version\r\n';

class _Fixture {
  _Fixture(Directory profile)
      : root = Directory(p.join(profile.path, 'root'))..createSync() {
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
  }

  final Directory root;
  File file(String name) => File(p.join(root.path, name));

  List<int> git(List<String> args) {
    final r = Process.runSync('git', ['--literal-pathspecs', ...args],
        workingDirectory: root.path, stdoutEncoding: null);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    return r.stdout as List<int>;
  }

  void put(String fileName, String version) =>
      file(fileName).writeAsStringSync('\uFEFF${text(version)}');

  void seed() {
    put('same.txt', 'HEAD');

    put('clean.txt', 'base');
    put('neighbor.txt', 'base');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    git(['checkout', '-qb', 'topic']);
    put('same.txt', 'topic');
    git(['commit', '-qam', 'topic']);
    git(['checkout', '-q', 'main']);
    put('same.txt', 'index');
    git(['add', 'same.txt']);
    put('same.txt', 'disk');
    put('neighbor.txt', 'changed');
  }
}

String normalized(String value) => text(value).replaceAll('\r\n', '\n');

String by(GitBlameLine line) =>
    line.commit?.author ?? (line.staged ? 'index' : 'work');
void main() {
  setUpAll(mockNativeDragDrop);
  test('blame follows committed and staged renames, whitespace, CRLF and edits',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-blame-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile);
    const name = '中文 😀.txt';
    final rows = [
      '\ufefffirst',
      'white space',
      'third',
      'stage',
      'work',
      '👩‍💻 e\u0301',
      'tail'
    ];
    String body() => '${rows.join('\r\n')}\r\n';
    void commit(String message) {
      repo.git(['add', '-A']);
      repo.git(['commit', '-qm', message]);
    }

    String head() => utf8.decode(repo.git(['rev-parse', 'HEAD'])).trim();
    repo.git(['config', 'user.name', 'Alice']);
    repo.file('before.txt').writeAsStringSync(body());
    repo.file('raw.bin').writeAsBytesSync([1, 0, 2]);
    commit('base');
    final base = head();
    repo.git(['config', 'user.name', 'Bob']);
    repo.git(['mv', 'before.txt', name]);
    rows[1] = 'white    space';
    rows[2] = 'third changed';
    repo.file(name).writeAsStringSync(body());
    commit('renamed');
    final tip = head();
    rows[3] = 'staged';
    repo.file(name).writeAsStringSync(body());
    repo.git(['add', name]);
    rows[4] = 'working';
    repo.file(name).writeAsStringSync(body());
    final bytes = repo.file(name).readAsBytesSync();
    final index = repo.git(['write-tree']);
    rows.insert(2, 'inserted');
    final text = body().substring(1);
    final reader = GitBlameReader(GitCli(root: repo.root.path));
    addTearDown(reader.close);
    Future<GitBlameBase> read(String id, String path,
            {String? staged, bool ignore = false}) async =>
        parseGitBlame((await reader.read(
            commit: id,
            path: path,
            indexPath: staged,
            ignoreWhitespace: ignore))!);
    final normal = await read(tip, name, staged: name);
    expect(normal.lines.map(by),
        ['Alice', 'Bob', 'Bob', 'Alice', 'Alice', 'Alice', 'Alice']);
    expect(normal.lines.first.path, 'before.txt');
    expect(normal.lines[1].path, name);
    expect(normal.lines[1].commit!.id, tip);
    expect(normal.lines[1].commit!.subject, 'renamed');
    expect(normal.lines[1].commit!.email, 'test@example.invalid');
    expect(normal.lines.last.commit!.id, base);
    final live = projectGitBlame((base: normal, text: text));
    expect(live.map(by),
        ['Alice', 'Bob', 'work', 'Bob', 'index', 'work', 'Alice', 'Alice']);
    expect(live.map((line) => line.originalLine),
        [1, 2, null, 3, null, null, 6, 7]);
    final ignored = await read(tip, name, staged: name, ignore: true);
    expect(ignored.lines.map(by),
        ['Alice', 'Alice', 'Bob', 'Alice', 'Alice', 'Alice', 'Alice']);
    final history = await read(base, 'before.txt');
    expect(history.lines.every((e) => e.commit!.id == base), isTrue);
    expect(repo.file(name).readAsBytesSync(), bytes);
    expect(repo.git(['write-tree']), index);
    repo.git(['mv', name, 'next.txt']);
    final next = await read(tip, name, staged: 'next.txt');
    expect(projectGitBlame((base: next, text: text)).map(by), live.map(by));
    await expectLater(read(tip, 'raw.bin'), throwsFormatException);
    await expectLater(read(tip, 'new.txt'), throwsA(isA<GitError>()));
    expect(
        await reader.read(commit: 'HEAD', path: name, ignoreWhitespace: false),
        isNull);
    expect(
        await reader.read(
            commit: tip, path: '../other', ignoreWhitespace: false),
        isNull);
    reader.close();
    expect(await reader.read(commit: tip, path: name, ignoreWhitespace: false),
        isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test(
      'incremental blocks can arrive in chunks, missing or overlapping lines are rejected',
      () {
    final id = 'a' * 40;
    final first =
        '$id 1 1 2\nauthor Alice\nauthor-mail <a@b>\nauthor-time 3\nsummary base\nfilename a\n';
    final last = '$id 3 3 1\nfilename a\n';
    GitBlameBase parse(String contents) => parseGitBlame(
        (head: 'a\nb\nc', index: 'a\nb\nc', incremental: contents));
    final result = parse(first + last);
    final reordered = parse(first.replaceFirst('1 1 2', '3 3 1') +
        last.replaceFirst('3 3 1', '1 1 2'));
    expect(reordered.lines.map((l) => l.originalLine), [1, 2, 3]);
    expect(result.lines.last.commit!.timestamp, 3);
    expect(projectGitBlame((base: result, text: 'c')).single.originalLine, 3);
    expect(
        projectGitBlame((base: result, text: 'one\na\nc'))
            .map((e) => e.originalLine),
        [null, 1, 3]);
    expect(projectGitBlame((base: result, text: '')), isEmpty);
    expect(() => parse(first), throwsFormatException);
    expect(() => parse(first + last + last), throwsFormatException);
    expect(() => parse(first + last.replaceFirst('3 3 1', '3 0 1')),
        throwsFormatException);
    expect(() => parse(first + last.replaceFirst('3 3 1', '3 3 9999999')),
        throwsFormatException);
    expect(() => parse(first + last.replaceFirst('filename', 'truncated')),
        throwsFormatException);
    expect(() => projectGitBlame((base: result, text: '\n' * 8200)),
        throwsFormatException);
  });

  test(
      'no subscribers, file switch, same path in another root and last unsubscribe',
      () async {
    final first = Completer<void>(), wait = Completer<void>();
    final id = '1' * 40;
    final calls = <String>[], seen = <String>[];
    Future<ProcessResult> run(String exe, List<String> args,
        {String? workingDirectory}) async {
      final root = p.basename(workingDirectory!);
      if (args.first == 'cat-file') {
        return ProcessResult(
            1, 0, args[1] == '-s' ? '4' : utf8.encode('one\n'), '');
      }
      expect(args.first, 'blame');
      expect(args.last, 'file');
      calls.add(root);
      if (root == 'first' && !first.isCompleted) {
        first.complete();
        await wait.future;
      }
      return ProcessResult(
          1,
          0,
          '$id 1 1 1\nauthor $root\nauthor-mail <a@b>\nauthor-time 3\nsummary base\nfilename file\n',
          '');
    }

    var root = 'first', version = 0, ignore = false;
    final stamp = Object(), document = Object();
    GitBlameSource? active() => root.isEmpty
        ? null
        : GitBlameSource(
            git: GitCli(root: p.absolute(root), runner: run),
            document: document,
            version: version,
            snapshot: stamp,
            path: 'file',
            commit: id,
            ignoreWhitespace: ignore,
            isCurrent: () => true,
            readText: () => version == 0 ? 'one\n' : 'new\none\n');
    final c = GitBlameController(active);
    addTearDown(c.dispose);
    void changed() {
      if (c.value != null) seen.add(p.basename(c.value!.root));
    }

    Future<void> loaded() async {
      for (int i = 0; i < 300 && c.value == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(c.value, isNotNull);
    }

    c.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(calls, isEmpty);
    c.addListener(changed);
    await first.future.timeout(const Duration(seconds: 8));
    root = 'second';
    c.refresh();
    await loaded();
    expect(by(c.value!.at(1)!), 'second');
    expect(c.value!.at(0), isNull);
    expect(c.value!.at(2), isNull);
    wait.complete();
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(seen, ['second']);
    version++;
    c.refresh();
    expect(c.value, isNull);
    await loaded();
    expect(by(c.value!.at(1)!), 'work');
    expect(by(c.value!.at(2)!), 'second');
    expect(calls, ['first', 'second']);
    ignore = true;
    c.refresh();
    await loaded();
    expect(calls, ['first', 'second', 'second']);
    expect(c.cached, isTrue);
    c.removeListener(changed);
    expect(c.cached || c.reading, isFalse);
    expect(c.value, isNull);
    root = '';
    c.addListener(changed);
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(calls, hasLength(3));
    expect(c.value, isNull);
    c.removeListener(changed);
  });

  testWidgets('active workbench document owns live blame only while observed',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-blame-active-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Fixture(profile)..seed();
    repo.put('new.txt', 'untracked');
    final sameFile = repo.file('same.txt');
    final initialBytes = sameFile.readAsBytesSync();
    final index = repo.git(['ls-files', '--stage', '-z']);
    final journal = SessionStore(path: path('session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': repo.root.path,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 11, 'path': repo.file('clean.txt').path},
              {'id': 12, 'path': repo.file('neighbor.txt').path},
              {'id': 10, 'path': sameFile.path}
            ]
          }
        ]
      });
    tester.view.physicalSize = const Size(2100, 1250);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.untrackedChanges': 'separate',
      'git.autorefresh': false,
      // Exercise first/last subscription with no automatic consumers.
      'git.blame.statusBarItem.enabled': false,
      'git.closeDiffOnOperation': true,
    }));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: repo.root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: journal,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (s) => commands = s)));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    Finder key(String id) => find.byKey(ValueKey(id));
    bool visible(String id) => key(id).evaluate().isNotEmpty;
    Future<void> until(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('timeout $label');
    }

    await until(() => visible('git-s-same.txt'), 'SCM');
    final fields = key('rust-bounded-text-input');
    final doc = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;

    final model =
        GitBlameHost.of(tester.element(fields.first)) as GitBlameController;
    expect(model.cached || model.reading, isFalse);
    void watch() {}
    model.addListener(watch);
    await until(() => model.value?.path == 'same.txt', 'initial blame');
    expect(by(model.value!.at(1)!), 'Fixture');
    expect(by(model.value!.at(2)!), 'work');
    expect(model.value!.at(3), isNull);
    await tester.enterText(fields.first, 'inserted\n${normalized('index')}');
    await tester.pump(const Duration(milliseconds: 250));
    await until(
        () => model.value?.version == doc.version && model.value?.length == 3,
        'unsaved');
    expect(by(model.value!.at(1)!), 'work');
    expect(by(model.value!.at(2)!), 'Fixture');
    expect(by(model.value!.at(3)!), 'index');
    expect(sameFile.readAsBytesSync(), initialBytes);
    expect(repo.git(['ls-files', '--stage', '-z']), index);
    expect(doc.isDirty, isTrue);
    model.removeListener(watch);
    expect(model.cached || model.reading, isFalse);
    expect(model.value, isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
