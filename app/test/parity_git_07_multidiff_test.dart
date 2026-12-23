import 'dart:async';
import 'dart:io';

import 'dart:convert';
import 'package:alula_app/git/git_multi_diff.dart';
import 'package:alula_app/git/git_multi_diff_view.dart';
import 'package:alula_app/editor/bulk_edit_multidiff_preview.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_resource.dart';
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
List<int> bytesOf(String value) => utf8.encode('\uFEFF${text(value)}');
void main() {
  setUpAll(mockNativeDragDrop);
  test(
      'independent read-only history, index and live files keep order and sides',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-multi-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final f = _Fixture(profile);
    f.put('both.txt', 'initial');
    f.put('old.txt', 'old');
    f.put('delete.txt', 'delete');
    f.put('zap.txt', 'zap');
    f.file('raw.bin').writeAsBytesSync([0, 1, 2]);
    f.git(['add', '-A']);
    f.git(['commit', '-qm', 'initial']);
    f.put('both.txt', 'head');
    f.git(['mv', 'old.txt', 'history.txt']);
    f.git(['rm', '-q', 'delete.txt']);
    f.git(['commit', '-qam', 'rename']);
    f.put('both.txt', 'index');
    f.git(['mv', 'history.txt', '中文 😀.txt']);
    f.git(['add', '-A']);
    f.put('both.txt', 'disk');
    f.file('raw.bin').writeAsBytesSync([0, 2, 1]);
    f.file('zap.txt').deleteSync();
    f.put('new.txt', 'new');
    f.put('a.txt', 'first');
    final index = f.git(['write-tree']);
    final git = GitCli(root: f.root.path);
    final status = await git.readStatus();
    GitMultiInput group(GitChangeGroup g) => GitMultiInput.scm(
        f.root.path, g, status.head, status.entries, GitUntrackedMode.separate);
    final working = group(GitChangeGroup.workingTree);
    final staged = group(GitChangeGroup.staged);
    final untracked = group(GitChangeGroup.untracked);
    final details = GitCommitDetails(git);
    final history = GitMultiInput.history(
        await details.changes(await details.read(status.head!)), 7);
    details.close();
    expect({working.id, staged.id, untracked.id, history.id}, hasLength(4));
    expect(
        working.files.map((e) => e.path), ['both.txt', 'raw.bin', 'zap.txt']);
    expect(staged.files.map((e) => e.label),
        ['both.txt', 'history.txt → 中文 😀.txt']);
    expect(untracked.files.map((e) => e.path), ['a.txt', 'new.txt']);
    expect(history.files.map((e) => e.label),
        ['both.txt', 'delete.txt', 'old.txt → history.txt']);
    Future<GitMultiSnapshot> read(GitMultiInput input, int i) async {
      final owner = GitMultiReader(git);
      try {
        return await owner.read(
            input,
            input.files[i],
            (path) => path.endsWith('both.txt')
                ? (dirty: true, text: text('dirty'))
                : null);
      } finally {
        owner.close();
      }
    }

    final original = await read(history, 0);
    expect(original.left, text('initial'));
    expect(original.right, text('head'));
    expect(original.editable, isFalse);
    expect((await read(history, 1)).right, isNull);
    expect((await read(history, 2)).left, text('old'));
    final stage = await read(staged, 0);
    expect(stage.left, text('head'));
    expect(stage.right, text('index'));
    expect(stage.editable, isFalse);
    expect((await read(staged, 1)).right, text('old'));
    final live = await read(working, 0);
    expect(live.left, text('index'));
    expect(live.right, text('dirty'));
    expect(live.editable && live.dirty, isTrue);
    await expectLater(read(working, 1), throwsA(isA<GitError>()));
    final deleted = await read(working, 2);
    expect(deleted.right, isNull);
    expect(deleted.left, text('zap'));
    expect(deleted.editable, isFalse);
    final added = await read(untracked, 1);
    expect(added.left, isNull);
    expect(added.editable, isTrue);
    expect(added.right, text('new'));
    expect(f.git(['write-tree']), index);
    expect(f.file('both.txt').readAsBytesSync(), bytesOf('disk'));
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
      'large inputs load visible rows only, isolate failures and retire reads on close',
      (tester) async {
    final pending = Completer<void>();
    final calls = <String>[];
    final git = GitCli(
        root: p.absolute('root'),
        runner: (exe, args, {workingDirectory}) async {
          final id = args.last;
          calls.add(id);
          if (id.endsWith('0000')) return ProcessResult(1, 1, '', 'missing');
          if (id.endsWith('0002')) await pending.future;
          if (args[1] == '-s') return ProcessResult(1, 0, '4', '');
          return ProcessResult(1, 0, utf8.encode('row\n'), '');
        });
    final entries = List.generate(
        1500,
        (i) => GitStatusEntry(
            x: 'D', y: ' ', path: 'file-${i.toString().padLeft(4, '0')}'));
    final input = GitMultiInput.scm(p.absolute('root'), GitChangeGroup.staged,
        'a' * 40, entries, GitUntrackedMode.separate);
    final key = GlobalKey<GitMultiDiffViewState>();
    Future<void> show() async {
      await tester.pumpWidget(MaterialApp(
          home: Material(
              child: GitMultiDiffView(
                  key: key,
                  input: input,
                  git: git,
                  tabs: [input],
                  buffer: (_) => null,
                  onSelect: (_) {},
                  onClose: () {},
                  details: () {},
                  stage: (_) {},
                  open: (_, __, ___) {}))));
      await tester.pump();
      await tester.pump();
    }

    await show();
    expect(find.byKey(const ValueKey('git-multi-error-file-0000')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('git-multi-file-0001-diff-rows')),
        findsOneWidget);
    expect(calls.length, lessThan(24));
    key.currentState!.select('file-0001');
    await tester.pump();
    key.currentState!.command('collapseAll');
    await tester.pump();
    expect(find.byType(MultiDiffRows), findsNothing);
    key.currentState!.command('goToNextChange');
    await tester.pump();
    await tester.pump();
    expect(input.folded.contains('file-0001'), isFalse);
    await tester.pump();
    expect(find.byKey(const ValueKey('git-multi-file-0001-current-0')),
        findsOneWidget);
    key.currentState!.command('goToNextChange');
    await tester.pump();
    await tester.pump();
    expect(input.selected, 'file-0002');
    key.currentState!.command('goToPreviousChange');
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(input.selected, 'file-0001');
    expect(find.byKey(const ValueKey('git-multi-file-0001-current-0')),
        findsOneWidget);
    input.refresh(
        input.head, entries.skip(1).toList(), GitUntrackedMode.separate);
    await show();
    expect(input.selected, 'file-0001');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'scm.multiDiff');
    key.currentState!.command('expandAll');
    await tester.pump();
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Multi Diff commands preserve dirty input, stage identity, and background tabs',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-git-dirty-');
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
    GitChangesList list() =>
        tester.widget<GitChangesList>(find.byType(GitChangesList));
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
    await tester.enterText(fields.first, normalized('dirty'));
    await tester.pump(const Duration(milliseconds: 250));
    GitMultiDiffView view() =>
        tester.widget<GitMultiDiffView>(find.byType(GitMultiDiffView));
    MultiDiffRows rows() =>
        tester.widget<MultiDiffRows>(find.byType(MultiDiffRows).first);
    await commands.execute('git.viewStagedChanges');
    await until(() => visible('git-multi-side-same.txt'), 'staged');
    expect(rows().diff.originalText, text('HEAD'));
    expect(rows().diff.modifiedText, text('index'));
    await tester.tap(key('git-multi-side-same.txt'));
    await until(() => visible('git-multi-read-preview'), 'locked');
    expect(visible('git-multi-edit-modified-editor'), isFalse);
    await tester.pumpAndSettle();
    await tester.tap(key('git-multi-read-close'));
    await tester.pumpAndSettle();
    await commands.execute('git.viewUntrackedChanges');
    await until(() => visible('git-multi-side-new.txt'), 'untracked');
    expect(view().input.files.single.kind, 'A');
    await commands.execute('git.viewChanges');
    await until(() => visible('git-multi-side-same.txt'), 'working');
    expect(view().tabs, hasLength(3));
    expect(view().input.files.map((e) => e.path), ['neighbor.txt', 'same.txt']);
    final active =
        tester.state<GitMultiDiffViewState>(find.byType(GitMultiDiffView));
    active.select('same.txt');
    await tester.pump(const Duration(milliseconds: 300));
    await until(() => visible('git-multi-side-same.txt'), 'after reveal');
    final pair = tester.widget<MultiDiffRows>(find.byWidgetPredicate(
        (w) => w is MultiDiffRows && w.keyPrefix == 'git-multi-same.txt'));
    expect(pair.diff.originalText, text('index'));
    expect(pair.diff.modifiedText, text('dirty'));
    await tester.tap(key('git-multi-side-same.txt'));
    await until(() => visible('git-multi-edit-modified-editor'), 'editable');
    await tester.pump(const Duration(milliseconds: 400));
    final modified = find.descendant(
        of: key('git-multi-edit-modified-editor'),
        matching: find.byType(TextField));
    await tester.enterText(modified, normalized('edited'));
    await until(() => doc.resync().content == normalized('edited'), 'document');
    await tester.tap(key('git-multi-edit-close'));
    await tester.pump(const Duration(milliseconds: 500));
    await until(() => visible('git-multi-side-same.txt'), 'reload');
    expect(doc.isDirty, isTrue);
    expect(sameFile.readAsBytesSync(), initialBytes);
    expect(repo.git(['ls-files', '--stage', '-z']), index);
    await commands.execute('multiDiffEditor.collapseAll');
    await tester.pump();
    expect(view().input.folded, hasLength(2));
    await commands.execute('multiDiffEditor.expandAll');
    await tester.pump();
    expect(view().input.folded, isEmpty);
    repo.git(['add', 'neighbor.txt']);
    unawaited(commands.execute('git.refresh'));
    await until(() => view().input.files.length == 1, 'list change');
    expect(view().input.selected, 'same.txt');
    await until(() => visible('git-multi-side-same.txt'), 'after refresh');
    expect(rows().diff.modifiedText, text('edited'));
    expect(list().entries.any((e) => e.path == 'same.txt'), isTrue);
    await commands.execute('git.closeAllDiffEditors');
    await tester.pump();
    expect(visible('git-multi'), isFalse);
    unawaited(commands.execute('git.openAllChanges'));
    await until(
        () => find.text('new.txt').evaluate().length >= 2, 'background');
    expect(doc.resync().content, normalized('edited'));
    expect(tester.widget<TextField>(fields.first).controller!.text,
        normalized('edited'));
    expect(sameFile.readAsBytesSync(), initialBytes);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
