import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/recent_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late SessionStore session;
  late Directory root;
  late File source;
  late String desktop, tip, index;
  late List<String> copied;
  late List<RecentHistoryEntry> launched;
  const branch = 'feature/desktop', name = 'sample.txt';
  const disk = '工作区版本\n', dirty = '未保存 👩‍💻';
  Finder key(String id) => find.byKey(ValueKey(id));
  Finder row() => key('git-worktree-$desktop');
  final editor = key('rust-bounded-text-input');
  RustTextInputField field() =>
      tester.widget<RustTextInputField>(find.byType(RustTextInputField).first);

  String git(List<String> args, {String? at}) {
    final result = Process.runSync('git', args,
        workingDirectory: at ?? root.path, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  Future<void> wait(bool Function() done, String label) async {
    for (var i = 0; i < 500; i++) {
      if (done()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail('timeout $label. ${notices.items.map((n) => n.message)}');
  }

  Future<void> until(Finder f) =>
      wait(() => f.evaluate().isNotEmpty, f.describeMatch(Plurality.one));
  Future<void> tap(Finder f) async {
    await until(f);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> run(String id,
      {String? path, Future<void> Function()? interact}) async {
    var done = false;
    final action = commands.execute(id, arguments: path).whenComplete(() {
      done = true;
    });
    await interact?.call();
    await wait(() => done, id);
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 600));
    expect(key('git-worktree-list'), findsNothing);
  }

  Future<void> browse(Future<void> Function() choose) =>
      run('git.repositories.worktrees', interact: () async {
        await until(row());
        await choose();
      });

  void checkSource() {
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(git(['ls-files', '--stage']), index);
    expect(git(['status', '--porcelain']), ' M $name');
    expect(source.readAsStringSync(), disk);
  }

  Future<void> open(WidgetTester owner) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-openwork-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    root = Directory(path('repo'))..createSync();
    desktop = path('desktop 中文');
    notices = NotificationCenter()..setDoNotDisturb(true);
    copied = [];
    launched = [];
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

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    source = File(p.join(root.path, name))..writeAsStringSync('main\n');
    git(['add', '--', name]);
    git(['commit', '-qm', 'main']);
    git(['worktree', 'add', '-q', '-b', branch, desktop, 'main']);
    File(p.join(desktop, name)).writeAsStringSync('desktop 😀\n');
    git(['commit', '-qam', 'desktop'], at: desktop);
    tip = git(['rev-parse', 'HEAD'], at: desktop);
    expect(tip, isNot(git(['rev-parse', 'HEAD'])));
    source.writeAsStringSync(disk);
    index = git(['ls-files', '--stage']);

    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.detectWorktrees': true,
      'git.detectWorktreesLimit': 2,
    }));
    session = SessionStore(path: path('session.json'))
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
              {'id': 10, 'path': source.path}
            ]
          }
        ]
      });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            workspaceWindowLauncher: (entry, {additionalFiles}) async =>
                launched.add(entry),
            notifications: notices,
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    await until(editor);
    await commands.execute('workbench.view.scm');
    await until(key('git-w-$name'));
    expect(field().inputWindow.document.resync().content, disk);
  }

  testWidgets(
      'worktree menus copy the linked identity and reject an old path reused by an ordinary folder',
      (owner) async {
    await open(owner);
    for (final label in ['复制路径', '复制分支名称', '复制提交哈希']) {
      await browse(() async {
        expect(
            find.descendant(of: row(), matching: find.textContaining(branch)),
            findsOneWidget);
        await tap(key('git-worktree-copy-$desktop'));
        await tap(find.text(label));
      });
    }
    expect(copied, [desktop, branch, tip]);
    expect(launched, isEmpty);

    // Keep the path present, but invalidate the row captured by the dialog.
    await browse(() async {
      git(['worktree', 'remove', desktop]);
      Directory(desktop).createSync();
      await tap(key('git-worktree-new-$desktop'));
    });
    for (final action in [
      'worktreeCopyPath',
      'worktreeCopyBranchName',
      'worktreeCopyCommitHash',
      'openWorktreeInNewWindow',
      'openWorktree'
    ]) {
      await run('git.repositories.$action', path: desktop);
    }
    expect(copied, [desktop, branch, tip]);
    expect(launched, isEmpty);
    expect(session.tryLoad()?['workspace'], root.path);
    expect(field().inputWindow.document.resync().content, disk);
    checkSource();
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
      'new window preserves edits, cancelling reuse restores focus and confirming switches to the linked folder',
      (owner) async {
    await open(owner);
    await tester.enterText(editor, dirty);
    await tester.pump(const Duration(milliseconds: 500));
    final focus = field().focusNode!;
    expect(focus.hasFocus, isTrue);
    await browse(() => tap(key('git-worktree-new-$desktop')));
    expect(launched.single.kind, RecentHistoryKind.workspace);
    expect(launched.single.path, desktop);
    expect(session.tryLoad()?['workspace'], root.path);
    expect(field().inputWindow.document.resync().content, dirty);

    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await browse(() async {
      await tap(row());
      await until(key('editor-close-dirty-dialog'));
      await tap(key('editor-close-cancel'));
    });
    expect(session.tryLoad()?['workspace'], root.path);
    expect(field().inputWindow.document.isDirty, isTrue);
    expect(field().inputWindow.document.resync().content, dirty);
    expect(field().focusNode, same(focus));
    expect(focus.hasFocus, isTrue);
    checkSource();

    await browse(() async {
      await tap(row());
      await until(key('editor-close-dirty-dialog'));
      await tap(key('editor-close-discard'));
    });
    await wait(() => session.tryLoad()?['workspace'] == desktop,
        'linked workspace session');
    expect(launched, hasLength(1));
    expect(editor, findsNothing);
    expect(git(['rev-parse', 'HEAD'], at: desktop), tip);
    expect(git(['status', '--porcelain'], at: desktop), isEmpty);
    checkSource();
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
      'the SCM overflow menu returns focus to the dirty editor on cancel',
      (owner) async {
    await open(owner);
    await tester.enterText(editor, dirty);
    await tester.pump(const Duration(milliseconds: 500));
    final focus = field().focusNode!;
    expect(focus.hasFocus, isTrue);
    await tester.tap(key('git-change-view'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tap(find.text('浏览工作树…'));
    await tap(row());
    await tap(key('editor-close-cancel'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(field().inputWindow.document.resync().content, dirty);
    expect(field().focusNode, same(focus));
    expect(focus.hasFocus, isTrue,
        reason: FocusManager.instance.primaryFocus.toString());
    checkSource();
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
      'discard keeps the dirty editor when the worktree is replaced during the close prompt',
      (owner) async {
    await open(owner);
    await tester.enterText(editor, dirty);
    await tester.pump(const Duration(milliseconds: 500));
    final focus = field().focusNode!;
    final document = field().inputWindow.document;
    expect(focus.hasFocus, isTrue);
    expect(document.isDirty, isTrue);
    await run('git.repositories.openWorktree', path: desktop,
        interact: () async {
      await until(key('editor-close-dirty-dialog'));
      git(['worktree', 'remove', desktop]);
      Directory(desktop).createSync();
      await tap(key('editor-close-discard'));
    });
    expect(key('editor-close-dirty-dialog'), findsNothing);
    expect(launched, isEmpty);
    expect(session.tryLoad()?['workspace'], root.path);
    expect(field().inputWindow.document, same(document));
    expect(document.isDirty, isTrue);
    expect(document.resync().content, dirty);
    expect(field().focusNode, same(focus));
    expect(focus.hasFocus, isTrue);
    checkSource();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
