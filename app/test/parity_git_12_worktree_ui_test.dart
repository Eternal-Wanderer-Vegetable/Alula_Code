import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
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
  late Directory profile, root;
  late File tracked, loose;
  late String mainHead, desktopHead, index, status;
  const branch = 'feature/desktop', name = 'sample.txt';
  const mainText = 'main\n', desktopText = 'desktop 👩‍💻\n';
  const disk = '未暂存\n', dirty = '未保存 😀';
  String path(String name) => p.join(profile.path, name);
  Finder key(String id) => find.byKey(ValueKey(id));
  final editor = key('rust-bounded-text-input');
  final destination = key('git-worktree-path');
  final create = key('git-worktree-create');

  String git(List<String> args, {String? at}) {
    final result = Process.runSync('git', args,
        workingDirectory: at ?? root.path, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String worktrees() => git(['worktree', 'list', '--porcelain', '-z']);
  String refs() => git(['for-each-ref', '--format=%(refname) %(objectname)']);
  void checkSource() {
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(git(['rev-parse', 'HEAD']), mainHead);
    expect(git(['ls-files', '--stage']), index);
    expect(git(['status', '--porcelain']), status);
    expect(tracked.readAsStringSync(), disk);
    expect(loose.readAsStringSync(), 'untracked\n');
    expect(commands.context['scmActiveRepositoryBranchName'], 'main');
    final document = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;
    expect(document.isDirty, isTrue);
    expect(document.resync().content, dirty);
    expect(tester.widget<TextField>(editor).controller!.text, dirty);
  }

  void checkLinked(String target, String branch, String head, String text) {
    expect(File(p.join(target, '.git')).existsSync(), isTrue);
    expect(worktrees().split('\x00'), contains('branch refs/heads/$branch'));
    expect(git(['symbolic-ref', 'HEAD'], at: target), 'refs/heads/$branch');
    expect(git(['rev-parse', 'HEAD'], at: target), head);
    expect(git(['status', '--porcelain'], at: target), isEmpty);
    expect(File(p.join(target, name)).readAsStringSync(), text);
    expect(File(p.join(target, 'loose.txt')).existsSync(), isFalse);
    checkSource();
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

  Future<void> run(String id, Future<void> Function() interact,
      {String? repository}) async {
    var done = false;
    final action = commands.execute(id, arguments: repository).whenComplete(() {
      done = true;
    });
    await interact();
    await wait(() => done, id);
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 400));
    await wait(() => commands.context['gitRepositoryAvailable'] == true,
        'repository refresh after $id');
    expect(destination, findsNothing);
    expect(key('quick-input'), findsNothing);
  }

  Future<void> open(WidgetTester owner) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-worktree-ui-');
    profile = Directory(temp.resolveSymbolicLinksSync());
    root = Directory(path('repo'))..createSync();
    notices = NotificationCenter()..setDoNotDisturb(true);
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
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
    tracked = File(p.join(root.path, name))..writeAsStringSync(mainText);
    git(['add', '--', name]);
    git(['commit', '-qm', 'main']);
    mainHead = git(['rev-parse', 'HEAD']);
    git(['checkout', '-qb', branch]);
    tracked.writeAsStringSync(desktopText);
    git(['commit', '-qam', 'desktop']);
    desktopHead = git(['rev-parse', 'HEAD']);
    git(['checkout', '-q', 'main']);
    tracked.writeAsStringSync('staged\n');
    git(['add', '--', name]);
    tracked.writeAsStringSync(disk);
    loose = File(p.join(root.path, 'loose.txt'))
      ..writeAsStringSync('untracked\n');
    index = git(['ls-files', '--stage']);
    status = git(['status', '--porcelain']);
    expect(const LineSplitter().convert(status), ['MM $name', '?? loose.txt']);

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
              {'id': 10, 'path': tracked.path}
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
            notifications: notices,
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    await until(editor);
    await commands.execute('workbench.view.scm');
    await until(key('git-w-$name'));
    await until(key('git-s-$name'));
    await tester.enterText(editor, dirty);
    await tester.pump(const Duration(milliseconds: 500));
    checkSource();
  }

  testWidgets(
      'existing branch suggests a sibling path, cancels cleanly and creates without switching editors',
      (owner) async {
    await open(owner);
    final before = worktrees(), original = refs();
    final target = p.join(path('repo.worktrees'), 'feature-desktop');
    Future<void> choose(Finder button) async {
      await tap(key('qi-$branch'));
      await until(destination);
      final value = tester.widget<TextField>(destination).controller!.text;
      expect(p.equals(value, target), isTrue, reason: value);
      await tap(button);
    }

    await run('git.createWorktree', () => choose(key('git-worktree-cancel')));
    expect(worktrees(), before);
    expect(refs(), original);
    expect(Directory(target).existsSync(), isFalse);
    checkSource();

    await run('git.createWorktree', () => choose(create));
    expect(refs(), original);
    checkLinked(target, branch, desktopHead, desktopText);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
      'repository command creates a branch from committed HEAD at a custom path and preserves local edits',
      (owner) async {
    await open(owner);
    const next = 'topic/new';
    final target = path('新建 工作树');
    await run('git.repositories.createWorktree', () async {
      await tap(key('qi-创建新分支…'));
      final input = key('git-branch-name');
      await until(input);
      expect(find.text('为工作树创建新分支'), findsOneWidget);
      expect(find.text('下一步'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(input, next);
      await tap(key('git-branch-create'));
      await until(destination);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(destination, target);
      await tap(create);
    }, repository: root.path);
    expect(git(['rev-parse', 'refs/heads/$next']), mainHead);
    checkLinked(target, next, mainHead, mainText);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
