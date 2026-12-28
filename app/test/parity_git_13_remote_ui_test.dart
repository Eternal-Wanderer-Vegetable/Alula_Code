import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/git/git_output_panel.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const _marker = 'ui-marker-692';
const _sensitive = 'https://sample:$_marker@example.invalid/repo';

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, other, first, second;

  Finder key<T>(T id) => find.byKey(ValueKey<T>(id));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  File config(String path) => File(p.join(path, '.git', 'config'));
  String git(List<String> args, {String? cwd}) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Test',
          '-c',
          'user.email=test@example.invalid',
          '-c',
          'commit.gpgsign=false',
          ...args,
        ],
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

  Future<void> wait(bool Function() ready, String label) async {
    for (var i = 0; i < 450; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail('Timed out waiting for $label');
  }

  Future<void> finish(Future<CommandExecutionStatus> pending) async {
    CommandExecutionStatus? status;
    final done = pending.then((value) => status = value);
    await wait(() => status != null, 'command completion');
    expect(await done, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 450));
  }

  Future<void> tap(Finder finder, {int buttons = kPrimaryButton}) async {
    await wait(() => finder.evaluate().isNotEmpty,
        finder.describeMatch(Plurality.one));
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(finder, kind: PointerDeviceKind.mouse, buttons: buttons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
  }

  Future<void> type(String id, String text) async {
    await wait(() => visible(id), id);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(key(id), text);
    await tester.pump();
  }

  Future<void> enterUrl(String value) async {
    await type('git-remote-url', value);
    await tap(key('git-remote-next'));
    await wait(() => visible('git-remote-name'), 'empty name field');
    expect(tester.widget<TextField>(key('git-remote-name')).controller!.text,
        isEmpty);
    expect(
        tester.widget<FilledButton>(key('git-remote-add')).onPressed, isNull);
  }

  Future<void> open(WidgetTester owner,
      {bool multiple = false, bool masked = false}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final scratch = Directory.systemTemp.createTempSync('alula-remotes-ui-');
    final profile = Directory(scratch.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    root = (Directory(path('work'))..createSync()).path;
    other = path('z-side');
    first = path('远端 😀.git');
    second = path('second.git');
    notices = NotificationCenter()..setDoNotDisturb(true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(scratch, tester: tester);
    });
    git(['init', '-q', '-b', 'main']);
    git(['commit', '--allow-empty', '-qm', 'one']);
    git(['clone', '-q', '--bare', '--no-hardlinks', root, first]);
    var folder = root;
    if (multiple) {
      Directory(other).createSync();
      git(['init', '-q', '-b', 'side'], cwd: other);
      git(['commit', '--allow-empty', '-qm', 'side'], cwd: other);
      folder = path('both.code-workspace');
      File(folder).writeAsStringSync(jsonEncode({
        'folders': [
          {'path': root},
          {'path': other}
        ],
      }));
    } else if (masked) {
      git(['remote', 'add', 'same-name', first]);
      // Seed a synthetic URL directly in this isolated config. Never fetch it.
      config(root).writeAsStringSync('[remote "masked"]\n\turl = $_sensitive\n',
          mode: FileMode.append);
    } else {
      git(['commit', '--allow-empty', '-qm', 'two']);
      git(['clone', '-q', '--bare', '--no-hardlinks', root, second]);
      // The first remote will be one commit behind the local branch.
      git(['config', 'branch.main.remote', 'origin']);
      git(['config', 'branch.main.merge', 'refs/heads/main']);
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      'git.checkoutType': ['remote'],
      'scm.repositories.selectionMode': 'multiple',
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: folder,
      autoLsp: false,
      notifications: notices,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (value) => commands = value,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await finish(commands.execute(
        multiple ? 'workbench.scm.repositories.focus' : 'workbench.view.scm'));
    await wait(
        () =>
            commands.context['gitOpenRepositoryCount'] == (multiple ? 2 : 1) &&
            commands.context['scmActiveRepositoryBranchName'] == 'main' &&
            commands.context['git.statusPending'] != true &&
            commands.isEnabled('git.addRemote') &&
            visible('git-status-branch'),
        'SCM readiness');
  }

  Future<void> checkBranches({required bool origin}) async {
    final picking = commands.execute('git.checkout');
    await wait(() => visible('qi-mirror-two/main'), 'remote branches');
    expect(key('qi-origin/main'), origin ? findsOneWidget : findsNothing);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await finish(picking);
  }

  testWidgets('the built-in publisher can be cancelled before reading accounts',
      (owner) async {
    await open(owner);
    final head = git(['rev-parse', 'HEAD']);
    await tap(key('git-status-sync'));
    await wait(() => find.text('读取 GitHub CLI 账户').evaluate().isNotEmpty,
        'GitHub destination');
    await tap(find.text('取消').last);
    await wait(
        () =>
            find.text('选择 GitHub 账户').evaluate().isEmpty &&
            commands.context['git.statusPending'] != true,
        'publisher closed');
    expect(git(['remote']), isEmpty);
    expect(git(['rev-parse', 'HEAD']), head);
  });

  testWidgets(
      'add fetches two bare remotes and remove refreshes references and the upstream',
      (owner) async {
    await open(owner);
    final head = git(['rev-parse', 'HEAD']);
    String hint() => tester.widget<Tooltip>(key('git-status-sync')).message!;
    GitActions actions() =>
        tester.widget<GitStatusItems>(find.byType(GitStatusItems)).actions;
    expect(actions().status.tracking.hasRemotes, isFalse);
    expect(visible('git-status-sync'), isTrue);
    expect(hint(), contains('发布到 GitHub'));
    final add = commands.execute('git.addRemote');
    await enterUrl('  $first  ');
    await type('git-remote-name', 'origin');
    await tap(key('git-remote-add'));
    await finish(add);
    await wait(
        () => visible('git-status-sync') && hint().contains('origin/main'),
        'upstream hint');
    expect(actions().status.tracking.ahead, 1);
    expect(git(['config', 'remote.origin.url']), first);
    expect(git(['rev-parse', 'refs/remotes/origin/main']),
        git(['rev-parse', 'HEAD^']));
    final mirror = commands.execute('git.addRemote', arguments: root);
    await enterUrl(second);
    await type('git-remote-name', ' mirror two ');
    expect(
        tester.widget<TextField>(key('git-remote-name')).decoration!.helperText,
        contains('mirror-two'));
    await tap(key('git-remote-add'));
    await finish(mirror);
    await checkBranches(origin: true);
    String otherConfig() =>
        git(['config', '--get-regexp', r'^remote\.mirror-two\.']);
    final saved = otherConfig();
    final remove = commands.execute('git.removeRemote');
    await type('git-remote-search', 'ORIGIN');
    expect(key('git-remote-mirror-two'), findsNothing);
    expect(
        find.descendant(
            of: key('git-remote-origin'), matching: find.text(first)),
        findsOneWidget);
    await tap(key('git-remote-origin'));
    await finish(remove);
    await wait(() => visible('git-status-sync') && hint().contains('发布分支'),
        'removed upstream');
    expect(actions().status.tracking.upstream, isNull);
    expect(actions().status.tracking.hasRemotes, isTrue);
    expect(git(['for-each-ref', '--format=%(upstream)', 'refs/heads/main']),
        isEmpty);
    expect(git(['for-each-ref', '--format=%(refname)', 'refs/remotes/origin']),
        isEmpty);
    expect(git(['rev-parse', 'refs/remotes/mirror-two/main']), head);
    expect(otherConfig(), saved);
    await checkBranches(origin: false);
    expect(git(['rev-parse', 'HEAD']), head);
  });

  testWidgets(
      'palette, SCM menu and config lock preserve canceled or invalid inputs and hide userinfo',
      (owner) async {
    await open(owner, masked: true);
    final original = config(root).readAsStringSync();
    expect(commands.byId('git.renameRemote'), isNull);
    for (final id in ['git.addRemote', 'git.removeRemote']) {
      expect(commands.byId(id)?.showInPalette, isTrue);
      expect(commands.isEnabled(id), isTrue);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    final palette = find.descendant(
        of: key('quick-input'), matching: find.byType(TextField));
    await wait(() => palette.evaluate().isNotEmpty, 'palette');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(palette, '远端');
    await tester.pump();
    expect(key('qi-Git: 移除远端…'), findsOneWidget);
    await tap(key('qi-Git: 添加远端…'));
    await type('git-remote-url', _sensitive);
    expect(
        tester.widget<FilledButton>(key('git-remote-next')).onPressed, isNull);
    await tap(find.text('取消'));
    await tap(key('git-change-view'));
    await tap(key('git-remotes-menu'));
    expect(key('git.removeRemote'), findsOneWidget);
    await tap(key('git.addRemote'));
    await enterUrl(first);
    for (final name in ['bad?', 'same-name', 'same name']) {
      await type('git-remote-name', name);
      final field = tester.widget<TextField>(key('git-remote-name'));
      expect(field.decoration!.errorText, isNotEmpty);
      expect(
          tester.widget<FilledButton>(key('git-remote-add')).onPressed, isNull);
    }
    await tap(find.text('取消'));
    final remove = commands.execute('git.removeRemote');
    await wait(() => visible('git-remote-masked'), 'masked origin');
    expect(
        find.descendant(
            of: key('git-remote-masked'), matching: find.text('[已隐藏]')),
        findsOneWidget);
    expect(find.textContaining(_marker), findsNothing);
    await tap(find.text('取消'));
    await finish(remove);
    expect(config(root).readAsStringSync() == original, isTrue);
    final add = commands.execute('git.addRemote');
    await enterUrl(first);
    await type('git-remote-name', 'locked');
    final lock = File(p.join(root, '.git', 'config.lock'))
      ..writeAsStringSync('held');
    final count = notices.items.length;
    try {
      await tap(key('git-remote-add'));
      await finish(add);
      await wait(
          () => notices.items.length > count, 'configuration lock error');
      expect(lock.readAsStringSync(), 'held');
      expect(config(root).readAsStringSync() == original, isTrue);
    } finally {
      if (lock.existsSync()) lock.deleteSync();
    }
    await finish(commands.execute('git.showOutput'));
    final panel = find.byType(GitOutputPanel);
    await wait(() => panel.evaluate().isNotEmpty, 'Git output');
    final output = tester.widget<GitOutputPanel>(panel).output;
    for (final text in [
      output.exportDiagnostics(),
      ...output.rows.map((row) => row.text),
      ...notices.items.map((item) => item.message),
      ...tester
          .widgetList<Text>(find.byType(Text))
          .map((item) => item.data ?? ''),
    ]) {
      expect(text.contains(_marker), isFalse);
    }
  });

  testWidgets(
      'root chooser and repository context menu target the inactive repository',
      (owner) async {
    await open(owner, multiple: true);
    final initial = config(root).readAsStringSync();
    final add = commands.execute('git.addRemote');
    await wait(
        () => find.text('选择 Git 仓库').evaluate().isNotEmpty, 'root chooser');
    await tap(find.descendant(
        of: find.byType(SimpleDialog), matching: find.text(other)));
    await enterUrl(first);
    await type('git-remote-name', 'side-only');
    await tap(key('git-remote-add'));
    await finish(add);
    expect(git(['rev-parse', 'refs/remotes/side-only/main'], cwd: other),
        git(['rev-parse', 'HEAD']));
    expect(commands.context['scmActiveRepositoryBranchName'], 'main');
    await tap(key(('git-repository', other)), buttons: kSecondaryButton);
    await tap(key('git-repository-remotes'));
    expect(key('git.addRemote'), findsOneWidget);
    await tap(key('git.removeRemote'));
    await wait(
        () => visible('git-remote-side-only'), 'inactive repository remote');
    await tap(find.text('取消'));
    final remove = commands.execute('git.removeRemote', arguments: other);
    await tap(key('git-remote-side-only'));
    await finish(remove);
    expect(git(['remote'], cwd: other), isEmpty);
    await finish(commands.execute('git.removeRemote', arguments: other));
    await wait(
        () => notices.items.any((item) => item.message.contains('此仓库没有远端')),
        'empty remote notice');
    expect(config(root).readAsStringSync(), initial);
    expect(commands.context['scmActiveRepositoryBranchName'], 'main');
  });
}
