import 'dart:convert';
import 'dart:io';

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

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, origin, backup, base, index;
  late Map<String, String> localRefs, originRefs, backupRefs;
  const branch = 'git.deleteRemoteBranch', tag = 'git.deleteRemoteTag';
  const shared = 'topic/one',
      head = 'refs/heads/$shared',
      label = 'refs/tags/$shared';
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

  Map<String, String> refs(String dir) {
    final rows =
        git(['for-each-ref', '--format=%(objectname) %(refname)'], cwd: dir);
    return {
      for (final row in const LineSplitter().convert(rows))
        row.split(' ').last: row.split(' ').first,
    };
  }

  int attempts() => tester
      .widget<GitProgress>(find.byType(GitProgress).first)
      .output
      .rows
      .where((row) => row.command == 'push')
      .length;

  void verify() {
    expect(refs(root), localRefs);
    expect(refs(origin), originRefs);
    expect(refs(backup), backupRefs);
    expect(oid('HEAD'), base);
    expect(git(['ls-files', '--stage', '-z']), index);
    expect(file(name).readAsBytesSync(), utf8.encode(edit));
    expect(file('untracked').readAsStringSync(), 'extra');
  }

  String tagObject(String dir, String annotation) {
    git(['tag', '-f', '-a', shared, '-m', annotation, 'refs/heads/main'],
        cwd: dir);
    return oid(label, cwd: dir);
  }

  String branchTip(String dir, String message) {
    final commit = git(
        ['commit-tree', '$base^{tree}', '-p', base, '-m', message],
        cwd: dir);
    git(['update-ref', head, commit], cwd: dir);
    return commit;
  }

  Future<void> open(WidgetTester owner, {bool reject = false}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-delref-ui-');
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
    git(['branch', shared]);
    tagObject(root, 'local');
    for (final (id, bare) in [('origin', origin), ('backup', backup)]) {
      git(['clone', '-q', '--bare', '--no-hardlinks', root, bare]);
      // Keep origin/$shared on the visible main commit for the graph menu.
      if (id == 'backup') branchTip(bare, '$id branch');
      tagObject(bare, '$id tag');
      git(['remote', 'add', id, bare]);
      git(['fetch', '-q', '--no-tags', id]);
      git(['remote', 'set-head', id, 'main']);
    }
    git(['branch', '--set-upstream-to=origin/main', 'main']);
    branchTip(root, 'local branch');
    localRefs = refs(root);
    originRefs = refs(origin);
    backupRefs = refs(backup);
    for (final ref in [head, label]) {
      expect({localRefs[ref], originRefs[ref], backupRefs[ref]}, hasLength(3));
    }
    if (reject) {
      final hook = File(p.join(origin, 'hooks', 'pre-receive'))
        ..writeAsStringSync('#!/bin/sh\necho "branch protected" >&2\nexit 1\n');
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
      'git.branchProtection': [shared],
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
            commands.context['git.head'] == base &&
            commands.context['git.statusPending'] != true &&
            commands.isEnabled(branch) &&
            commands.isEnabled(tag) &&
            visible('git-graph-header'),
        'SCM ready');
  }

  bool completed(String expected) => tester
      .widgetList<AlulaStatusBar>(find.byType(AlulaStatusBar))
      .any((bar) => bar.detail.endsWith(expected));

  Future<void> confirmation(String remote, String ref) async {
    await wait(() => visible('git-delete-remote-confirm'),
        'confirmation for $remote $ref');
    await tester.pump(const Duration(milliseconds: 400));
    final scope = key('git-delete-remote-confirm');
    final details = tester
        .widgetList<Text>(
            find.descendant(of: scope, matching: find.byType(Text)))
        .map((w) => w.data)
        .join(' ');
    expect(details, contains(p.basename(root)));
    expect(details, contains(remote));
    expect(details, contains(ref));
    if (ref == head) expect(details, contains('受保护'));
    final revisions = tester
        .widgetList<SelectableText>(
            find.descendant(of: scope, matching: find.byType(SelectableText)))
        .map((w) => w.data)
        .join(' ');
    final expected = remote == 'origin' ? originRefs : backupRefs;
    expect(revisions, contains(expected[ref]!));
    expect(key('git-delete-remote-cancel'), findsOneWidget);
    expect(key('git-delete-remote-accept'), findsOneWidget);
    expect(attempts(), 0);
  }

  Future<void> choose(String remote, String ref) async {
    if (ref == label) {
      await tap(key('git-remote-$remote'));
      await tap(key('qi-$shared'));
    } else {
      await tap(key('qi-$remote/$shared'));
    }
    await confirmation(remote, ref);
  }

  testWidgets(
      'SCM and repository menus identify the exact remote object and cancel without a write',
      (owner) async {
    await open(owner);
    for (final (id, title) in [(branch, '删除远端分支…'), (tag, '删除远端标签…')]) {
      expect(commands.byId(id)?.title, title);
      expect(commands.byId(id)?.showInPalette, isTrue);
    }
    await tap(key('git-change-view'));
    expect(key('git-tags-menu'), findsOneWidget);
    await tap(key('git-delete-remote-branch-menu'));
    await wait(() => visible('qi-backup/$shared'), 'tracking refs');
    expect(key('qi-origin/$shared'), findsOneWidget);
    for (final excluded in [
      'origin/HEAD',
      'backup/HEAD',
      'origin/main',
      'main',
      shared
    ]) {
      expect(key('qi-$excluded'), findsNothing);
    }
    await choose('backup', head);
    await tap(key('git-delete-remote-cancel'));
    await finish(commands.execute('workbench.scm.repositories.focus'));
    await tap(key(('git-repository', root)), buttons: kSecondaryButton);
    expect(key('git-repository-delete-remote-branch'), findsOneWidget);
    await tap(key('git-repository-tags'));
    expect(key('git.deleteTag'), findsOneWidget);
    await tap(key(tag));
    await choose('origin', label);
    await tap(key('git-delete-remote-cancel'));
    expect(attempts(), 0);
    verify();
  });

  testWidgets(
      'Graph excludes the current upstream and opens the same confirmation for a different remote branch',
      (owner) async {
    await open(owner);
    await tap(key('git-graph-$base'), buttons: kSecondaryButton);
    expect(find.text('删除远端分支 origin/main'), findsNothing);
    await tap(find.text('删除远端分支 origin/$shared'));
    await confirmation('origin', head);
    await tap(key('git-delete-remote-cancel'));
    expect(attempts(), 0);
    verify();
  });

  testWidgets(
      'selecting a remote branch removes only that head and its tracking ref',
      (owner) async {
    await open(owner);
    final pending = commands.execute(branch);
    await choose('backup', head);
    await tap(key('git-delete-remote-accept'));
    await finish(pending);
    expect(attempts(), 1);
    expect(completed('已删除远端分支 backup · $head'), isTrue);
    backupRefs.remove(head);
    localRefs.remove('refs/remotes/backup/$shared');
    verify();
    final reopen = commands.execute(branch);
    await wait(
        () => visible('qi-origin/$shared'), 'refreshed branch candidates');
    expect(key('qi-backup/$shared'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await finish(reopen);
    expect(attempts(), 1);
  });

  testWidgets(
      'the remote tag picker uses the annotated object and preserves the same-named branch and local tag',
      (owner) async {
    await open(owner);
    final cancel = commands.execute(tag);
    await wait(() => visible('git-remote-origin'), 'tag remote');
    expect(key('git-remote-backup'), findsOneWidget);
    await tap(find.text('取消'));
    await finish(cancel);
    expect(attempts(), 0);
    final pending = commands.execute(tag, arguments: root);
    await choose('origin', label);
    await tap(key('git-delete-remote-accept'));
    await finish(pending);
    expect(attempts(), 1);
    expect(completed('已删除远端标签 origin · $label'), isTrue);
    originRefs.remove(label);
    verify();
  });

  for (final ref in [head, label]) {
    testWidgets('a changed $ref cannot be deleted using a stale confirmation',
        (owner) async {
      await open(owner);
      final pending = commands.execute(ref == head ? branch : tag);
      await choose('backup', ref);
      // Only the isolated bare changes while the modal is open. The new
      // annotation still peels to the same commit as the original tag.
      final original = backupRefs[ref];
      backupRefs[ref] = ref == head
          ? branchTip(backup, 'replacement')
          : tagObject(backup, 'replacement');
      expect(backupRefs[ref], isNot(original));
      if (ref == label) expect(oid('$label^{}', cwd: backup), base);
      await tap(key('git-delete-remote-accept'));
      await finish(pending);
      expect(notices.items.any((n) => n.message.contains('远端引用已变化')), isTrue);
      expect(attempts(), lessThanOrEqualTo(1));
      verify();
    });
  }

  testWidgets(
      'a server hook rejecting a protected branch keeps every local and remote reference',
      (owner) async {
    await open(owner, reject: true);
    final pending = commands.execute(branch, arguments: root);
    await choose('origin', head);
    await tap(key('git-delete-remote-accept'));
    await finish(pending);
    expect(notices.items.any((n) => n.message.contains('拒绝了删除请求')), isTrue);
    expect(attempts(), 1);
    verify();
  });
}
