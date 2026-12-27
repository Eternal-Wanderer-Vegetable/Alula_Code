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
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

enum _Case { ahead, behind, menu, conflict, tag, rebase, explicit, progress }

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, origin, base, tip, head;
  late File settings;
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
    final temp = Directory.systemTemp.createTempSync('alula-sync-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    root = (Directory(path('working'))..createSync()).path;
    origin = path('上游 😀.git');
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
    git([
      'update-ref',
      'refs/heads/deploy',
      mode == _Case.ahead || mode == _Case.tag ? base : tip
    ], cwd: origin);
    git(['remote', 'add', 'origin', origin]);
    git(['fetch', '-q', '--no-tags', 'origin']);
    git(['branch', '--set-upstream-to=origin/deploy', 'main']);
    if (mode != _Case.behind) {
      file(mode == _Case.conflict ? name : '中文 😀.txt')
          .writeAsStringSync('local\n');
      git(['commit', '-qam', 'local']);
    }
    if (mode == _Case.tag) {
      git(['tag', 'clash', base]);
      git(['tag', 'clash', tip], cwd: origin);
    }
    if (mode == _Case.ahead) {
      git(['tag', '-a', 'v1', '-m', 'one']);
      git(['tag', 'light']);
    }
    head = oid('HEAD');
    settings = File(path('settings.json'))
      ..writeAsStringSync(jsonEncode({
        'security.workspace.trust.enabled': false,
        'git.autorefresh': false,
        'git.autofetch': false,
        'git.followTagsWhenSync': mode == _Case.ahead,
        'git.rebaseWhenSync': mode == _Case.rebase,
        'git.supportCancellation': mode == _Case.progress,
        if (mode != _Case.ahead && mode != _Case.menu) 'git.confirmSync': false,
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
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await finish(commands.execute('workbench.view.scm'));
    await wait(
        () =>
            commands.context['gitOpenRepositoryCount'] == 1 &&
            ready(head) &&
            commands.isEnabled('git.sync') &&
            visible('git-graph-header'),
        'SCM ready');
  }

  GitActions actions() =>
      tester.widget<GitStatusItems>(find.byType(GitStatusItems)).actions;
  bool reported(String value) => tester
      .widgetList<AlulaStatusBar>(find.byType(AlulaStatusBar))
      .any((bar) => bar.detail.endsWith(value));
  List<String> transfers() => tester
      .widget<GitProgress>(find.byType(GitProgress).first)
      .output
      .rows
      .map((r) => r.command)
      .where(const {'pull', 'push', 'sync'}.contains)
      .toList();
  String deployed() => oid('refs/heads/deploy', cwd: origin);

  testWidgets(
      'SCM and repository choices use one confirmation and cancel before transfers',
      (owner) async {
    await open(owner, _Case.menu);
    for (final id in ['git.sync', 'git.syncRebase']) {
      expect(commands.byId(id)?.showInPalette, isTrue);
    }
    await tap(key('git-change-view'));
    await tap(key('git-pullpush-menu'));
    expect(key('git.sync'), findsOneWidget);
    await tap(key('git.syncRebase'));
    await wait(() => visible('git-sync-confirm'), 'rebase confirmation');
    expect(find.textContaining('变基本地提交'), findsOneWidget);
    await tap(key('git-sync-cancel'));
    await wait(() => reported('同步已取消'), 'cancel');
    await finish(commands.execute('workbench.scm.repositories.focus'));
    await tap(key(('git-repository', root)), buttons: kSecondaryButton);
    await tap(key('git-repository-pullpush'));
    await tap(key('git.sync'));
    await wait(() => visible('git-sync-confirm'), 'repository confirmation');
    expect(find.textContaining('origin/deploy'), findsWidgets);
    await tap(key('git-sync-cancel'));
    expect(transfers(), isEmpty);
    expect(oid('HEAD'), head);
    expect(deployed(), tip);
  });

  testWidgets(
      'ahead action confirms once, pushes reachable annotations and remembers the setting',
      (owner) async {
    await open(owner, _Case.ahead);
    expect(actions().status.tracking.ahead, 1);
    await tap(key('sync-button'));
    await wait(() => visible('git-sync-confirm'), 'confirmation');
    expect(find.textContaining('附注标签'), findsOneWidget);
    expect(find.textContaining('origin/deploy'), findsWidgets);
    await tap(key('git-sync-never'));
    await wait(() => reported('已与 origin/deploy 同步') && !actions().diverged,
        'outgoing cleared');
    expect(transfers(), ['pull', 'push', 'sync']);
    expect(deployed(), head);
    expect(oid('refs/tags/v1', cwd: origin), oid('refs/tags/v1'));
    expect(git(['tag', '--list', 'light'], cwd: origin), isEmpty);
    expect(jsonDecode(settings.readAsStringSync())['git.confirmSync'], isFalse);
    await finish(commands.execute('git.sync'));
    expect(transfers(), ['pull', 'push', 'sync', 'pull', 'sync']);
  });

  testWidgets('status item fast-forwards a behind branch with no push',
      (owner) async {
    await open(owner, _Case.behind);
    expect(actions().status.tracking.behind, 1);
    await tap(key('git-status-sync'));
    await wait(() => reported('没有待推送的提交') && ready(tip) && !actions().diverged,
        'fast-forward');
    expect(transfers(), ['pull', 'sync']);
    expect(oid('HEAD'), tip);
    expect(deployed(), tip);
  });

  for (final (mode, id) in [
    (_Case.rebase, 'git.sync'),
    (_Case.explicit, 'git.syncRebase')
  ]) {
    testWidgets(
        '$id replays outgoing work on a different upstream name before one push',
        (owner) async {
      await open(owner, mode);
      await finish(commands.execute(id, arguments: root));
      expect(transfers(), ['pull', 'push', 'sync']);
      expect(oid('HEAD^'), tip);
      expect(oid('HEAD'), isNot(head));
      expect(deployed(), oid('HEAD'));
      expect(oid('refs/heads/main', cwd: origin), base);
      expect(actions().diverged, isFalse);
    });
  }

  testWidgets(
      'a merge conflict stops sync and keeps the conflict available for recovery',
      (owner) async {
    await open(owner, _Case.conflict);
    await finish(commands.execute('git.sync'));
    expect(transfers(), ['pull', 'sync']);
    expect(oid('MERGE_HEAD'), tip);
    expect(deployed(), tip);
    expect(oid('HEAD'), head);
    expect(actions().status.tracking.merging, isTrue);
    expect(actions().canSync, isFalse);
    expect(reported('同步时发生合并冲突，未推送'), isTrue);
  });

  testWidgets('cancelling a tag collision never falls through to a push',
      (owner) async {
    await open(owner, _Case.tag);
    final pending = commands.execute('git.sync');
    await wait(() => visible('git-pull-replace-cancel'), 'tag conflict');
    expect(actions().syncing, isTrue);
    expect(actions().canSync, isFalse);
    expect(find.textContaining('正在同步更改 ·'), findsWidgets);
    await tap(key('git-pull-replace-cancel'));
    await finish(pending);
    expect(transfers(), ['pull', 'sync']);
    expect(oid('clash'), base);
    expect(deployed(), base);
    expect(oid('HEAD'), head);
    expect(actions().syncing, isFalse);
  });

  testWidgets('cancellable progress retires after a stop request, with no push',
      (owner) async {
    await open(owner, _Case.progress);
    final pending = commands.execute('git.sync');
    WorkbenchNotification? progress() => notices.items
        .where((n) =>
            n.progress?.cancellable == true && n.message.contains('正在同步'))
        .firstOrNull;
    await wait(() => progress() != null, 'sync progress');
    expect(actions().syncing, isTrue);
    await progress()!.progress!.cancel();
    await finish(pending);
    expect(progress(), isNull);
    expect(transfers(), isNot(contains('push')));
    expect(deployed(), tip);
    expect(actions().syncing, isFalse);
    expect(reported('同步已停止，未推送。请检查拉取结果。'), isTrue);
  });
}
