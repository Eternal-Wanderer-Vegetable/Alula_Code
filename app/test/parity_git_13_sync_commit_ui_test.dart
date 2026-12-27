import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/git/git_output_panel.dart';
import 'package:alula_app/git/git_post_commit.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  test('remembered plain and push choices are scoped to profile and repository',
      () {
    final temp = Directory.systemTemp.createTempSync('alula-post-commit-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final path = p.join(temp.path, 'settings.json');
    final roots = [p.join(temp.path, '甲'), p.join(temp.path, '乙')];
    GitPostCommitMemory()
      ..configure(path, roots, (_) => true)
      ..remember(roots.first, GitPostCommit.none)
      ..remember(roots.last, GitPostCommit.push);
    final memory = GitPostCommitMemory()..configure(path, roots, (_) => true);
    expect(memory.read(roots.first), GitPostCommit.none);
    expect(memory.read(roots.last), GitPostCommit.push);
    memory.configure(
        p.join(temp.path, 'other', 'settings.json'), roots, (_) => true);
    expect(memory.read(roots.last), isNull);
    memory.configure(path, roots, (root) => root == roots.first);
    memory.configure(path, roots, (_) => true);
    expect(memory.read(roots.last), isNull);
    expect(memory.read(roots.first), GitPostCommit.none);
  });

  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, remote, base;
  Finder key(String id) => find.byKey(ValueKey(id));
  String detail() =>
      tester.widget<AlulaStatusBar>(find.byType(AlulaStatusBar)).detail;
  String draft() =>
      tester.widget<TextField>(key('commit-input')).controller!.text;
  Iterable<String> writes() => tester
      .widget<GitProgress>(find.byType(GitProgress).first)
      .output
      .rows
      .map((r) => r.command)
      .where(const {'commit', 'pull', 'push'}.contains);

  String git(List<String> args, {String? cwd}) {
    final result = Process.runSync('git', args,
        workingDirectory: cwd ?? root,
        stdoutEncoding: utf8,
        environment: {
          'GIT_CONFIG_NOSYSTEM': '1',
          'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
          'GIT_ALLOW_PROTOCOL': 'file',
          'GIT_TERMINAL_PROMPT': '0',
        });
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String head([String? cwd]) => git(['rev-parse', 'HEAD'], cwd: cwd);

  Future<void> waitFor(bool Function() ready, String reason) async {
    for (var i = 0; i < 450; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail('$reason ${detail()} ${notices.items.map((n) => n.message)}');
  }

  Future<void> pump(Future<CommandExecutionStatus> pending) async {
    CommandExecutionStatus? status;
    final done = pending.then((value) => status = value);
    await waitFor(() => status != null, 'command');
    expect(await done, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> choose(Finder target) async {
    await waitFor(() => target.evaluate().isNotEmpty, 'button');
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> stage(String message) async {
    File(p.join(root, 'tracked')).writeAsStringSync('$message\n');
    git(['add', '--', 'tracked']);
    await pump(commands.execute('git.refresh'));
    await waitFor(
        () =>
            commands.isEnabled('git.commitStaged') &&
            key('commit-button').evaluate().isNotEmpty,
        'staged change');
    await tester.enterText(key('commit-input'), message);
    await tester.pump();
  }

  Future<void> open(WidgetTester owner,
      {required String after,
      bool remember = false,
      bool confirm = true}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1150);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-commit-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    root = (Directory(path('working'))..createSync()).path;
    remote = path('上游 😀.git');
    notices = NotificationCenter()..setDoNotDisturb(true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    git(['commit', '--allow-empty', '-qm', 'base']);
    base = head();
    git(['clone', '-q', '--bare', '--no-hardlinks', root, remote]);
    git(['remote', 'add', 'origin', remote]);
    git(['update-ref', 'refs/remotes/origin/main', base]);
    git(['branch', '--set-upstream-to=origin/main', 'main']);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      'git.postCommitCommand': after,
      'git.rememberPostCommitCommand': remember,
      'git.confirmSync': confirm,
      'files.autoSave': 'off',
    }));
    File(path('git-autofetch-informed')).createSync();
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root,
      autoLsp: false,
      notifications: notices,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await pump(commands.execute('workbench.view.scm'));
    await waitFor(
        () =>
            commands.context['git.head'] == base &&
            commands.context['git.statusPending'] != true &&
            key('commit-input').evaluate().isNotEmpty,
        'SCM');
    await stage('首次提交 😀');
  }

  testWidgets(
      'menu push overrides sync, commands reuse it and plain suppresses it',
      (owner) async {
    await open(owner, after: 'sync', remember: true);
    expect(
        tester
            .widget<GitActionButton>(find.byType(GitActionButton))
            .actions
            .title,
        '提交并同步');
    await choose(key('git-commit-menu'));
    await choose(key('git-commit-push'));
    await waitFor(() => detail().contains('本地提交已完成。已推送'), 'push');
    expect(head(remote), head());
    expect(writes(), ['commit', 'push']);

    await stage('沿用推送');
    expect(
        tester
            .widget<GitActionButton>(find.byType(GitActionButton))
            .actions
            .title,
        '提交并推送');
    await pump(commands.execute('git.commit'));
    final sent = head();
    expect(head(remote), sent);
    expect(writes(), ['commit', 'push', 'commit', 'push']);

    await stage('只在本地提交');
    await choose(key('git-commit-menu'));
    await choose(find.widgetWithText(PopupMenuItem<String>, '提交'));
    await waitFor(() => detail() == '更改已提交' && draft().isEmpty, 'local commit');
    expect(head(), isNot(sent));
    expect(head(remote), sent);
    expect(
        tester
            .widget<GitActionButton>(find.byType(GitActionButton))
            .actions
            .postCommitChoice,
        GitPostCommit.none);
    expect(writes(), ['commit', 'push', 'commit', 'push', 'commit']);
  });

  testWidgets(
      'cancel after commit keeps the local commit and does not remember sync',
      (owner) async {
    await open(owner, after: 'push');
    await choose(key('git-commit-menu'));
    await choose(key('git-commit-sync'));
    await choose(key('git-sync-cancel'));
    await waitFor(() => detail().contains('本地提交已完成。同步已取消'), 'cancel sync');
    expect(head(), isNot(base));
    expect(head(remote), base);
    expect(draft(), isEmpty);
    expect(writes(), ['commit']);
    await stage('继续使用设置值');
    expect(
        tester
            .widget<GitActionButton>(find.byType(GitActionButton))
            .actions
            .title,
        '提交并推送');
  });

  testWidgets('configured primary commits, pulls and pushes once',
      (owner) async {
    await open(owner, after: 'sync', confirm: false);
    await choose(key('commit-button'));
    await waitFor(() => detail().contains('本地提交已完成。已与 origin/main 同步'), 'sync');
    expect(head(), isNot(base));
    expect(head(remote), head());
    expect(draft(), isEmpty);
    expect(writes(), ['commit', 'pull', 'push']);
  });

  testWidgets(
      'failed local commit does not push, rejected push does not retry the commit',
      (owner) async {
    await open(owner, after: 'push');
    final lock = File(p.join(root, '.git', 'index.lock'))..createSync();
    await pump(commands.execute('git.commitStaged'));
    expect(head(), base);
    expect(draft(), '首次提交 😀');
    expect(writes(), isNot(contains('push')));
    lock.deleteSync();
    final competing =
        git(['commit-tree', '$base^{tree}', '-p', base, '-m', 'remote']);
    git(['push', '-q', remote, '$competing:refs/heads/main']);
    await pump(commands.execute('git.commitStaged'));
    expect(git(['rev-parse', 'HEAD^']), base);
    expect(head(remote), competing);
    expect(draft(), isEmpty);
    expect(writes().where((cmd) => cmd == 'push'), hasLength(1));
    expect(notices.items.any((n) => n.message.contains('本地提交已完成。')), isTrue);
  });
}
