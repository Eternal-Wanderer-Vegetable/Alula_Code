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

enum _Case { graph, remote, tags, rejected, multiple }

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, origin, backup, base, tip, competing, index;
  late String second, secondTip;
  const edit = '\uFEFF本地 😀\r\n';
  const name = '中文 😀.txt';
  Finder key<T>(T id) => find.byKey(ValueKey<T>(id));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  File file(String path) => File(p.join(root, path));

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
          'tag.gpgSign=false',
          '-c',
          'core.autocrlf=false',
          ...args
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

  int? ahead() {
    final status = find.byType(GitStatusItems);
    return status.evaluate().isEmpty
        ? null
        : tester.widget<GitStatusItems>(status).actions.status.tracking.ahead;
  }

  bool reported(String text) =>
      notices.items.any((n) => n.message.contains(text));
  String tag(String remote, String name) =>
      git(['for-each-ref', '--format=%(objectname)', 'refs/tags/$name'],
          cwd: remote);

  void checkWorktree() {
    expect(oid('HEAD'), tip);
    expect(git(['ls-files', '--stage', '-z']), index);
    expect(file(name).readAsBytesSync(), utf8.encode(edit));
    expect(file('untracked').readAsStringSync(), 'extra');
  }

  Future<void> open(WidgetTester owner, _Case mode) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-push-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    root = (Directory(path('working'))..createSync()).path;
    backup = path('backup.git');
    origin = path('上游 😀.git');
    notices = NotificationCenter()..setDoNotDisturb(true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });

    git(['init', '-q', '-b', 'main']);
    file(name).writeAsStringSync('original\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    base = oid('HEAD');
    for (final (id, bare) in [('origin', origin), ('backup', backup)]) {
      git(['clone', '-q', '--bare', '--no-hardlinks', root, bare]);
      git(['remote', 'add', id, bare]);
      git(['update-ref', 'refs/remotes/$id/main', base]);
    }
    if (mode != _Case.remote) {
      git(['branch', '--set-upstream-to=origin/main', 'main']);
    }
    git(['commit', '--allow-empty', '-qm', 'local']);
    tip = oid('HEAD');
    String sibling(String cwd) =>
        git(['commit-tree', '$base^{tree}', '-p', base, '-m', 'sibling'],
            cwd: cwd);
    var folder = root;
    if (mode == _Case.multiple) {
      second = path('z-other');
      git(['clone', '-q', '--no-hardlinks', backup, second]);
      git(['commit', '--allow-empty', '-qm', 'second root'], cwd: second);
      secondTip = oid('HEAD', cwd: second);
      folder = path('both.code-workspace');
      File(folder).writeAsStringSync(jsonEncode({
        'folders': [
          {'path': root},
          {'path': second}
        ],
      }));
    } else if (mode == _Case.tags) {
      git(['tag', '-a', 'release', '-m', 'annotated']);
      git(['tag', 'light']);
      git(['tag', '-a', 'outside', '-m', 'unreachable', sibling(root)]);
    } else if (mode == _Case.rejected) {
      competing = sibling(origin);
      git(['update-ref', 'refs/heads/main', competing], cwd: origin);
      final hook = File(p.join(backup, 'hooks', 'pre-receive'))
        ..writeAsStringSync('#!/bin/sh\necho "fixture declines" >&2\nexit 1\n');
      if (!Platform.isWindows) {
        expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
      }
    }

    file(name).writeAsStringSync('index\n');
    git(['add', '--all']);
    index = git(['ls-files', '--stage', '-z']);
    file(name).writeAsStringSync(edit);
    file('untracked').writeAsStringSync('extra');
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      if (mode == _Case.graph || mode == _Case.rejected)
        'git.showPushSuccessNotification': true,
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
                (mode == _Case.multiple ? 2 : 1) &&
            commands.context['git.head'] == tip &&
            commands.context['git.statusPending'] != true &&
            commands.isEnabled('git.push') &&
            visible('git-graph-header') &&
            (mode == _Case.remote || ahead() == 1),
        'SCM ready');
  }

  testWidgets(
      'Graph pushes the upstream, updates the ahead count and notifies once',
      (owner) async {
    await open(owner, _Case.graph);
    final sidebar = tester.getRect(key('wb-region-sidebar'));
    if (sidebar.width < 320) {
      await tester.dragFrom(Offset(sidebar.right + 1, sidebar.center.dy),
          Offset(360 - sidebar.width, 0));
      await tester.pump(const Duration(milliseconds: 450));
    }
    final push = key('git-graph-push');
    await wait(
        () =>
            push.evaluate().isNotEmpty &&
            tester.widget<InkWell>(push).onTap != null,
        'graph push enabled');
    await tap(push);
    await wait(
        () =>
            ahead() == 0 &&
            commands.context['git.statusPending'] != true &&
            reported('推送成功。'),
        'push and tracking refresh');
    expect(
        notices.items.where((n) => n.message.contains('推送成功。')), hasLength(1));
    expect(oid('origin/main'), tip);
    expect(oid('main', cwd: origin), tip);
    expect(oid('main', cwd: backup), base);
    checkWorktree();
  });

  testWidgets(
      'without an upstream, cancel or push to a selected remote and explicit destination',
      (owner) async {
    await open(owner, _Case.remote);
    for (final (id, title) in [
      ('git.push', '推送'),
      ('git.pushTo', '推送到…'),
      ('git.pushTags', '推送标签'),
      ('git.pushWithTags', '推送并包含带注释的标签'),
    ]) {
      expect(commands.byId(id)?.title, title);
      expect(commands.byId(id)?.showInPalette, isTrue);
    }
    expect(commands.byId('git.pushRef')?.showInPalette, isFalse);
    expect(key('git-graph-push'), findsNothing);
    await tap(key('git-change-view'));
    expect(key('git-push-menu'), findsOneWidget);
    await tap(key('git-pullpush-menu'));
    expect(key('git.push'), findsOneWidget);
    expect(key('git.pushTo'), findsOneWidget);
    for (final id in ['git.pushRef', 'git.pushTags', 'git.pushWithTags']) {
      expect(key(id), findsNothing);
    }
    await tap(find.text('取消'));
    await finish(commands.execute('git.push'));
    expect(reported('当前分支没有可用的上游分支'), isTrue);
    notices.clearAll();
    await tester.pump(const Duration(milliseconds: 400));

    final cancel = commands.execute('git.pushTo', arguments: root);
    await wait(() => visible('git-remote-backup'), 'remote picker');
    expect(find.textContaining('选择要推送到的远端'), findsOneWidget);
    expect(key('git-remote-origin'), findsOneWidget);
    expect(key('git-push-add-remote'), findsOneWidget);
    await tap(find.text('取消'));
    await finish(cancel);
    expect(oid('main', cwd: origin), base);
    expect(oid('main', cwd: backup), base);

    final pending = commands.execute('git.pushTo');
    await tap(key('git-remote-backup'));
    await finish(pending);
    expect(oid('main', cwd: backup), tip);
    expect(oid('backup/main'), tip);
    await finish(commands.execute('git.pushTo',
        arguments: (root, 'origin', 'main:release/one')));
    expect(oid('release/one', cwd: origin), tip);
    expect(oid('origin/release/one'), tip);
    expect(oid('main', cwd: origin), base);
    expect(git(['for-each-ref', '--format=%(upstream)', 'refs/heads/main']),
        isEmpty);
    expect(reported('推送成功。'), isFalse);
    checkWorktree();
  });

  testWidgets('repository menu pushes only the inactive root to its own origin',
      (owner) async {
    await open(owner, _Case.multiple);
    await finish(commands.execute('workbench.scm.repositories.focus'));
    expect(commands.context['git.head'], tip);
    final output =
        tester.widget<GitProgress>(find.byType(GitProgress).first).output;
    final label = output.label(second);
    await tap(key(('git-repository', second)), buttons: kSecondaryButton);
    expect(key('git-repository-tags'), findsOneWidget);
    await tap(key('git-repository-push'));
    // The active repository's HEAD cannot signal an inactive push finishing.
    // Wait for the workbench result and the matching native command report.
    await wait(
        () =>
            tester
                .widgetList<AlulaStatusBar>(find.byType(AlulaStatusBar))
                .any((bar) => bar.detail == '$label · 已推送到 origin/main') &&
            output.rows.any((row) =>
                row.repository == label &&
                row.command == 'push' &&
                row.exitCode == 0),
        'inactive repository push');
    expect(output.rows.where((r) => r.command == 'push'), hasLength(1));
    expect(commands.context['git.head'], tip);
    expect(ahead(), 1);
    expect(oid('HEAD', cwd: second), secondTip);
    expect(oid('origin/main', cwd: second), secondTip);
    expect(oid('main', cwd: backup), secondTip);
    expect(oid('main', cwd: origin), base);
    expect(oid('origin/main'), base);
    expect(oid('backup/main'), base);
    checkWorktree();
  });

  for (final follow in [false, true]) {
    final id = follow ? 'git.pushWithTags' : 'git.pushTags';
    testWidgets('$id preserves tag objects and limits the branch and tag scope',
        (owner) async {
      await open(owner, _Case.tags);
      if (!follow) {
        await tap(key('git-change-view'));
        await tap(key('git-tags-menu'));
        expect(key('git.pushTags'), findsOneWidget);
        expect(key('git.pushWithTags'), findsNothing);
        await tap(find.text('取消'));
      }
      await finish(commands.execute(id));
      expect(oid('main', cwd: origin), follow ? tip : base);
      expect(oid('main', cwd: backup), base);
      expect(tag(origin, 'release'), oid('refs/tags/release'));
      expect(tag(origin, 'light'), follow ? '' : tip);
      expect(tag(origin, 'outside'), follow ? '' : oid('refs/tags/outside'));
      expect(git(['for-each-ref', 'refs/tags'], cwd: backup), isEmpty);
      expect(ahead(), follow ? 0 : 1);
      expect(key('git-remote-search'), findsNothing);
      expect(reported('推送成功。'), isFalse);
      checkWorktree();
    });
  }

  testWidgets(
      'non-fast-forward and hook rejection keep outgoing work with no second push',
      (owner) async {
    await open(owner, _Case.rejected);
    await finish(commands.execute('workbench.scm.repositories.focus'));
    await tap(key(('git-repository', root)), buttons: kSecondaryButton);
    expect(key('git-repository-push'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    final output =
        tester.widget<GitProgress>(find.byType(GitProgress).first).output;
    await finish(commands.execute('git.push'));
    expect(reported('远端拒绝了非快进推送'), isTrue);
    expect(tester.widget<AlulaStatusBar>(find.byType(AlulaStatusBar)).detail,
        '${output.label(root)} · 推送未完成');
    expect(ahead(), 1);
    expect(oid('main', cwd: origin), competing);
    await finish(
        commands.execute('git.pushTo', arguments: (root, 'backup', 'main')));
    expect(reported('远端钩子拒绝了推送'), isTrue);
    expect(ahead(), 1);
    expect(oid('main', cwd: backup), base);
    expect(output.rows.where((r) => r.command == 'push'), hasLength(2));
    expect(reported('推送成功。'), isFalse);
    checkWorktree();
  });
}
