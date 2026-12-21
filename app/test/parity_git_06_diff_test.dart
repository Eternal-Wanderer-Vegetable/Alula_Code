import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_change_editor.dart';
import 'package:alula_app/git/git_change_preview.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_diff_patch.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

String text(String version) => '👩‍💻 e\u0301\r\n$version\r\n';
String ref(GitChangeSide input) =>
    jsonDecode(Uri.decodeComponent(input.uri.query))['ref'] as String;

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
    put('gone.txt', 'gone');
    put('old.txt', 'rename');
    file('data.bin').writeAsBytesSync([1, 0, 3]);
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
  }

  void change() {
    git(['mv', 'old.txt', 'new.txt']);
    put('same.txt', 'index');
    put('add.txt', 'added');
    git(['add', '.']);
    file('gone.txt').deleteSync();
    put('same.txt', 'disk');
    put('other.txt', 'other');
    file('data.bin').writeAsBytesSync([2, 0, 4]);
  }
}

void main() {
  setUpAll(mockNativeDragDrop);

  test(
      'before the first commit the index exists without a HEAD or disk fallback',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-unborn-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile);
    const name = 'first #原 %22+😀.txt';
    repo.put(name, 'first');
    repo.git(['add', '.']);
    repo.put(name, 'disk');
    final git = GitCli(root: repo.root.path);
    final data = await git.readStatus();
    expect(data.head, isNull);
    final item = data.entries.single;
    Future<GitChangePreview> open(bool staged, {bool head = false}) =>
        GitChangePreview.open(git, item,
            head: data.head,
            staged: staged,
            similarityThreshold: 50,
            openHead: head);
    final added = await open(true);
    expect(added.left, isNull);
    expect(added.right.text, text('first'));
    expect(ref(added.right), '');
    expect(jsonDecode(Uri.decodeComponent(added.right.uri.query))['path'],
        repo.file(name).path);
    await expectLater(open(true, head: true), throwsA(isA<GitError>()));
    final modified = await open(false);
    expect(ref(modified.left!), '~');
    expect(modified.left!.text, text('first'));
    expect(modified.right.text, text('disk'));
  });

  test(
      'linked compare reads the primary workspace or opens only the existing resource',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-linked-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile)..seed();
    final peer = p.join(profile.path, 'peer');
    repo.git(['worktree', 'add', '-q', '-b', 'topic', peer]);
    repo.put('same.txt', 'workspace');
    File(p.join(peer, 'same.txt')).writeAsStringSync(text('linked'));
    final git = GitCli(root: peer);
    final data = GitStatusSnapshot(peer, 1, await git.readStatus());
    expect(data.workspace, isNotNull);
    Future<GitChangePreview> open() =>
        GitChangePreview.open(git, data.entries.single,
            head: data.head,
            staged: false,
            similarityThreshold: 50,
            compare: true,
            workspace: data.workspace);
    final item = await open();
    expect(item.left!.text, text('workspace'));
    expect(item.right.text, text('linked'));
    expect(item.left!.uri.scheme, 'file');
    expect(item.right.uri.scheme, 'file');
    expect(item.patch, contains('-workspace'));
    expect(item.patch, contains('+linked'));
    expect(parseGitDiffPatch(item.patch!).fallbackReason, isNull);
    final deck = GitChangeDeck()
      ..show(item)
      ..closeDiffs();
    expect(deck.active, item);
    repo.file('same.txt').deleteSync();
    expect((await open()).left, isNull);
  });

  testWidgets(
      'SCM clicks and commands keep index, disk, HEAD and single resources distinct',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-git-diff-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Fixture(profile)
      ..seed()
      ..change();
    final index = repo.git(['ls-files', '--stage', '-z']);
    final bytes = repo.file('same.txt').readAsBytesSync();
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
    void settings(bool click) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          'git.openDiffOnClick': click,
          'git.closeDiffOnOperation': true,
        }));
    settings(true);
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
    GitChangesList list() =>
        tester.widget<GitChangesList>(find.byType(GitChangesList));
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

    await until(() => visible('git-s-same.txt'), 'status');
    final staged = await click('git-s-same.txt', 'same.txt（暂存区）');
    expect(staged.left!.text, text('HEAD'));
    expect(ref(staged.left!), 'HEAD');
    expect(staged.right.text, text('index'));
    expect(ref(staged.right), '');
    expect(staged.left!.readOnly && staged.right.readOnly, isTrue);
    expect(staged.patch, contains('+index'));
    await tester.tap(key('git-change-right'));
    await tester.pumpAndSettle();
    expect(find.textContaining('索引（只读）'), findsOneWidget);
    await tester.tap(find.text('关闭').last);
    await tester.pumpAndSettle();
    final working = await click('git-w-same.txt', 'same.txt（工作区）');
    expect(working.left!.text, text('index'));
    expect(ref(working.left!), '~');
    expect(working.left!.readOnly, isTrue);
    expect(working.right.text, text('disk'));
    expect(working.right.readOnly, isFalse);
    expect(
        working.right.uri.toString(), localFileUri(repo.file('same.txt').path));
    expect(working.patch, contains('+disk'));
    await tester.tap(key('git-w-same.txt'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(visible('scm-context-workspace'), isFalse);
    await tester.tap(key('scm-context-head'));
    await until(() => active()?.title == 'same.txt（HEAD）', 'HEAD action');
    expect(active()!.left, isNull);
    expect(active()!.right.text, text('index'));
    expect(ref(active()!.right), '~');
    unawaited(commands.execute('git.openChange', arguments: working.right.uri));
    await until(() => active()?.title == working.title, 'URI');
    final add = await click('git-s-add.txt', 'add.txt（暂存区）');
    expect(add.left, isNull);
    expect(add.right.text, text('added'));
    final deleted = await click('git-w-gone.txt', 'gone.txt（已删除）');
    expect(deleted.left, isNull);
    expect(deleted.right.text, text('gone'));
    expect(ref(deleted.right), 'HEAD');
    final rename = await click('git-s-new.txt', 'new.txt（暂存区）');
    expect(rename.left!.uri.pathSegments.last, 'old.txt');
    expect(rename.right.uri.pathSegments.last, 'new.txt');
    final binary = await click('git-w-data.bin', 'data.bin（工作区）');
    expect(binary.binary, isTrue);
    expect(visible('git-diff-binary'), isTrue);
    await commands.execute('git.closeAllDiffEditors');
    await tester.pumpAndSettle();
    expect(editor()!.deck.items.map((e) => e.title),
        unorderedEquals(['same.txt（HEAD）', 'add.txt（暂存区）', 'gone.txt（已删除）']));
    expect(repo.file('gone.txt').existsSync(), isFalse);
    expect(repo.git(['ls-files', '--stage', '-z']), index);
    expect(repo.file('same.txt').readAsBytesSync(), bytes);
    settings(false);
    await until(() => !list().openDiffOnClick, 'click setting');
    await tester.tap(key('git-w-same.txt'));
    await until(
        () =>
            visible('rust-bounded-text-input') &&
            tester
                .widget<TextField>(key('rust-bounded-text-input'))
                .controller!
                .text
                .contains('disk'),
        'open file');
    await tester.tap(key('git-inline-w-same.txt'));
    await until(() => active()?.title == working.title, 'inline diff');
    await tester.tap(key('git-change-right'));
    await until(() => visible('git-change-modified-editor'), 'edit worktree');
    await tester.pumpAndSettle();
    final field = find.descendant(
        of: key('git-change-modified-editor'),
        matching: find.byType(TextField));
    await tester.enterText(field, 'unsaved 👩‍💻');
    await tester.pump();
    await commands.execute('git.closeAllDiffEditors');
    await tester.pumpAndSettle();
    expect(visible('git-change-modified-editor'), isFalse);
    expect(
        tester
            .widget<TextField>(key('rust-bounded-text-input'))
            .controller!
            .text,
        'unsaved 👩‍💻');
    expect(repo.file('same.txt').readAsBytesSync(), bytes);
    expect(repo.git(['ls-files', '--stage', '-z']), index);
    final target = list().entries.singleWhere((e) => e.path == 'same.txt');
    final selection = (
      root: list().repository,
      selected: true,
      preserveFocus: true,
      targets: [
        (entry: target, group: GitChangeGroup.staged),
        (entry: target, group: GitChangeGroup.workingTree)
      ]
    );
    unawaited(commands.execute('git.openChange', arguments: selection));
    await until(() => active()?.title == working.title, 'two resources');
    final deck = editor()!.deck;
    expect(deck.items.where((item) => item.gitDiff), hasLength(2));
    await tester.tap(key('git-action-w-same.txt'));
    await until(() => deck.items.where((item) => item.gitDiff).length == 1,
        'close matching worktree diff');
    expect(deck.items.singleWhere((item) => item.gitDiff).title, staged.title);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
