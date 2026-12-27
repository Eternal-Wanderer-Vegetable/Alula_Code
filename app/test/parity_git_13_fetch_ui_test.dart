import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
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
  late String root, origin, upstream, base, index;
  late String originTip, upstreamTip, topicTip;
  late File tracked, extra;

  Finder key<T>(T id) => find.byKey(ValueKey<T>(id));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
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
          '-c',
          'core.autocrlf=false',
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

  String ref(String name) =>
      git(['for-each-ref', '--format=%(objectname)', 'refs/remotes/$name']);
  void checkLocal() {
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(git(['rev-parse', 'HEAD']), base);
    expect(git(['ls-files', '--stage', '-z']), index);
    expect(tracked.readAsBytesSync(), utf8.encode('\uFEFFedited 😀\r\n'));
    expect(extra.readAsStringSync(), 'untracked');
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

  Future<void> graph(String oid) async {
    // Allow only an explicit error retry. A manual refresh would hide a
    // missing fetch-to-graph update.
    final target = key('git-graph-$oid');
    final retry = find.descendant(
        of: key('git-graph-more'), matching: find.text('加载失败，重试'));
    await wait(
        () => target.evaluate().isNotEmpty || retry.evaluate().isNotEmpty,
        'graph row');
    if (retry.evaluate().isNotEmpty) await tap(retry);
    await wait(() => target.evaluate().isNotEmpty, 'graph commit $oid');
  }

  Future<void> checkUpstream() async {
    await graph(upstreamTip);
    await wait(
        () =>
            visible('git-status-sync') &&
            tester
                    .widget<GitStatusItems>(find.byType(GitStatusItems))
                    .actions
                    .status
                    .tracking
                    .behind ==
                1,
        'incoming upstream commit');
    expect(ref('zeta/main'), upstreamTip);
    expect(tester.widget<Tooltip>(key('git-status-sync')).message,
        contains('zeta/main'));
  }

  Future<void> open(WidgetTester owner,
      {bool prune = false, bool offline = false}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final scratch = Directory.systemTemp.createTempSync('alula-fetch-ui-');
    final profile = Directory(scratch.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    root = (Directory(path('work'))..createSync()).path;
    origin = path('origin.git');
    upstream = path('远端 😀.git');
    notices = NotificationCenter()..setDoNotDisturb(true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(scratch, tester: tester);
    });

    git(['init', '-q', '-b', 'main']);
    tracked = File(p.join(root, '中文 😀.txt'))..writeAsStringSync('base\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    base = git(['rev-parse', 'HEAD']);
    for (final (name, dir) in [('origin', origin), ('zeta', upstream)]) {
      git(['clone', '-q', '--bare', '--no-hardlinks', root, dir]);
      git(['update-ref', 'refs/heads/old', base], cwd: dir);
      git(['remote', 'add', name, dir]);
    }
    git(['update-ref', 'refs/heads/topic/one', base], cwd: origin);
    git(['fetch', '-q', '--all']);
    git(['branch', '--set-upstream-to=zeta/main', 'main']);
    for (final dir in [origin, upstream]) {
      git(['update-ref', '-d', 'refs/heads/old'], cwd: dir);
    }
    String advance(String dir, String name, String message) {
      final tip = git(
          ['commit-tree', '$base^{tree}', '-p', base, '-m', message],
          cwd: dir);
      git(['update-ref', 'refs/heads/$name', tip], cwd: dir);
      return tip;
    }

    originTip = advance(origin, 'main', 'origin change');
    upstreamTip = advance(upstream, 'main', 'upstream change');
    topicTip = advance(origin, 'topic/one', 'topic change');
    git(['update-ref', 'refs/heads/new', originTip], cwd: origin);
    git(['update-ref', 'refs/heads/new', upstreamTip], cwd: upstream);
    if (offline) {
      // Keep both real bare repositories intact, but make the first remote
      // point at an existing directory which cannot serve Git objects.
      final unavailable = Directory(path('offline.git'))..createSync();
      git(['remote', 'set-url', 'origin', unavailable.path]);
    }
    tracked.writeAsStringSync('staged\n');
    git(['add', '--all']);
    index = git(['ls-files', '--stage', '-z']);
    tracked.writeAsStringSync('\uFEFFedited 😀\r\n');
    extra = File(p.join(root, 'extra'))..writeAsStringSync('untracked');
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      'git.pruneOnFetch': prune,
      'files.autoSave': 'off',
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root,
      autoLsp: false,
      notifications: notices,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (value) => commands = value,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await finish(commands.execute('workbench.view.scm'));
    await wait(
        () =>
            commands.context['git.head'] == base &&
            commands.context['git.statusPending'] != true &&
            commands.isEnabled('git.fetch') &&
            visible('git-status-sync') &&
            visible('git-graph-header'),
        'SCM ready');
    await graph(base);
    expect(key('git-graph-$upstreamTip'), findsNothing);
  }

  testWidgets(
      'SCM puts the upstream first, cancellation writes nothing, prune uses just the default',
      (owner) async {
    await open(owner);
    for (final id in ['git.fetch', 'git.fetchAll', 'git.fetchPrune']) {
      expect(commands.byId(id)?.showInPalette, isTrue);
      expect(commands.isEnabled(id), isTrue);
    }
    expect(commands.byId('git.fetchRef')?.showInPalette, isFalse);
    final before = git(['show-ref']);
    final fetchHead = File(p.join(root, '.git', 'FETCH_HEAD'));
    final saved = fetchHead.readAsBytesSync();
    await tap(key('git-change-view'));
    expect(key('git-pullpush-menu'), findsOneWidget);
    await tap(key('git-fetch-menu'));
    await wait(() => visible('git-fetch-all'), 'all remotes item');
    await tester.pump(const Duration(milliseconds: 400));
    final first = key('git-remote-zeta'), second = key('git-remote-origin');
    expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(second).dy));
    expect(tester.getTopLeft(second).dy,
        lessThan(tester.getTopLeft(key('git-fetch-all')).dy));
    expect(find.descendant(of: first, matching: find.text(upstream)),
        findsOneWidget);
    await tap(find.text('取消'));
    expect(git(['show-ref']), before);
    expect(fetchHead.readAsBytesSync(), saved);
    final fetching = commands.execute('git.fetch', arguments: root);
    await wait(() => visible('git-remote-search'), 'search');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(key('git-remote-search'), 'ZETA');
    await tester.pump();
    expect(second, findsNothing);
    await tap(first);
    await finish(fetching);
    await checkUpstream();
    expect(ref('zeta/new'), upstreamTip);
    expect(ref('zeta/old'), base);
    expect(ref('origin/main'), base);
    expect(ref('origin/new'), isEmpty);

    await tap(key('git-change-view'));
    await tap(key('git-pullpush-menu'));
    for (final id in ['git.fetch', 'git.fetchPrune', 'git.fetchAll']) {
      expect(key(id), findsOneWidget);
    }
    expect(key('git.fetchRef'), findsNothing);
    await tap(find.text('取消'));
    await finish(commands.execute('git.fetchPrune'));
    expect(ref('zeta/old'), isEmpty);
    expect(ref('origin/old'), base);
    expect(ref('origin/main'), base);
    checkLocal();
  });

  testWidgets(
      'explicit, named and upstream ref fetches stay narrow, configured prune applies to all',
      (owner) async {
    await open(owner, prune: true);
    await finish(commands.execute('git.fetchRef',
        arguments: (root, 'refs/remotes/origin/topic/one')));
    expect(ref('origin/topic/one'), topicTip);
    expect(ref('origin/main'), base);
    expect(ref('origin/new'), isEmpty);
    expect(ref('zeta/main'), base);
    await finish(commands.execute('git.fetchRef',
        arguments: 'refs/remotes/origin/main'));
    expect(ref('origin/main'), originTip);
    expect(ref('origin/new'), isEmpty);
    await finish(commands.execute('git.fetchRef'));
    await checkUpstream();
    expect(ref('zeta/new'), isEmpty);

    await finish(commands.execute('workbench.scm.repositories.focus'));
    await tap(key(('git-repository', root)), buttons: kSecondaryButton);
    expect(key('git-repository-fetch'), findsOneWidget);
    await tap(key('git-repository-pullpush'));
    expect(key('git.fetchAll'), findsOneWidget);
    await tap(find.text('取消'));
    await finish(commands.execute('git.fetchAll', arguments: root));
    expect(ref('origin/new'), originTip);
    expect(ref('zeta/new'), upstreamTip);
    expect(ref('origin/old'), isEmpty);
    expect(ref('zeta/old'), isEmpty);
    expect(
        notices.items.any((n) =>
            n.sourceId == 'alula.git' &&
            n.message.contains('2/2') &&
            n.message.contains('origin') &&
            n.message.contains('zeta')),
        isTrue);
    checkLocal();
  });

  testWidgets(
      'Graph fetch all reports partial success and displays the new upstream commit',
      (owner) async {
    await open(owner, offline: true);
    final sidebar = tester.getRect(key('wb-region-sidebar'));
    if (sidebar.width < 240) {
      await tester.dragFrom(Offset(sidebar.right + 1, sidebar.center.dy),
          Offset(300 - sidebar.width, 0));
      await tester.pump(const Duration(milliseconds: 450));
    }
    await tap(key('git-graph-fetch-all'));
    Iterable<WorkbenchNotification> reports() => notices.items.where((n) =>
        n.sourceId == 'alula.git' &&
        n.message.contains('origin') &&
        n.message.contains('zeta'));
    await wait(() => reports().isNotEmpty, 'both remote outcomes');
    final report = reports().single;
    expect(report.severity, WorkbenchNotificationSeverity.error);
    expect(report.message, contains('1/2'));
    expect(report.message, contains('失败'));
    expect(report.message, contains('成功'));
    await checkUpstream();
    expect(ref('origin/main'), base);
    expect(ref('origin/new'), isEmpty);
    expect(ref('zeta/new'), upstreamTip);
    checkLocal();
  });
}
