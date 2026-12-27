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
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

enum _Case { hidden, remember, lease, includes, unguarded }

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, origin, backup, base, tip, peer, competing, index;
  late File settings;
  const entries = [
    ('git.pushForce', '强制推送'),
    ('git.pushToForce', '强制推送到…'),
    ('git.pushWithTagsForce', '强制推送并包含带注释的标签'),
  ];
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

  Future<void> tap(Finder target) async {
    await wait(() => target.evaluate().isNotEmpty,
        target.describeMatch(Plurality.one));
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(target, kind: PointerDeviceKind.mouse);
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
    final temp = Directory.systemTemp.createTempSync('alula-force-ui-');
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
    git(['branch', '--set-upstream-to=origin/main', 'main']);
    git(['commit', '--allow-empty', '-qm', 'local']);
    tip = oid('HEAD');

    if (mode == _Case.lease ||
        mode == _Case.includes ||
        mode == _Case.unguarded) {
      peer = path('other');
      git(['clone', '-q', '--no-hardlinks', origin, peer]);
      git(['commit', '--allow-empty', '-qm', 'other'], cwd: peer);
      competing = oid('HEAD', cwd: peer);
      if (mode != _Case.lease) {
        git(['push', '-q', 'origin', 'main'], cwd: peer);
        if (mode == _Case.includes) git(['fetch', '-q', 'origin']);
      }
    }
    if (mode == _Case.unguarded) {
      git(['tag', '-a', 'release', '-m', 'annotated']);
      git(['tag', 'light']);
    }
    file(name).writeAsStringSync('index\n');
    git(['add', '--all']);
    index = git(['ls-files', '--stage', '-z']);
    file(name).writeAsStringSync(edit);
    file('untracked').writeAsStringSync('extra');
    settings = File(path('settings.json'));
    settings.writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      'git.showPushSuccessNotification': true,
      if (mode != _Case.hidden) 'git.allowForcePush': true,
      if (mode == _Case.remember || mode == _Case.lease)
        'git.branchProtection': ['main'],
      if (mode == _Case.lease) 'git.useForcePushIfIncludes': false,
      if (mode == _Case.unguarded) ...{
        'git.confirmForcePush': false,
        'git.useForcePushWithLease': false,
      },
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
            commands.context['git.head'] == tip &&
            commands.context['git.statusPending'] != true &&
            commands.isEnabled('git.push') &&
            visible('git-graph-header') &&
            ahead() == 1 &&
            (mode == _Case.hidden || commands.isEnabled('git.pushForce')),
        'SCM ready');
  }

  int attempts() => tester
      .widget<GitProgress>(find.byType(GitProgress).first)
      .output
      .rows
      .where((row) => row.command == 'push')
      .length;

  Future<void> dialog(String target, String expected,
      {bool protected = false}) async {
    await wait(() => visible('git-force-confirm'), 'confirmation for $target');
    await tester.pump(const Duration(milliseconds: 400));
    final scope = key('git-force-confirm');
    expect(
        find.descendant(
            of: scope, matching: find.textContaining('main → $target')),
        findsOneWidget);
    final revisions = tester
        .widgetList<SelectableText>(
          find.descendant(of: scope, matching: find.byType(SelectableText)),
        )
        .map((w) => w.data)
        .join(' ');
    expect(revisions, contains(tip));
    expect(revisions, contains(expected));
    expect(find.descendant(of: scope, matching: find.textContaining('受保护')),
        protected ? findsOneWidget : findsNothing);
    expect(key('git-force-accept'), findsOneWidget);
    expect(key('git-force-remember'), findsOneWidget);
    expect(key('git-force-cancel'), findsOneWidget);
  }

  Future<void> menu({required bool enabled}) async {
    await tap(key('git-change-view'));
    await tap(key('git-pullpush-menu'));
    expect(key('git.push'), findsOneWidget);
    expect(key('git.pushTo'), findsOneWidget);
    for (final (id, title) in entries) {
      expect(commands.byId(id)?.title, title);
      expect(commands.byId(id)?.showInPalette, isTrue);
      expect(commands.isVisible(id), enabled);
      expect(
          key(id),
          enabled && id != 'git.pushWithTagsForce'
              ? findsOneWidget
              : findsNothing);
    }
  }

  testWidgets(
      'force is hidden by default and cannot bypass the gate by invoking its handler',
      (owner) async {
    await open(owner, _Case.hidden);
    await menu(enabled: false);
    await tap(find.text('取消'));
    for (final (id, _) in entries) {
      expect(await commands.execute(id), CommandExecutionStatus.hidden);
    }
    await commands.byId('git.pushForce')!.invoke(root);
    await tester.pump();
    expect(reported('git.allowForcePush'), isTrue);
    expect(key('git-force-confirm'), findsNothing);
    expect(attempts(), 0);
    expect(oid('main', cwd: origin), base);
    expect(oid('main', cwd: backup), base);
    checkWorktree();
  });

  testWidgets(
      'changing allowForcePush in the open window updates the palette and SCM menu together',
      (owner) async {
    await open(owner, _Case.hidden);
    for (final (id, _) in entries) {
      expect(commands.isVisible(id), isFalse);
      expect(commands.isEnabled(id), isFalse);
    }
    final config = jsonDecode(settings.readAsStringSync()) as Map;
    for (final enabled in [true, false]) {
      config['git.allowForcePush'] = enabled;
      settings.writeAsStringSync(jsonEncode(config), flush: true);
      // Wait before opening the menu so a new focus event cannot mask a
      // stale command context after an external settings change.
      await wait(
          () => entries.every((entry) =>
              commands.isVisible(entry.$1) == enabled &&
              commands.isEnabled(entry.$1) == enabled),
          'live git.allowForcePush=$enabled');
      await menu(enabled: enabled);
      await tap(find.text('取消'));
    }
    for (final (id, _) in entries) {
      expect(await commands.execute(id), CommandExecutionStatus.hidden);
    }
    expect(key('git-force-confirm'), findsNothing);
    expect(attempts(), 0);
    expect(oid('main', cwd: origin), base);
    expect(oid('main', cwd: backup), base);
    checkWorktree();
  });

  testWidgets(
      'SCM cancellation preserves both remotes and remember applies only after choosing a destination',
      (owner) async {
    await open(owner, _Case.remember);
    await menu(enabled: true);
    await tap(key('git.pushForce'));
    await dialog('origin/main', base, protected: true);
    await tap(key('git-force-cancel'));
    expect(attempts(), 0);
    expect(oid('main', cwd: origin), base);
    expect(oid('main', cwd: backup), base);
    expect(jsonDecode(settings.readAsStringSync())['git.confirmForcePush'],
        isNull);

    final pending = commands.execute('git.pushToForce');
    await wait(() => visible('git-remote-backup'), 'remote selection');
    expect(key('git-force-confirm'), findsNothing);
    await tap(key('git-remote-backup'));
    await dialog('backup/main', base, protected: true);
    await tap(key('git-force-remember'));
    await finish(pending);
    expect(attempts(), 1);
    expect(jsonDecode(settings.readAsStringSync())['git.confirmForcePush'],
        isFalse);
    expect(file(p.join('.vscode', 'settings.json')).existsSync(), isFalse);
    expect(oid('main', cwd: origin), base);
    expect(oid('main', cwd: backup), tip);
    expect(oid('backup/main'), tip);
    expect(ahead(), 1);

    await finish(commands.execute('git.pushForce'));
    expect(attempts(), 2);
    expect(oid('main', cwd: origin), tip);
    expect(oid('origin/main'), tip);
    expect(ahead(), 0);
    expect(reported('推送成功。'), isTrue);
    checkWorktree();
  });

  for (final race in [true, false]) {
    testWidgets(
        race
            ? 'a second clone pushing during the confirmation invalidates the lease'
            : 'a fetched but unincorporated remote tip is rejected by includes',
        (owner) async {
      await open(owner, race ? _Case.lease : _Case.includes);
      final pending = commands.execute('git.pushForce');
      await dialog('origin/main', race ? base : competing, protected: race);
      expect(attempts(), 0);
      if (race) {
        // No SCM writes are pending while the confirmation dialog is open.
        git(['push', '-q', 'origin', 'main'], cwd: peer);
      }
      await tap(key('git-force-accept'));
      await finish(pending);
      expect(attempts(), 1);
      expect(
          notices.items.any((n) =>
              n.message.contains(race ? '租约' : '未纳入') &&
              n.message.contains(race ? '获取' : '拉取')),
          isTrue);
      expect(reported('推送成功。'), isFalse);
      expect(oid('main', cwd: origin), competing);
      expect(oid('main', cwd: backup), base);
      expect(oid('origin/main'), race ? base : competing);
      expect(ahead(), 1);
      checkWorktree();
    });
  }

  testWidgets(
      'explicitly disabling lease and confirmation allows a divergent update with annotated tags only',
      (owner) async {
    await open(owner, _Case.unguarded);
    expect(oid('main', cwd: origin), competing);
    await finish(commands.execute('git.pushWithTagsForce'));
    expect(attempts(), 1);
    expect(reported('推送成功。'), isTrue);
    expect(oid('main', cwd: origin), tip);
    expect(oid('main', cwd: backup), base);
    expect(tag(origin, 'release'), oid('refs/tags/release'));
    expect(tag(origin, 'light'), isEmpty);
    expect(tag(backup, 'release'), isEmpty);
    expect(ahead(), 0);
    checkWorktree();
  });
}
