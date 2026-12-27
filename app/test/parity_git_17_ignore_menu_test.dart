import 'dart:async';

import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const rows = [
    GitStatusEntry(x: 'M', y: 'M', path: 'first'),
    GitStatusEntry(x: ' ', y: 'M', path: 'second'),
    GitStatusEntry(x: '?', y: '?', path: '中文 😀'),
    GitStatusEntry(x: 'U', y: 'U', path: 'conflict'),
  ];
  const tree = [
    GitStatusEntry(x: 'M', y: 'M', path: 'dir/a'),
    GitStatusEntry(x: ' ', y: 'M', path: 'dir/sub/b'),
    GitStatusEntry(x: '?', y: '?', path: 'dir/c'),
    GitStatusEntry(x: '?', y: '?', path: 'other/d'),
  ];
  final fileAction = find.byKey(const ValueKey('scm-context-ignore'));
  final folderAction = find.byKey(const ValueKey('scm-folder-ignore'));
  final calls = <GitFileSelection>[];
  setUp(calls.clear);

  Future<void> show(
    WidgetTester tester, {
    String root = 'repo',
    bool folders = false,
    List<GitStatusEntry>? entries,
    bool enabled = true,
    int revision = 0,
    Future<void>? pending,
    GitUntrackedMode mode = GitUntrackedMode.separate,
  }) =>
      tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark().copyWith(platform: TargetPlatform.windows),
        home: Scaffold(
            body: GitChangesList(
          entries: entries ?? (folders ? tree : rows),
          repository: root,
          tree: folders,
          compact: false,
          collapsed: folders ? const {'w/dir', 'u/dir'} : const {},
          untracked: mode,
          batchRevision: revision,
          onOpen: (_, {required staged, required preserveFocus}) async =>
              fail('open'),
          onStage: (_) async => fail('stage'),
          onUnstage: (_) async => fail('unstage'),
          onFileAction: (_, __) async => fail('file command'),
          onIndexAction: !enabled
              ? null
              : (command, selection) async {
                  expect(command, 'git.ignore');
                  calls.add(selection!);
                  await pending;
                },
        )),
      ));

  Future<void> open(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey('git-$key')),
        buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, Finder action) async {
    expect(find.text('添加到 .gitignore'), findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
  }

  List<String> paths(GitFileSelection selection) => selection.targets
      .map((t) => '${t.group.rowKey}:${t.entry.path}')
      .toList();

  testWidgets(
      'ignore receives the selected SCM resources or the clicked outsider',
      (tester) async {
    await show(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (final key in ['git-u-中文 😀', 'git-w-first']) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await open(tester, 'w-first');
    await choose(tester, fileAction);
    expect(calls.single.root, 'repo');
    expect(calls.single.selected, isTrue);
    expect(paths(calls.single), ['u:中文 😀', 'w:first']);
    await open(tester, 'w-second');
    await choose(tester, fileAction);
    expect(calls.last.selected, isFalse);
    expect(paths(calls.last), ['w:second']);
    await show(tester, root: 'mixed-repo', mode: GitUntrackedMode.mixed);
    await open(tester, 'w-中文 😀');
    await choose(tester, fileAction);
    expect(paths(calls.last), ['w:中文 😀']);
  });

  testWidgets('ignore expands collapsed folders only on the selected side',
      (tester) async {
    await show(tester, folders: true);
    await open(tester, 'folder-w-dir');
    expect(find.byKey(const ValueKey('scm-folder-discard')), findsOneWidget);
    await choose(tester, folderAction);
    expect(paths(calls.single), ['w:dir/a', 'w:dir/sub/b']);
    await open(tester, 'folder-u-dir');
    await choose(tester, folderAction);
    expect(paths(calls.last), ['u:dir/c']);
    await open(tester, 'folder-u-dir');
    await show(tester, folders: true, root: 'switched');
    await choose(tester, folderAction);
    expect(calls, hasLength(2));
  });

  testWidgets(
      'ignore excludes index and merge menus and needs an index dispatcher',
      (tester) async {
    await show(tester);
    for (final key in ['s-first', 'm-conflict', 'w-first']) {
      if (key == 'w-first') await show(tester, enabled: false);
      await open(tester, key);
      expect(fileAction, findsNothing);
      Navigator.of(
              tester.element(find.byKey(const ValueKey('scm-context-open'))))
          .pop();
      await tester.pumpAndSettle();
    }
    expect(calls, isEmpty);
  });

  testWidgets('ignore survives a refresh only for the same file selection',
      (tester) async {
    await show(tester);
    await open(tester, 'w-second');
    await show(tester, entries: [
      for (final e in rows) GitStatusEntry(x: e.x, y: e.y, path: e.path)
    ]);
    await choose(tester, fileAction);
    expect(paths(calls.single), ['w:second']);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (final key in ['git-w-first', 'git-w-second']) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await open(tester, 'w-second');
    await show(tester, entries: [
      const GitStatusEntry(x: ' ', y: 'M', path: 'first'),
      ...rows.skip(1)
    ]);
    await choose(tester, fileAction);
    expect(calls, hasLength(1));
  });

  testWidgets('ignore rechecks the children of a refreshed folder',
      (tester) async {
    await show(tester, folders: true);
    await open(tester, 'folder-w-dir');
    await show(tester, folders: true, entries: [...tree]);
    await choose(tester, folderAction);
    expect(paths(calls.single), ['w:dir/a', 'w:dir/sub/b']);

    await open(tester, 'folder-w-dir');
    await show(tester, folders: true, entries: [
      ...tree,
      const GitStatusEntry(x: ' ', y: 'M', path: 'dir/new')
    ]);
    await choose(tester, folderAction);
    expect(calls, hasLength(1));
  });

  testWidgets('ignore rejects a retired batch and disables repeated writes',
      (tester) async {
    final pending = Completer<void>();
    await show(tester);
    await open(tester, 'u-中文 😀');
    await show(tester, revision: 1, pending: pending.future);
    await choose(tester, fileAction);
    expect(calls, isEmpty);
    await open(tester, 'u-中文 😀');
    await choose(tester, fileAction);
    expect(paths(calls.single), ['u:中文 😀']);
    await open(tester, 'w-second');
    expect(tester.widget<PopupMenuItem<String>>(fileAction).enabled, isFalse);
    pending.complete();
    Navigator.of(tester.element(fileAction)).pop();
    await tester.pumpAndSettle();
    await open(tester, 'w-second');
    await choose(tester, fileAction);
    expect(paths(calls.last), ['w:second']);
  });
}
