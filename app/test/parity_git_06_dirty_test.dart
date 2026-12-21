import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_change_editor.dart';
import 'package:alula_app/git/git_change_preview.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/snapshot_compare_preview.dart';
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
List<int> bytesOf(String value) => utf8.encode('\uFEFF${text(value)}');
void main() {
  setUpAll(mockNativeDragDrop);
  test('a late Git read cannot replace a newer base, edit or reopened tab',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-dirty-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile)..seed();
    final git = GitCli(root: repo.root.path);
    final data = await git.readStatus();
    final entry = data.entries.singleWhere((e) => e.path == 'same.txt');
    Future<GitChangePreview> open([GitPreviewSource? source]) =>
        GitChangePreview.open(git, entry,
            head: data.head,
            staged: false,
            similarityThreshold: 50,
            owner: source);
    final first = await open();
    final deck = GitChangeDeck()..show(first);
    var version = 1;
    Future<void> refresh(Future<GitChangePreview> result) => deck.synchronize(
        read: (_) => result,
        current: () => true,
        publish: (item) => deck.update(item.withDocument(
            normalized('edit $version'), version,
            dirty: true, crlf: true)),
        failed: (e) => fail('stale error: $e'));
    final late = Completer<GitChangePreview>();
    final old = refresh(late.future);
    repo.git(['add', 'same.txt']);
    final next = await open(first.source);
    final current = refresh(Future.value(next));
    version++;
    await current;
    late.complete(first);
    await old;
    expect(deck.active!.left!.text, text('disk'));
    expect(deck.active!.right.text, text('edit 2'));
    expect(deck.active!.documentVersion, 2);
    final obsolete = Completer<GitChangePreview>();
    final failed = refresh(obsolete.future);
    await refresh(Future.value(next));
    obsolete.completeError(StateError('superseded'));
    await failed;
    final pending = Completer<GitChangePreview>();
    final closed = refresh(pending.future);
    deck.close(first);
    final reopened = await open();
    deck.show(reopened);
    pending.complete(first);
    await closed;
    expect(deck.active, same(reopened));
  });

  testWidgets(
      'shared BOM CRLF views follow edits, saves and refreshed Git resources',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-git-dirty-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Fixture(profile)..seed();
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
      'git.autorefresh': false,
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
    await commands.execute('workbench.action.splitEditorRight');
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
    final fields = key('rust-bounded-text-input');
    TextEditingController controller(Finder f) =>
        tester.widget<TextField>(f).controller!;
    expect(fields, findsNWidgets(2));
    final doc = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;
    expect(
        tester
            .widget<RustTextInputField>(find.byType(RustTextInputField).last)
            .inputWindow
            .document,
        same(doc));
    final staged = await click('git-s-same.txt', 'same.txt（暂存区）');
    final working = await click('git-w-same.txt', 'same.txt（工作区）');
    final deck = editor()!.deck;
    const first = TextSelection(baseOffset: 0, extentOffset: 5);
    controller(fields.first).selection = first;
    await tester.pump();
    void verify(String value, bool dirty, List<int> bytes) {
      final item = deck.find(working.source)!;
      expect(item.documentVersion, doc.version);
      expect(item.left!.text, text('index'));
      expect(item.right.text, text(value));
      expect(item.dirty, dirty);
      expect(doc.isDirty, dirty);
      expect(controller(fields.first).selection, first);
      for (final field in tester.widgetList<TextField>(fields)) {
        expect(field.controller!.text, normalized(value));
      }
      expect(deck.find(staged.source)!.right.text, text('index'));
      expect(sameFile.readAsBytesSync(), bytes);
      expect(repo.git(['ls-files', '--stage', '-z']), index);
    }

    verify('disk', false, initialBytes);
    const draft = 'draft 😀';
    controller(fields.last).selection =
        const TextSelection(baseOffset: 10, extentOffset: 14);
    await tester.enterText(fields.last, normalized(draft));
    await tester.pumpAndSettle();
    await until(() => active()?.dirty == true, 'unsaved');
    verify(draft, true, initialBytes);
    expect(active()!.patch, contains('+draft 😀'));
    expect(controller(fields.last).selection.extentOffset,
        normalized(draft).length);
    await commands.execute('editor.undo');
    await until(() => active()?.dirty == false, 'undo');
    verify('disk', false, initialBytes);
    await commands.execute('editor.redo');
    await until(() => active()?.dirty == true, 'redo');
    verify(draft, true, initialBytes);
    final selection = controller(fields.last).selection;
    unawaited(commands.execute(saveFileCommandId));
    await until(() => active()?.dirty == false, 'save');
    verify(draft, false, bytesOf(draft));
    expect(controller(fields.last).selection, selection);

    await tester.tap(key('git-change-right'));
    await until(
        () => visible('git-change-modified-editor'), 'editable compare');
    await tester.pumpAndSettle();
    final modified = find.descendant(
        of: key('git-change-modified-editor'),
        matching: find.byType(TextField));
    const pending = 'pending 🔖';
    await tester.enterText(modified, normalized(pending));
    await until(() => deck.active?.dirty == true, 'edited compare');
    final cursor = controller(modified).selection;
    Future<void> refresh(String expected) async {
      unawaited(commands.execute('git.refresh'));
      await until(() {
        final diff = tester
            .widget<SnapshotComparePreview>(find.byType(SnapshotComparePreview))
            .presentation!
            .value
            .diff;
        return deck.active?.left?.text == text(expected) &&
            diff?.originalText == normalized(expected) &&
            diff?.modifiedText == normalized(pending);
      }, 'compare $expected');
      expect(deck.active!.right.text, text(pending));
      expect(deck.active!.dirty, isTrue);
      expect(controller(modified).selection, cursor);
    }

    expect(visible('editor-tab-label-editor-11'), isTrue);
    expect(visible('editor-tab-label-editor-12'), isTrue);
    repo.git(['add', 'same.txt']);
    await refresh(draft);
    repo.git(['commit', '-qm', 'saved']);
    repo.git(['checkout', '-q', 'topic']);
    await refresh('topic');
    await commands.execute('git.closeAllUnmodifiedEditors');
    await tester.pumpAndSettle();
    expect(visible('editor-tab-label-editor-11'), isFalse);
    expect(visible('editor-tab-label-editor-12'), isTrue);
    expect(visible('git-change-modified-editor'), isTrue);
    repo.put('same.txt', 'external');
    unawaited(commands.execute('git.refresh'));
    await until(
        () => list()
            .entries
            .any((e) => e.path == 'same.txt' && e.hasUnstagedChanges),
        'external change');
    final target = list().entries.singleWhere((e) => e.path == 'same.txt');
    unawaited(commands.execute('git.stage', arguments: (
      root: list().repository,
      selected: true,
      preserveFocus: true,
      targets: [(entry: target, group: GitChangeGroup.workingTree)]
    )));
    await until(
        () => !visible('git-change-modified-editor'), 'close after stage');
    await tester.pumpAndSettle();
    expect(deck.find(working.source), isNull);
    expect(deck.find(staged.source), isNotNull);
    expect(fields, findsNWidgets(2));
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, normalized(pending));
    expect(sameFile.readAsBytesSync(), bytesOf('external'));
    expect(repo.git(['show', ':same.txt']), sameFile.readAsBytesSync());
  }, timeout: const Timeout(Duration(minutes: 3)));
}
