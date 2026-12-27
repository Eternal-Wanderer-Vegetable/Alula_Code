import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/git/git_output_panel.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

enum _Case { graph, from, tags, rebase, autostash, checkout }

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, second, base, tip, head;
  late File settings;
  const edit = '\uFEFF本地 😀\r\n';
  const name = 'file.txt';
  Finder key<T>(T id) => find.byKey(ValueKey<T>(id));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  File file(String path) => File(p.join(root, path));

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

  String oid(String ref, {String? cwd}) => git(['rev-parse', ref], cwd: cwd);

  Future<void> wait(bool Function() ready, String label) async {
    for (var i = 0; i < 450; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail(
        'Timed out waiting for $label, ${notices.items.map((n) => n.message)}');
  }

  Future<void> finish(Future<CommandExecutionStatus> pending) async {
    CommandExecutionStatus? status;
    final done = pending.then((value) => status = value);
    await wait(() => status != null, 'command completion');
    expect(await done, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(Finder target, {int buttons = kPrimaryButton}) async {
    await wait(() => target.evaluate().isNotEmpty,
        target.describeMatch(Plurality.one));
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(target, kind: PointerDeviceKind.mouse, buttons: buttons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool ready(String expected) =>
      commands.context['git.head'] == expected &&
      commands.context['git.statusPending'] != true;

  Future<void> open(WidgetTester owner, _Case mode) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-pull-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    root = (Directory(path('working'))..createSync()).path;
    second = path('second');
    final origin = path('上游 😀.git');
    notices = NotificationCenter()..setDoNotDisturb(true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });

    git(['init', '-q', '-b', 'main']);
    for (final (key, value) in [
      ('user.name', 'Test'),
      ('user.email', 'test@example.invalid'),
      ('commit.gpgsign', 'false'),
      ('core.autocrlf', 'false'),
      ('pull.rebase', 'false'),
      ('rebase.backend', 'merge'),
    ]) {
      git(['config', key, value]);
    }
    file(name).writeAsStringSync('base\n');
    file('中文 😀.txt').writeAsStringSync('original\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    base = oid('HEAD');
    git(['checkout', '-qb', 'incoming']);
    file(name).writeAsStringSync('remote\n');
    git(['commit', '-qam', 'remote']);
    tip = oid('HEAD');
    git(['checkout', '-q', 'main']);
    git(['clone', '-q', '--bare', '--no-hardlinks', root, origin]);
    git(['update-ref', 'refs/heads/main', tip], cwd: origin);
    git(['remote', 'add', 'origin', origin]);
    git([
      'update-ref',
      'refs/remotes/origin/main',
      mode == _Case.graph ? tip : base
    ]);
    if (mode == _Case.from) {
      final mirror = path('mirror.git');
      git(['clone', '-q', '--bare', '--no-hardlinks', root, mirror]);
      git(['update-ref', 'refs/heads/topic/one', tip], cwd: mirror);
      git(['remote', 'add', 'mirror', mirror]);
      git(['update-ref', 'refs/remotes/mirror/topic/one', base]);
      git(['update-ref', 'refs/remotes/mirror/main', base]);
    } else {
      git(['branch', '--set-upstream-to=origin/main', 'main']);
    }
    if (mode == _Case.checkout) {
      git(['branch', '--track', 'review', 'origin/main']);
    }
    var folder = root;
    if (mode == _Case.tags) {
      git(['tag', 'v1', tip], cwd: origin);
      git(['tag', 'v1', base]);
      git(['clone', '-q', '--no-hardlinks', root, second]);
      git(['remote', 'set-url', 'origin', origin], cwd: second);
      folder = path('both.code-workspace');
      File(folder).writeAsStringSync(jsonEncode({
        'folders': [
          {'path': root},
          {'path': second}
        ],
      }));
    } else if (mode == _Case.rebase) {
      file(name).writeAsStringSync('local\n');
      git(['commit', '-qam', 'local']);
    } else if (mode == _Case.autostash) {
      file(name).writeAsStringSync('local\n');
    } else {
      file('中文 😀.txt').writeAsStringSync(edit);
    }
    head = oid('HEAD');
    settings = File(path('settings.json'))
      ..writeAsStringSync(jsonEncode({
        'security.workspace.trust.enabled': false,
        'git.autorefresh': false,
        'git.autofetch': false,
        'git.autoStash': mode == _Case.autostash,
        if (mode == _Case.checkout) 'git.pullBeforeCheckout': true,
        if (mode == _Case.checkout) 'git.checkoutType': ['local'],
        'files.autoSave': 'off',
      }));
    File(path('git-autofetch-informed')).createSync();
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
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await finish(commands.execute('workbench.view.scm'));
    await wait(
        () =>
            commands.context['gitOpenRepositoryCount'] ==
                (mode == _Case.tags ? 2 : 1) &&
            ready(head) &&
            commands.isEnabled('git.pull') &&
            visible('git-graph-header'),
        'SCM ready');
  }

  testWidgets(
      'pullBeforeCheckout fast-forwards an existing local branch only when selected in QuickInput',
      (owner) async {
    await open(owner, _Case.checkout);
    bool active(String branch, String commit) =>
        ready(commit) &&
        commands.context['scmActiveRepositoryBranchName'] == branch;
    await finish(commands.execute('git.checkout', arguments: 'review'));
    await wait(() => active('review', base), 'explicit checkout at saved tip');
    expect(oid('HEAD'), base);
    expect(oid('origin/main'), base);
    await finish(commands.execute('git.checkout', arguments: 'main'));
    await wait(() => active('main', base), 'return to main');

    final pending = commands.execute('git.checkout');
    await tap(key('qi-review'));
    await finish(pending);
    await wait(() => active('review', tip), 'checkout after fast-forward');
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/review');
    expect(oid('HEAD'), tip);
    expect(oid('refs/heads/main'), base);
    expect(file(name).readAsStringSync(), 'remote\n');
    expect(file('中文 😀.txt').readAsBytesSync(), utf8.encode(edit));
  });

  testWidgets(
      'pull from cancels each picker and uses a nested branch without installing an upstream',
      (owner) async {
    await open(owner, _Case.from);
    for (final (id, title) in [
      ('git.pull', '拉取'),
      ('git.pullRebase', '拉取（变基）'),
      ('git.pullFrom', '从…拉取'),
    ]) {
      expect(commands.byId(id)?.title, title);
      expect(commands.byId(id)?.showInPalette, isTrue);
    }
    expect(commands.byId('git.pullRef')?.showInPalette, isFalse);
    await tap(key('git-change-view'));
    expect(key('git-pull-menu'), findsOneWidget);
    await tap(key('git-pullpush-menu'));
    for (final id in ['git.pull', 'git.pullRebase', 'git.pullFrom']) {
      expect(key(id), findsOneWidget);
    }
    expect(key('git.pullRef'), findsNothing);
    await tap(find.text('取消'));
    final before = git(['show-ref']);
    final pending = commands.execute('git.pullFrom');
    await wait(() => visible('git-remote-mirror'), 'remote selection');
    expect(key('git-remote-origin'), findsOneWidget);
    await tap(find.text('取消'));
    await finish(pending);
    for (final cancel in [true, false]) {
      final action = commands.execute('git.pullFrom');
      await tap(key('git-remote-mirror'));
      await wait(() => visible('qi-topic/one'), 'branch selection');
      final input = find.descendant(
          of: key('quick-input'), matching: find.byType(TextField));
      expect(tester.widget<TextField>(input).decoration!.hintText,
          '选择要从 mirror 拉取的分支');
      expect(key('qi-main'), findsOneWidget);
      if (cancel) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await finish(action);
        expect(git(['show-ref']), before);
      } else {
        await tap(key('qi-topic/one'));
        await finish(action);
      }
    }
    await wait(() => ready(tip), 'selected branch pulled');
    expect(oid('HEAD'), tip);
    expect(oid('mirror/topic/one'), tip);
    expect(oid('origin/main'), base);
    expect(git(['for-each-ref', '--format=%(upstream)', 'refs/heads/main']),
        isEmpty);
    expect(file('中文 😀.txt').readAsBytesSync(), utf8.encode(edit));
  });

  testWidgets(
      'Graph pulls the current upstream, clears incoming count and preserves a dirty file',
      (owner) async {
    await open(owner, _Case.graph);
    final sidebar = tester.getRect(key('wb-region-sidebar'));
    if (sidebar.width < 320) {
      await tester.dragFrom(Offset(sidebar.right + 1, sidebar.center.dy),
          Offset(360 - sidebar.width, 0));
      await tester.pump(const Duration(milliseconds: 450));
    }
    int behind() => tester
        .widget<GitStatusItems>(find.byType(GitStatusItems))
        .actions
        .status
        .tracking
        .behind;
    final pull = key('git-graph-pull');
    final retry = find.descendant(
        of: key('git-graph-more'), matching: find.text('加载失败，重试'));
    bool enabled() =>
        pull.evaluate().isNotEmpty &&
        tester.widget<InkWell>(pull).onTap != null;
    await wait(() => enabled() || retry.evaluate().isNotEmpty, 'graph');
    if (retry.evaluate().isNotEmpty) await tap(retry);
    await wait(enabled, 'pull enabled');
    expect(behind(), 1);
    await tap(pull);
    await wait(() => ready(tip) && behind() == 0, 'updated incoming count');
    expect(oid('HEAD'), tip);
    expect(file(name).readAsStringSync(), 'remote\n');
    expect(file('中文 😀.txt').readAsBytesSync(), utf8.encode(edit));
  });

  testWidgets(
      'tag cancellation preserves HEAD and a repository pull replaces tags only in the requested root',
      (owner) async {
    await open(owner, _Case.tags);
    final pending = commands.execute('git.pull', arguments: root);
    await wait(() => visible('git-pull-replace-cancel'), 'conflicting tag');
    expect(key('git-pull-replace-once'), findsOneWidget);
    expect(key('git-pull-replace-always'), findsOneWidget);
    await tap(key('git-pull-replace-cancel'));
    await finish(pending);
    expect(oid('HEAD'), base);
    expect(oid('v1'), base);
    expect(oid('origin/main'), tip);
    expect(jsonDecode(settings.readAsStringSync())['git.replaceTagsWhenPull'],
        isNot(true));

    await finish(commands.execute('workbench.scm.repositories.focus'));
    await tap(key(('git-repository', second)), buttons: kSecondaryButton);
    await tap(key('git-repository-pull'));
    final output =
        tester.widget<GitProgress>(find.byType(GitProgress).first).output;
    final repository = output.label(second);
    await tap(key('git-pull-replace-always'));
    // The second repository is inactive. Observe its completion in the
    // workbench without spawning Dart children while Rust supervises Git.
    await wait(
        () =>
            tester.widgetList<AlulaStatusBar>(find.byType(AlulaStatusBar)).any(
                (bar) => bar.detail == '$repository · 已从 origin/main 拉取') ||
            notices.items
                .any((n) => n.severity == WorkbenchNotificationSeverity.error),
        'pull after replacing local tag');
    final reports = output.rows.where((row) => row.repository == repository);
    expect(reports.lastWhere((r) => r.command == 'pull').exitCode, 0,
        reason: reports.map((r) => r.text).join('\n'));
    expect(oid('HEAD', cwd: second), tip);
    expect(oid('v1', cwd: second), tip);
    expect(oid('HEAD'), base);
    expect(oid('v1'), base);
    expect(jsonDecode(settings.readAsStringSync())['git.replaceTagsWhenPull'],
        isTrue);
  });

  testWidgets(
      'pull with rebase exposes the conflict and abort restores the original branch',
      (owner) async {
    await open(owner, _Case.rebase);
    await finish(commands.execute('git.pullRebase'));
    await wait(
        () =>
            commands.context['gitRebaseInProgress'] == true &&
            commands.isEnabled('git.rebaseAbort') &&
            visible('git-m-$name'),
        'rebase conflict');
    expect(oid('REBASE_HEAD'), head);
    expect(git(['show', ':2:$name']), 'remote');
    expect(git(['show', ':3:$name']), 'local');
    await finish(commands.execute('git.rebaseAbort'));
    await wait(
        () => ready(head) && commands.context['gitRebaseInProgress'] != true,
        'abort');
    expect(oid('HEAD'), head);
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(git(['ls-files', '-u']), isEmpty);
    expect(file(name).readAsStringSync(), 'local\n');
  });

  testWidgets(
      'SCM pull detects unmerged entries after Git exits successfully with autostash conflicts',
      (owner) async {
    await open(owner, _Case.autostash);
    await tap(key('git-change-view'));
    await tap(key('git-pull-menu'));
    await wait(() => ready(tip) && visible('git-m-$name'),
        'stash restoration conflict');
    expect(oid('HEAD'), tip);
    expect(git(['show', 'refs/stash:$name']), 'local');
    expect(git(['show', ':2:$name']), 'remote');
    expect(git(['show', ':3:$name']), 'local');
    expect(commands.isEnabled('git.mergeAbort'), isFalse);
    expect(commands.isEnabled('git.rebaseAbort'), isFalse);
  });
}
