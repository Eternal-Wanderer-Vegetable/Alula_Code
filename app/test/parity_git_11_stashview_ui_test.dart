import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/bulk_edit_multidiff_preview.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_multi_diff_view.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  testWidgets(
      'stash picker and repository list keep the chosen snapshot read-only when another stash takes its number',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-stash-view-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    final root = Directory(path('repo'))..createSync();
    final notices = NotificationCenter()..setDoNotDisturb(true);
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });

    String git(List<String> args) {
      final result = Process.runSync('git', args,
          workingDirectory: root.path, stdoutEncoding: utf8);
      expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
      return (result.stdout as String).trimRight();
    }

    const name = 'sample.txt';
    const base = 'before\r\n', saved = '储藏 👩‍💻\r\n', dirty = '未保存 😀';
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    final file = File(p.join(root.path, name))..writeAsStringSync(base);
    git(['add', '--', name]);
    git(['commit', '-qm', 'base']);
    file.writeAsStringSync(saved);
    git(['stash', 'push', '-qm', 'abc']);
    final chosen = git(['rev-parse', 'refs/stash']);
    // Prepare an object now so later insertion changes only the stash list.
    file.writeAsStringSync('external\r\n');
    final external = git(['stash', 'create', 'abc']);
    git(['restore', '--worktree', '--', name]);
    expect(external, isNot(chosen));
    final index = git(['ls-files', '--stage']);

    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
    }));
    final session = SessionStore(path: path('session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': root.path,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': file.path}
            ]
          }
        ]
      });
    late CommandService commands;
    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> wait(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 90));
      }
      fail('timeout $label. ${notices.items.map((n) => n.message)}');
    }

    Future<void> until(Finder finder) => wait(
        () => finder.evaluate().isNotEmpty,
        finder.describeMatch(Plurality.one));
    Future<void> tap(Finder finder) async {
      await until(finder);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    final picker = key('quick-input'), row = key('git-stash-row-0');
    final side = key('git-multi-side-$name');
    Future<void> open(String command, Future<void> Function() select) async {
      var done = false;
      final action = commands.execute(command).whenComplete(() {
        done = true;
      });
      await select();
      await wait(() => done, command);
      expect(await action, CommandExecutionStatus.executed);
      await until(side);
      expect(picker, findsNothing);
      expect(row, findsNothing);
      final input =
          tester.widget<GitMultiDiffView>(find.byType(GitMultiDiffView)).input;
      expect(input.head, chosen);
      expect(input.id, 'stash-$chosen');
      expect(input.files.single.path, name);
      expect(key('git-multi-index-$name'), findsNothing);
      final diff =
          tester.widget<MultiDiffRows>(find.byType(MultiDiffRows)).diff;
      expect(diff.originalText, base);
      expect(diff.modifiedText, saved);
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            notifications: notices,
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    final editor = key('rust-bounded-text-input');
    await until(editor);
    await commands.execute('workbench.view.scm');
    await until(key('commit-input'));
    await tester.enterText(editor, dirty);
    await tester.pump(const Duration(milliseconds: 500));
    final document = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;
    expect(document.resync().content, dirty);

    await open('git.stashView', () async {
      await until(picker);
      await tap(key('qi-#0: abc'));
    });
    expect(
        tester
            .widget<GitMultiDiffView>(find.byType(GitMultiDiffView))
            .input
            .title,
        'Git Stash #0: abc');
    await tap(side);
    await until(key('git-multi-read-preview'));
    expect(key('git-multi-edit-modified-editor'), findsNothing);
    await tap(key('git-multi-read-close'));
    await tap(key('git-multi-close'));
    expect(key('git-multi'), findsNothing);
    expect(document.resync().content, dirty);

    await open('git.repositories.stashView', () async {
      await until(row);
      await tap(key('git-stash-copy-name-0'));
      await wait(() => copied.isNotEmpty, 'copy stash name');
      expect(row, findsOneWidget);
      await tap(key('git-stash-copy-branch-0'));
      await wait(() => copied.length >= 2, 'copy branch');
      expect(copied, ['abc', 'main']);
      expect(row, findsOneWidget);
      expect(key('git-multi'), findsNothing);
      git(['stash', 'store', '-m', 'On main: abc', external]);
      expect(git(['rev-parse', 'stash@{1}']), chosen);
      await tap(row);
    });
    expect(
        tester
            .widget<GitMultiDiffView>(find.byType(GitMultiDiffView))
            .input
            .title,
        'Git Stash #1: abc');
    await tap(key('git-multi-close'));
    expect(key('git-multi'), findsNothing);
    expect(document.isDirty, isTrue);
    expect(document.resync().content, dirty);
    expect(tester.widget<TextField>(editor).controller!.text, dirty);
    expect(file.readAsStringSync(), base);
    expect(git(['ls-files', '--stage']), index);
    expect(git(['status', '--porcelain']), isEmpty);
    expect(git(['stash', 'list', '--format=%H']).split(RegExp(r'\r?\n')),
        [external, chosen]);

    // Remove both rows while the browser is open, then restore one.
    // The empty state must still offer refresh and allow closing.
    final browse = commands.execute('git.repositories.stashView');
    await until(row);
    git(['stash', 'drop', 'stash@{0}']);
    git(['stash', 'drop', 'stash@{0}']);
    await tap(key('git-stash-refresh'));
    await until(find.text('此仓库没有储藏。'));
    expect(row, findsNothing);
    git(['stash', 'store', '-m', 'On main: abc', chosen]);
    await tap(key('git-stash-refresh'));
    await until(row);
    await tap(find.descendant(
        of: key('git-stash-browser'), matching: find.text('关闭')));
    expect(await browse, CommandExecutionStatus.executed);
    expect(key('git-multi'), findsNothing);
    expect(document.resync().content, dirty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
