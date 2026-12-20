import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_change_view.dart';
import 'package:alula_app/git/git_repository_selection.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

GitStatusEntry entry(String code, String path) =>
    GitStatusEntry(x: code[0], y: code[1], path: path);

Finder key(String name) => find.byKey(ValueKey(name));

void main() {
  setUpAll(mockNativeDragDrop);

  final entries = [
    entry('MM', 'aa/deep/dup.txt'),
    entry('MM', 'bb/dup.txt'),
    entry(' M', 'file10.txt'),
    entry(' M', 'file2.txt'),
    entry(' D', 'z/deleted.txt'),
    entry('??', 'aa/deep/new.txt'),
  ];
  const working = GitChangeGroup.workingTree;
  test('path, stable name and tooltip order match the English SCM fixture', () {
    List<String> order(GitChangeSort sort) =>
        gitChangeList(entries, working, sort).map((e) => e.path).toList();
    expect(order(GitChangeSort.path), [
      'file2.txt',
      'file10.txt',
      'aa/deep/dup.txt',
      'aa/deep/new.txt',
      'bb/dup.txt',
      'z/deleted.txt'
    ]);
    expect(order(GitChangeSort.name), [
      'z/deleted.txt',
      'aa/deep/dup.txt',
      'bb/dup.txt',
      'file2.txt',
      'file10.txt',
      'aa/deep/new.txt'
    ]);
    expect(order(GitChangeSort.status), [
      'z/deleted.txt',
      'file2.txt',
      'file10.txt',
      'aa/deep/dup.txt',
      'bb/dup.txt',
      'aa/deep/new.txt'
    ]);
    final ties = List.generate(80, (i) => entry(' M', '${80 - i}/same'));
    expect(gitChangeList(ties, working, GitChangeSort.name).map((e) => e.file),
        ties);
    expect(
        gitChangeList([entry('MD', 'a'), entry('AM', 'b')],
                GitChangeGroup.staged, GitChangeSort.status)
            .map((e) => e.path),
        ['b', 'a']);
    final rows =
        gitChangeTree(entries, compact: true, collapsed: (_) => false).toList();
    expect(rows.map((e) => e.path), [
      'aa/deep',
      'aa/deep/dup.txt',
      'aa/deep/new.txt',
      'bb',
      'bb/dup.txt',
      'z',
      'z/deleted.txt',
      'file2.txt',
      'file10.txt'
    ]);
    expect(rows.map((e) => e.depth), [0, 1, 1, 0, 1, 0, 1, 0, 0]);
    expect(
        gitChangeTree(entries, compact: false, collapsed: (p) => p == 'aa/deep')
            .map((e) => e.label),
        [
          'aa',
          'deep',
          'bb',
          'dup.txt',
          'z',
          'deleted.txt',
          'file2.txt',
          'file10.txt'
        ]);
  });

  test(
      'collapsed headers and folders are scoped, bounded and survive workspace restore',
      () {
    final one = p.absolute('one'), two = p.absolute('two');
    final selection = GitRepositorySelection()..bind('workspace', [one, two]);
    final view = selection.changes
      ..modeOverride = true
      ..sortOverride = GitChangeSort.status
      ..save(one, ['w/aa/deep', 's/'])
      ..save(two, ['s/aa/deep']);
    expect(view.sort, GitChangeSort.path);
    final restored = GitRepositorySelection()
      ..pendingRestore = jsonDecode(jsonEncode(selection.encode()))
      ..bind('workspace', [one, two]);
    expect(restored.changes.tree, isTrue);
    restored.changes.modeOverride = false;
    expect(restored.changes.sort, GitChangeSort.status);
    expect(restored.changes.collapsed(one), {'w/aa/deep', 's/'});
    expect(restored.changes.collapsed(two), {'s/aa/deep'});
    restored.bind('workspace', [two]);
    expect(restored.changes.collapsed(one), isEmpty);
    restored.changes.save(two, List.generate(600, (i) => 'w/x$i'));
    expect(restored.changes.collapsed(two), hasLength(512));
    restored.bind('different', [two]);
    expect(restored.changes.collapsed(two), isEmpty);
    expect(restored.changes.sort, GitChangeSort.path);
    expect(restored.changes.tree, isFalse);
  });

  testWidgets(
      'folders never write, shift includes directories and remapping follows files',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 1050);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <String>[];
    final view = GitChangeView();
    Future<void> show(
        {bool tree = true,
        bool compact = true,
        String root = 'first',
        GitChangeSort sort = GitChangeSort.path,
        List<GitStatusEntry>? rows}) async {
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark().copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
              body: GitChangesList(
            repository: root,
            tree: tree,
            sort: sort,
            compact: compact,
            collapsed: view.collapsed(root),
            onCollapsed: (values) => view.save(root, values),
            entries: rows ?? entries,
            onOpen: (e, {required preserveFocus, required staged}) async {
              calls.add('open $staged ${e.path}');
            },
            onStage: (path) async {
              calls.add('stage $path');
            },
            onUnstage: (path) async {
              calls.add('unstage $path');
            },
          ))));
      await tester.pump();
    }

    bool selected(String id) =>
        tester.widget<ListTile>(key('git-$id')).selected;
    bool focused(String id) =>
        tester.widget<Semantics>(key('git-focus-$id')).properties.focused!;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    Future<void> modify(String id, LogicalKeyboardKey mod) async {
      await tester.sendKeyDownEvent(mod);
      await tester.tap(key('git-$id'));
      await tester.sendKeyUpEvent(mod);
      await tester.pump();
    }

    await show();
    const folder = 'folder-w-aa/deep',
        first = 'w-aa/deep/dup.txt',
        last = 'w-bb/dup.txt';
    await tester.tap(key('git-$folder'));
    await tester.pump();
    expect(focused(folder), isTrue);
    expect(key('git-$first'), findsNothing);
    expect(key('git-s-aa/deep/dup.txt'), findsOneWidget);
    await show(root: 'second');
    expect(key('git-$first'), findsOneWidget);
    await show();
    expect(key('git-$first'), findsNothing);
    await tester.tap(key('git-$folder'));
    await tester.pump();
    await press(LogicalKeyboardKey.arrowRight);
    expect(focused(first), isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(focused(folder), isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(key('git-$first'), findsNothing);
    await press(LogicalKeyboardKey.contextMenu);
    expect(key('scm-context-stage'), findsNothing);
    await press(LogicalKeyboardKey.enter);
    expect(key('git-$first'), findsOneWidget);
    await modify(first, LogicalKeyboardKey.controlLeft);
    await modify(last, LogicalKeyboardKey.shiftLeft);
    expect(selected(first) && selected('w-aa/deep/new.txt') && selected(last),
        isTrue);
    expect(selected('s-bb/dup.txt'), isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(focused('folder-w-bb') && !selected(last), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(focused('w-aa/deep/new.txt'), isTrue);
    expect(calls, isEmpty);
    await show(tree: false, sort: GitChangeSort.status);
    expect(selected(first) && focused('w-aa/deep/new.txt'), isTrue);
    await press(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(key('scm-context-stage'), findsOneWidget);
    await show(tree: false, sort: GitChangeSort.name);
    await tester.tap(key('scm-context-stage'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    final moved = [...entries.take(5), entry('A ', 'aa/deep/new.txt')];
    await show(compact: false, rows: moved);
    expect(
        focused('s-aa/deep/new.txt') &&
            selected('s-aa/deep/new.txt') &&
            selected(first),
        isTrue);
    await press(LogicalKeyboardKey.enter);
    expect(calls, ['open true aa/deep/new.txt']);
    await show(rows: moved.reversed.toList());
    expect(focused('s-aa/deep/new.txt'), isTrue);
    await tester.tap(key('git-action-s-aa/deep/new.txt'));
    expect(calls.last, 'unstage aa/deep/new.txt');
  });

  testWidgets(
      'real repository settings, menu, collapse and commands stay local to the view',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-tree-');
    String path(String name) => p.join(profile.path, name);
    final root = Directory(path('repo'))..createSync();
    File file(String name) => File(p.join(root.path, name));
    tester.view.physicalSize = const Size(1550, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    String git(List<String> args, {int exit = 0}) {
      final result = Process.runSync(
          'git',
          [
            '-c',
            'commit.gpgsign=false',
            '-c',
            'user.name=Fixture',
            '-c',
            'user.email=fixture@example.invalid',
            ...args
          ],
          workingDirectory: root.path,
          stdoutEncoding: utf8);
      expect(result.exitCode, exit, reason: result.stderr.toString());
      return result.stdout as String;
    }

    git(['init', '-q', '-b', 'initial']);
    git(['config', 'core.autocrlf', 'false']);

    const names = [
      'aa/deep/dup.txt',
      'bb/dup.txt',
      'file10.txt',
      'file2.txt',
      'z/deleted.txt'
    ];
    for (final name in names) {
      file(name)
        ..createSync(recursive: true)
        ..writeAsStringSync('base');
    }
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    for (final name in names.take(4)) {
      file(name).writeAsStringSync('modified');
    }
    git(['add', '--', ...names.take(2)]);
    for (final name in names.take(2)) {
      file(name).writeAsStringSync('work');
    }
    file(names.last).deleteSync();
    file('aa/deep/new.txt').writeAsStringSync('hello');
    final before = git(['ls-files', '-s']);
    final status = git(['status', '--porcelain', '-uall']);
    final config = File(path('settings.json'));
    void settings(bool compact) => config.writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          'scm.defaultViewMode': 'tree',
          'scm.defaultViewSortKey': 'name',
          'scm.compactFolders': compact,
        }));
    settings(true);
    late CommandService commands;
    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 260; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('$reason version=${commands.context['git.statusVersion']}');
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    bool visible(String id) => key('git-$id').evaluate().isNotEmpty;

    await until(() => visible('folder-w-aa/deep'), 'compact tree');
    final version = commands.context['git.statusVersion'];
    Future<void> run(String action) async {
      await commands.execute('workbench.scm.action.$action');
      await tester.pumpAndSettle();
    }

    Future<void> menu(String id) async {
      await tester.tap(key('git-change-view'));
      await tester.pumpAndSettle();
      await tester.tap(key('git-$id'));
      await tester.pumpAndSettle();
    }

    double top(String id) => tester.getTopLeft(key('git-w-$id')).dy;
    expect(commands.context['scmViewMode'], 'tree');
    expect(commands.context['scmViewSortKey'], 'path');
    await run('setSortKey.status');
    await run('setListViewModeNavigation');
    expect(commands.context['scmViewSortKey'], 'name');
    expect(top(names.last), lessThan(top(names.first)));
    expect(top(names.first), lessThan(top('file2.txt')));
    await menu('sort-path');
    expect(top('file2.txt'), lessThan(top('file10.txt')));
    expect(top('file10.txt'), lessThan(top(names.first)));
    await run('setSortKey.status');
    expect(top(names.last), lessThan(top('file2.txt')));
    await menu('view-tree');
    expect(visible('folder-w-aa/deep'), isTrue);
    await tester.tap(key('git-collapse-w'));
    await tester.pumpAndSettle();
    expect(visible('w-aa/deep/dup.txt'), isFalse);
    expect(visible('s-aa/deep/dup.txt'), isTrue);
    expect(visible('w-file10.txt'), isTrue);
    await run('setListViewMode');
    expect(commands.context['scmViewSortKey'], 'status');
    expect(visible('w-aa/deep/dup.txt'), isTrue);
    await run('setTreeViewModeNavigation');
    expect(visible('w-aa/deep/dup.txt'), isFalse);
    expect(commands.context['git.statusVersion'], version);
    expect(jsonDecode(config.readAsStringSync())['scm.defaultViewSortKey'],
        'name');
    settings(false);
    await until(() => visible('folder-w-aa') && visible('folder-w-aa/deep'),
        'uncompressed tree');
    await tester.tap(key('git-folder-w-aa/deep'));
    await tester.pumpAndSettle();
    expect(visible('w-aa/deep/dup.txt'), isTrue);
    unawaited(commands.execute('git.refresh'));
    await until(
        () => commands.context['git.statusVersion'] != version, 'refresh');
    expect(visible('w-bb/dup.txt'), isFalse);
    expect(visible('w-aa/deep/dup.txt'), isTrue);
    expect(git(['ls-files', '-s']), before);
    expect(git(['status', '--porcelain', '-uall']), status);
    expect(file(names.first).readAsStringSync(), 'work');
  });
}
