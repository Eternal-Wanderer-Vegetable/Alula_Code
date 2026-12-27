import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/git/git_publish_provider.dart';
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

class _Publisher implements GitPublishProvider {
  _Publisher(this.name, this.accepted);
  @override
  final String name;
  final bool accepted;
  final calls = <(String, String, String, bool)>[];

  @override
  Future<bool> publishRepository({
    required String root,
    required String branch,
    required String head,
    required bool Function() current,
  }) async {
    calls.add((root, branch, head, current()));
    return accepted;
  }
}

enum _Case { single, multiple, rejected, detached, noRemote }

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, origin, backup, base, tip, competing;
  const branch = 'topic/one';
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

  String remoteBranch(String dir) =>
      git(['for-each-ref', '--format=%(objectname)', 'refs/heads/$branch'],
          cwd: dir);

  String? upstream() => tester
      .widget<GitStatusItems>(find.byType(GitStatusItems))
      .actions
      .status
      .tracking
      .upstream;
  String hint() => tester.widget<Tooltip>(key('git-status-sync')).message!;
  bool reported(String text) =>
      notices.items.any((n) => n.message.contains(text));

  void untracked() {
    expect(oid('HEAD'), tip);
    expect(git(['for-each-ref', '--format=%(upstream)', 'refs/heads/$branch']),
        isEmpty);
    final config = git(['config', '--local', '--list']);
    expect(config, isNot(contains('branch.$branch.remote=')));
    expect(config, isNot(contains('branch.$branch.merge=')));
  }

  Future<void> published(String remote, String dir) async {
    await wait(
        () =>
            commands.context['git.statusPending'] != true &&
            visible('git-status-sync') &&
            upstream() == '$remote/$branch' &&
            !visible('publish-button'),
        'tracking published in SCM');
    expect(hint(), contains('同步'));
    expect(oid('HEAD'), tip);
    expect(remoteBranch(dir), tip);
    expect(git(['config', 'branch.$branch.remote']), remote);
    expect(git(['config', 'branch.$branch.merge']), 'refs/heads/$branch');
    expect(git(['rev-parse', '--symbolic-full-name', '@{upstream}']),
        'refs/remotes/$remote/$branch');
    expect(oid('@{upstream}'), tip);
    expect(file(name).readAsBytesSync(), utf8.encode(edit));
  }

  Future<void> open(WidgetTester owner, _Case mode,
      {List<GitPublishProvider> providers = const []}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-publish-ui-');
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
    file(name).writeAsStringSync(edit);
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    base = oid('HEAD');
    if (mode != _Case.noRemote) {
      git(['clone', '-q', '--bare', '--no-hardlinks', root, origin]);
      git(['remote', 'add', 'origin', origin]);
    }
    if (mode == _Case.multiple || mode == _Case.rejected) {
      git(['clone', '-q', '--bare', '--no-hardlinks', root, backup]);
      git(['remote', 'add', 'backup', backup]);
    }
    git(['checkout', '-qb', branch]);
    git(['commit', '--allow-empty', '-qm', 'local']);
    tip = oid('HEAD');
    if (mode == _Case.detached) git(['checkout', '-q', '--detach', tip]);
    if (mode == _Case.rejected) {
      competing = git(
          ['commit-tree', '$base^{tree}', '-p', base, '-m', 'sibling'],
          cwd: origin);
      git(['update-ref', 'refs/heads/$branch', competing], cwd: origin);
      final hook = File(p.join(backup, 'hooks', 'pre-receive'))
        ..writeAsStringSync(
            '#!/bin/sh\necho "Permission denied" >&2\nexit 1\n');
      if (!Platform.isWindows) {
        expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
      }
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      'files.autoSave': 'off',
    }));
    File(path('git-autofetch-informed')).createSync();
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root,
        autoLsp: false,
        notifications: notices,
        gitPublishProviders: providers,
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
            commands.context['git.head'] == tip &&
            commands.context['git.statusPending'] != true &&
            visible('git-graph-header') &&
            (mode == _Case.detached || visible('publish-button')),
        'SCM ready');
  }

  testWidgets(
      'publish picker cancellation, then SCM publishes to the selected remote',
      (owner) async {
    await open(owner, _Case.multiple);
    expect(commands.byId('git.publish')?.title, '发布分支…');
    expect(commands.byId('git.publish')?.showInPalette, isTrue);
    expect(hint(), contains('发布分支'));
    final pending = commands.execute('git.publish', arguments: root);
    await wait(() => visible('git-remote-origin'), 'publish destinations');
    expect(key('git-remote-backup'), findsOneWidget);
    await tap(find.text('取消'));
    await finish(pending);
    untracked();
    expect(remoteBranch(origin), isEmpty);
    expect(remoteBranch(backup), isEmpty);
    await tap(key('publish-button'));
    await tap(key('git-remote-backup'));
    await published('backup', backup);
    expect(remoteBranch(origin), isEmpty);
  });

  testWidgets('status bar publishes directly to the only remote',
      (owner) async {
    await open(owner, _Case.single);
    await tap(key('git-status-sync'));
    await published('origin', origin);
    expect(key('git-remote-search'), findsNothing);
  });

  testWidgets('Graph offers publish until the branch has an upstream',
      (owner) async {
    await open(owner, _Case.single);
    final sidebar = tester.getRect(key('wb-region-sidebar'));
    if (sidebar.width < 330) {
      await tester.dragFrom(Offset(sidebar.right + 1, sidebar.center.dy),
          Offset(360 - sidebar.width, 0));
      await tester.pump(const Duration(milliseconds: 450));
    }
    await tap(key('git-graph-publish'));
    await published('origin', origin);
    await wait(() => visible('git-graph-push'), 'graph switches to push');
    expect(key('git-graph-publish'), findsNothing);
  });

  testWidgets('divergence and a remote denying access never create tracking',
      (owner) async {
    await open(owner, _Case.rejected);
    for (final remote in ['origin', 'backup']) {
      final pending = commands.execute('git.publish');
      await tap(key('git-remote-$remote'));
      await finish(pending);
      expect(
          notices.items
              .any((n) => n.severity == WorkbenchNotificationSeverity.error),
          isTrue);
      untracked();
      expect(visible('publish-button'), isTrue);
      expect(remoteBranch(origin), competing);
      expect(remoteBranch(backup), isEmpty);
      notices.clearAll();
      await tester.pump(const Duration(milliseconds: 400));
    }
  });

  testWidgets('no remotes or providers reports the missing destination',
      (owner) async {
    await open(owner, _Case.noRemote);
    expect(key('git-status-sync'), findsNothing);
    await tap(key('publish-button'));
    await wait(() => reported('此仓库没有远端，也没有可用的发布提供程序。'), 'no publisher warning');
    expect(git(['remote']), isEmpty);
    untracked();
  });

  testWidgets(
      'choosing or cancelling a publisher does not fabricate a tracking relationship',
      (owner) async {
    final decline = _Publisher('Local', false);
    final accept = _Publisher('Fixture', true);
    await open(owner, _Case.noRemote, providers: [decline, accept]);
    final cancel = commands.execute('git.publish');
    await wait(() => visible('qi-发布到 Local'), 'provider selection');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await finish(cancel);
    expect(decline.calls, isEmpty);
    expect(accept.calls, isEmpty);
    for (final provider in [decline, accept]) {
      final pending = commands.execute('git.publish');
      await tap(key('qi-发布到 ${provider.name}'));
      await finish(pending);
      expect(provider.calls, [(root, branch, tip, true)]);
      expect(reported('已交给 ${provider.name}'), provider.accepted);
      expect(git(['remote']), isEmpty);
      untracked();
      expect(visible('publish-button'), isTrue);
    }
  });

  testWidgets('one provider is handed the current repository without a chooser',
      (owner) async {
    final provider = _Publisher('Fixture', true);
    await open(owner, _Case.noRemote, providers: [provider]);
    expect(hint(), contains('发布到 Fixture'));
    await finish(commands.execute('git.publish'));
    expect(provider.calls, [(root, branch, tip, true)]);
    expect(reported('已交给 Fixture'), isTrue);
    expect(upstream(), isNull);
    untracked();
  });

  testWidgets(
      'push offers publication when no upstream exists, only the action writes the remote',
      (owner) async {
    await open(owner, _Case.single);
    await finish(commands.execute('git.push'));
    final notice = notices.items.singleWhere(
        (n) => n.actions.any((a) => a.key == 'git-publish-branch'));
    final action =
        notice.actions.singleWhere((a) => a.key == 'git-publish-branch');
    expect(action.label, '发布分支…');
    expect(remoteBranch(origin), isEmpty);
    untracked();
    var done = false;
    final pending = notices
        .runPrimaryAction(notice, action)
        .whenComplete(() => done = true);
    await wait(() => done, 'publish command from notification');
    await pending;
    await published('origin', origin);
  });

  testWidgets(
      'a detached HEAD refuses publication and leaves the remote unchanged',
      (owner) async {
    await open(owner, _Case.detached);
    expect(key('publish-button'), findsNothing);
    await finish(commands.execute('git.publish'));
    expect(reported('请先检出有提交的本地分支再发布。'), isTrue);
    expect(git(['rev-parse', '--abbrev-ref', 'HEAD']), 'HEAD');
    expect(remoteBranch(origin), isEmpty);
    expect(oid('main', cwd: origin), base);
    untracked();
  });
}
