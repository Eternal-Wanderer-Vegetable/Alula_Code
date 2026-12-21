import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_index_batch.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:flutter/services.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/workbench/commands.dart';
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

Finder key(String id) => find.byKey(ValueKey(id));

void main() {
  setUpAll(mockNativeDragDrop);

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux
  ]) {
    testWidgets(
        'selected resources and group menu retain separate contexts on $platform',
        (tester) async {
      final calls = <String>[];
      final entries = [
        const GitStatusEntry(x: 'M', y: 'M', path: 'a'),
        const GitStatusEntry(x: ' ', y: 'M', path: 'b'),
        const GitStatusEntry(x: ' ', y: 'M', path: 'c'),
        const GitStatusEntry(x: '?', y: '?', path: 'd'),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark().copyWith(platform: platform),
        home: Scaffold(
            body: GitChangesList(
          entries: entries,
          repository: 'one',
          untracked: GitUntrackedMode.separate,
          onOpen: (_, {required preserveFocus, required staged}) async {},
          onStage: (_) async => fail('unexpected legacy callback'),
          onUnstage: (_) async => fail('unexpected legacy callback'),
          onIndexAction: (id, selection) async {
            final keys = selection?.targets
                .map((t) => t.group.rowKey + t.entry.path)
                .join(',');
            calls.add('$id $keys');
          },
        )),
      ));
      Future<void> click(String id, LogicalKeyboardKey modifier) async {
        await tester.sendKeyDownEvent(modifier);
        await tester.tap(key('git-$id'));
        await tester.sendKeyUpEvent(modifier);
        await tester.pump();
      }

      final toggle = platform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await click('s-a', toggle);
      await click('w-a', toggle);
      await click('w-b', LogicalKeyboardKey.shiftLeft);
      await tester.tap(key('git-w-c'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(key('scm-context-stage'));
      await tester.pumpAndSettle();
      await tester.tap(key('git-action-w-a'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      await tester.tap(key('scm-context-stage'));
      await tester.pumpAndSettle();
      await tester.tap(key('git-action-s-a'));
      await tester.pumpAndSettle();
      await tester.tap(key('git-group-untracked'),
          buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(key('scm-group-git.stageAllUntracked'));
      await tester.pumpAndSettle();
      expect(calls, [
        'git.stage wc',
        'git.stage sa,wa,wb',
        'git.stage sa,wa,wb',
        'git.unstage sa,wa,wb',
        'git.stageAllUntracked null'
      ]);
      expect(key('scm-inline-git.stageAllTracked'), findsOneWidget);
      expect(key('scm-inline-git.unstageAll'), findsOneWidget);
    });
  }

  test(
      'automatic resolution excludes markers, deletion choices and binary data',
      () async {
    final root = Directory.systemTemp.createTempSync('alula-resolution-');
    addTearDown(() => root.deleteSync(recursive: true));
    final doc = File(p.join(root.path, 'a'));
    Future<bool> resolved(String xy) => gitConflictResolved(
        root.path, GitStatusEntry(x: xy[0], y: xy[1], path: 'a'));
    doc.writeAsStringSync('\ufeffhand edited 👩‍💻\r\n');
    expect(await resolved('UU'), isTrue);
    expect(await resolved('AA'), isTrue);
    expect(await resolved('DU'), isFalse);
    for (final marker in ['<<<<<<< HEAD', '=======', '>>>>>>> other', '\x00']) {
      doc.writeAsStringSync('before\r\n$marker\r\nafter');
      expect(await resolved('UU'), isFalse);
    }
  });

  testWidgets(
      'real indexes isolate selected sides, groups, stale paths, failures and resolved merges',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-batch-');
    String path(String name) => p.join(profile.path, name);
    final left = Directory(path('left'))..createSync();
    final right = Directory(path('right'))..createSync();
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    File file(String name, {Directory? root}) =>
        File(p.join((root ?? left).path, '$name.txt'));
    String git(List<String> args, {Directory? root, int exit = 0}) {
      final r = Process.runSync('git', ['--literal-pathspecs', ...args],
          workingDirectory: (root ?? left).path, stdoutEncoding: utf8);
      expect(r.exitCode, exit, reason: r.stderr.toString());
      return r.stdout as String;
    }

    String work(String n) => '\ufeffwork $n 👩‍💻 e\u0301\r\n';
    for (final root in [left, right]) {
      void run(List<String> args) => git(args, root: root);
      run(['init', '-q', '-b', 'main']);
      run(['config', 'core.autocrlf', 'false']);
      run(['config', 'user.name', 'Test']);
      run(['config', 'user.email', 'fixture@example.invalid']);
      run(['config', 'commit.gpgsign', 'false']);
      for (final n in ['a', 'b', 'c']) {
        file(n, root: root).writeAsStringSync('base $n\r\n');
      }
      run(['add', '.']);
      run(['commit', '-qm', 'base']);
      run(['switch', '-qc', 'other']);
      for (final n in ['a', 'b']) {
        file(n, root: root).writeAsStringSync('theirs\r\n');
      }
      run(['commit', '-qam', 'other']);
      run(['switch', '-q', 'main']);
      for (final n in ['a', 'b']) {
        file(n, root: root).writeAsStringSync('ours\r\n');
      }
      run(['commit', '-qam', 'ours']);
      file('a', root: root).writeAsStringSync('index\r\n');
      run(['add', 'a.txt']);
      for (final n in ['a', 'b', 'c', 'd']) {
        file(n, root: root).writeAsStringSync(work(n));
      }
    }
    final index = ['ls-files', '--stage', '-z'];
    final untouched = git(index, root: right);
    final head = git(['rev-parse', 'HEAD']);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
    }));
    final manifest = File(path('batch.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left.path},
          {'path': right.path}
        ]
      }));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    Future<void> until(bool Function() ready, String label) async {
      for (var i = 0; i < 360; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(label);
    }

    bool visible(String id) => key(id).evaluate().isNotEmpty;
    bool selected(String id) =>
        tester.widget<ListTile>(key('git-$id.txt')).selected;
    int version() => commands.context['git.statusVersion'] as int? ?? 0;
    Future<void> change(Future<void> Function() act, String label) async {
      final old = version();
      await act();
      await until(() => version() > old, label);
      await tester.pumpAndSettle();
    }

    Future<void> button(String name) =>
        change(() => tester.tap(key(name)), name);
    Future<void> run(String command) => change(() async {
          unawaited(commands.execute(command));
        }, command);
    Future<void> click(String row, {bool range = false}) async {
      final modifier =
          range ? LogicalKeyboardKey.shiftLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.tap(key('git-$row.txt'));
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    void check(String expected) {
      expect(git(['status', '--porcelain', '-z']).replaceAll('\u0000', '|'),
          expected);
      expect(git(index, root: right), untouched);
      expect(git(['rev-parse', 'HEAD']), head);
    }

    await until(() => visible('git-w-c.txt'), 'initial');
    final list = tester.widget<GitChangesList>(find.byType(GitChangesList));
    expect(p.equals(list.repository, left.resolveSymbolicLinksSync()), isTrue);
    final staleSelection = (
      root: right.path,
      targets: [(entry: list.entries.first, group: GitChangeGroup.workingTree)],
      preserveFocus: true,
      selected: true
    );
    await list.onIndexAction!('git.stage', staleSelection);
    check('MM a.txt| M b.txt| M c.txt|?? d.txt|');
    await click('s-a');
    await click('w-a');
    await click('w-b', range: true);
    await tester.tap(key('git-w-c.txt'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await button('scm-context-stage');
    check('MM a.txt| M b.txt|M  c.txt|?? d.txt|');
    expect(selected('s-a') && selected('w-a') && selected('w-b'), isTrue);
    await button('git-action-w-a.txt');
    check('M  a.txt|M  b.txt|M  c.txt|?? d.txt|');
    expect(selected('s-a'), isTrue);
    expect(selected('s-b') || selected('s-c'), isFalse);
    await click('s-b');
    await button('git-action-s-a.txt');
    check(' M a.txt| M b.txt|M  c.txt|?? d.txt|');
    expect(selected('w-a') || selected('w-b'), isFalse);
    await run('git.stageAllTracked');
    check('M  a.txt|M  b.txt|M  c.txt|?? d.txt|');
    await run('git.stageAllUntracked');
    check('M  a.txt|M  b.txt|M  c.txt|A  d.txt|');
    await button('scm-inline-git.unstageAll');
    check(' M a.txt| M b.txt| M c.txt|?? d.txt|');
    await button('scm-inline-git.stageAll');
    check('M  a.txt|M  b.txt|M  c.txt|A  d.txt|');
    for (final name in ['a', 'b', 'c', 'd']) {
      expect(file(name).readAsBytesSync(), utf8.encode(work(name)));
      final blob = Process.runSync('git', ['show', ':$name.txt'],
          workingDirectory: left.path, stdoutEncoding: null);
      expect(blob.exitCode, 0);
      expect(blob.stdout, utf8.encode(work(name)));
    }
    await run('git.unstageAll');
    await click('w-a');
    await click('w-b');
    await tester.tap(key('git-w-a.txt'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    file('b').deleteSync();
    await button('scm-context-stage');
    check('M  a.txt| D b.txt| M c.txt|?? d.txt|');
    expect(key('git-batch-retry-b.txt'), findsOneWidget);
    expect(selected('w-b'), isTrue);
    expect(selected('s-a'), isFalse);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('关闭')));
    await tester.pumpAndSettle();
    file('b').writeAsStringSync(work('b'));
    await run('git.refresh');
    final lock = File(p.join(left.path, '.git', 'index.lock'))
      ..writeAsStringSync('held');
    await run('git.stageAllTracked');
    expect(key('git-batch-retry-c.txt'), findsOneWidget);
    expect(lock.readAsStringSync(), 'held');
    lock.deleteSync();
    await button('git-batch-retry-c.txt');
    check('M  a.txt| M b.txt|M  c.txt|?? d.txt|');
    git(['restore', '--staged', '--worktree', '--', 'a.txt', 'b.txt', 'c.txt']);
    git(['merge', '--no-edit', 'other'], exit: 1);
    file('a').writeAsStringSync('resolved a\r\n');
    final markers = file('b').readAsBytesSync();
    await run('git.refresh');
    await button('scm-inline-git.stageAllMerge');
    check('M  a.txt|UU b.txt|?? d.txt|');
    expect(file('b').readAsBytesSync(), markers);
    expect(key('git-batch-retry-b.txt'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('关闭')));
    await tester.pumpAndSettle();
    file('b').writeAsStringSync('resolved b\r\n');
    await run('git.stageAllMerge');
    check('M  a.txt|M  b.txt|?? d.txt|');
    expect(git(['ls-files', '-u']), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
