import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_change_editor.dart';
import 'package:alula_app/git/git_change_preview.dart';
import 'package:alula_app/git/git_hunk.dart';
import 'package:alula_app/git/git_diff_whitespace_projection.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_diff_patch.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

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

  String show(String name) => utf8.decode(git(['show', ':$name']));
  final base = [
    for (var n = 1; n <= 30; n++) 'line ${n.toString().padLeft(2, '0')}',
    '',
  ].join('\n');
  void put(String name, String value) => file(name).writeAsStringSync(value);
  void seed() {
    put('multi.txt', base);
    put('insert.txt', 'a\nb\n');
    put('delete.txt', 'a\nb\nc\nd\n');
    put('eof.txt', 'one\ntwo');
    put('empty.txt', '');
    put('near 😀.txt', '\uFEFFa\r\nb\r\nc\r\nd\r\ne\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    final staged = base.replaceFirst('line 03', 'index');
    put('multi.txt', staged);
    git(['add', 'multi.txt']);
    put(
        'multi.txt',
        staged
            .replaceFirst('line 13', 'first 😀')
            .replaceFirst('line 24', 'second'));
    put('insert.txt', 'a\ninsert 😀\nb\n');
    put('delete.txt', 'a\nd\n');
    put('eof.txt', 'one\nTWO');
    put('empty.txt', 'first\n');
    put('near 😀.txt', '\uFEFFa\r\nB\r\nc\r\nD\r\ne\r\n');
  }
}

List<int> rows(GitChangePreview p) =>
    projectGitDiffPatchIgnoringTrimWhitespace(parseGitDiffPatch(p.patch!))
        .changes
        .map((e) => e.firstRowIndex)
        .toList();

void main() {
  setUpAll(mockNativeDragDrop);
  test(
      'index-only hunk round trips preserve CRLF, BOM, Unicode and the last newline',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-hunk-test-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile)..seed();
    final git = GitCli(root: repo.root.path);
    final status = await git.readStatus();
    Future<GitChangePreview> open(String name, {bool staged = false}) async {
      final data = await git.readStatus();
      return GitChangePreview.open(
          git, data.entries.singleWhere((e) => e.path == name),
          head: data.head, staged: staged, similarityThreshold: 50);
    }

    Future<void> apply(GitChangePreview item, int index) =>
        applyGitHunk(git, (preview: item, sourceRow: rows(item)[index]),
            head: status.head, similarityThreshold: 50, current: () => true);
    for (final name in [
      'insert.txt',
      'delete.txt',
      'eof.txt',
      'empty.txt',
      'near 😀.txt'
    ]) {
      final disk = repo.file(name).readAsBytesSync();
      final before = repo.show(name);
      final item = await open(name);
      final near = name.startsWith('near');
      if (near) {
        expect(rows(item), hasLength(2));
        expect(item.patch!.split('@@ -'), hasLength(2));
      }
      await apply(item, near ? 1 : 0);
      expect(repo.show(name),
          near ? before.replaceFirst('d', 'D') : utf8.decode(disk));
      expect(repo.git(['show', ':$name']),
          near ? utf8.encode('\uFEFFa\r\nb\r\nc\r\nD\r\ne\r\n') : disk);
      await apply(await open(name, staged: true), 0);
      expect(repo.show(name), before);
      expect(repo.file(name).readAsBytesSync(), disk);
      expect(repo.git(['diff', '--cached', '--', name]), isEmpty);
    }
    repo.git(['config', 'diff.context', '0']);
    final noContext = await open('insert.txt');
    await expectLater(apply(noContext, 0), throwsA(isA<GitError>()));
    expect(repo.show('insert.txt'), 'a\nb\n');
    repo.git(['config', '--unset', 'diff.context']);
    final old = await open('multi.txt');
    final index = repo.show('multi.txt');
    repo.put(
        'multi.txt',
        repo
            .file('multi.txt')
            .readAsStringSync()
            .replaceFirst('first 😀', 'external'));
    await expectLater(apply(old, 1), throwsA(isA<GitError>()));
    expect(repo.show('multi.txt'), index);
    final fresh = await open('multi.txt');
    repo.git(['add', 'multi.txt']);
    final external = repo.show('multi.txt');
    await expectLater(apply(fresh, 0), throwsA(isA<GitError>()));
    expect(repo.show('multi.txt'), external);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
      'inline, navigation and aligned commands change only the selected index rows',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-git-hunk-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Fixture(profile)..seed();
    const name = 'multi.txt';
    final disk = repo.file(name).readAsBytesSync();
    final initial = repo.show(name);
    tester.view.physicalSize = const Size(1600, 1150);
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
      'git.autorefresh': false,
    }));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: repo.root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (s) => commands = s)));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    Finder key(String id) => find.byKey(ValueKey(id));
    bool visible(String id) => key(id).evaluate().isNotEmpty;
    GitChangeEditor? editor() => tester
        .widgetList<GitChangeEditor>(find.byType(GitChangeEditor))
        .firstOrNull;
    GitChangePreview? active() => editor()?.preview;
    Future<void> until(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('timeout $label');
    }

    Future<GitChangePreview> click(String id, String title) async {
      await tester.tap(key(id));
      await until(() => active()?.title == title, title);
      await tester.pumpAndSettle();
      return active()!;
    }

    await until(() => visible('git-w-multi.txt'), 'status');
    final working = await click('git-w-multi.txt', 'multi.txt（工作区）');
    await commands.execute('workbench.action.toggleMaximizedPanel');
    await tester.pumpAndSettle();
    expect(rows(working), hasLength(2));
    final firstRow = rows(working).first;
    double left(int row) => tester.getTopLeft(key('git-diff-row-$row')).dx;
    expect(left(firstRow), left(firstRow - 1));
    expect(left(firstRow), left(firstRow + 1));
    String button(GitChangePreview item, int index) =>
        'git-hunk-${rows(item)[index]}';
    await tester.tap(key(button(working, 1)));
    final second = initial.replaceFirst('line 24', 'second');
    await until(() => active()?.left?.text == second, 'second block');
    expect(repo.show(name), second);
    expect(repo.file(name).readAsBytesSync(), disk);
    expect(active()!.patch, contains('+first 😀'));
    expect(active()!.patch, isNot(contains('+second')));
    await commands.execute('git.stageChange',
        arguments: (preview: working, sourceRow: rows(working).first));
    expect(repo.show(name), second);
    await tester.tap(key('git-diff-next-change'));
    await tester.pumpAndSettle();
    unawaited(commands.execute('git.diff.stageHunk'));
    await until(() => active()?.patch == '', 'first block');
    expect(repo.git(['show', ':multi.txt']), disk);
    expect(repo.git(['diff', '--', name]), isEmpty);
    final staged = await click('git-s-multi.txt', 'multi.txt（暂存区）');
    await tester.tap(find.text('并排').last);
    await tester.pumpAndSettle();
    expect(visible('git-diff-side-by-side-rows'), isTrue);
    expect(rows(staged), hasLength(3));
    await tester.tap(key(button(staged, 1)));
    await until(() => active()?.right.text == second, 'unstage middle');
    expect(repo.show(name), second);
    final cached = utf8.decode(repo.git(['diff', '--cached', '--', name]));
    expect(cached, contains('+index'));
    expect(cached, contains('+second'));
    expect(cached, isNot(contains('+first 😀')));
    expect(utf8.decode(repo.git(['diff', '--', name])), contains('+first 😀'));
    expect(repo.file(name).readAsBytesSync(), disk);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
