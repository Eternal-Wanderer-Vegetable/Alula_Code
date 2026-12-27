import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_status_limit.dart';
import 'package:alula_app/git/git_changes_list.dart';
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

  const sample = 'same 😀.txt';
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late Directory profile;
  late String root;
  String path(String name) => p.join(profile.path, name);
  File file(String repo) => File(p.join(repo, sample));

  String git(String at, List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: at, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$at $args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  Finder key(String id) => find.byKey(ValueKey(id));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  Object? getContext(String key) => commands.context[key];
  Future<void> until(bool Function() ready, String label) async {
    for (var i = 0; i < 500; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 45)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail(
        '$label open=${getContext("gitOpenRepositoryCount")} branch=${getContext("scmActiveRepositoryBranchName")} ${notices.items.map((n) => n.message)}');
  }

  Future<void> run(String command) async {
    var done = false;
    final future = commands.execute(command).whenComplete(() => done = true);
    await until(() => done, command);
    expect(await future, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> tap(String id) async {
    await until(() => visible(id), id);
    await tester.ensureVisible(key(id));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(key(id));
    await tester.pump();
  }

  void settings(int limit, {bool mute = false}) {
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'scm.alwaysShowRepositories': true,
      'git.autoRepositoryDetection': false,
      'git.autorefresh': false,
      'git.statusLimit': limit,
      'git.ignoreLimitWarning': mute,
    }));
  }

  List<String> rows() => tester
      .widget<GitChangesList>(find.byType(GitChangesList))
      .entries
      .map((e) => e.path)
      .toList();
  bool count(int n) =>
      find.byType(GitChangesList).evaluate().isNotEmpty &&
      rows().length == n &&
      getContext('git.statusPending') != true;
  bool limited() =>
      getContext('git.statusLimited') == true && visible('git-status-limit');
  String index() => git(root, ['ls-files', '--stage', '-z']);
  Iterable<WorkbenchNotification> warnings() => notices.items.where((n) =>
      n.severity == WorkbenchNotificationSeverity.warning &&
      n.message.contains('更改过多'));
  File entry(String id) => File(p.join(root, id));
  Future<void> mount(WidgetTester owner,
      {bool mute = false, bool node = false, int limit = 3}) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-limit-ui-');
    final dir = temp.resolveSymbolicLinksSync();
    profile = Directory(p.join(dir, 'profile'))..createSync();
    root = p.join(dir, 'repo');
    notices = NotificationCenter()..setDoNotDisturb(true);
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    Directory(root).createSync();
    git(root, ['init', '-qb', 'main']);
    git(root, ['config', 'user.name', 'Alice']);
    git(root, ['config', 'user.email', 'alice@example.invalid']);
    git(root, ['config', 'core.autocrlf', 'false']);
    git(root, ['config', 'commit.gpgsign', 'false']);
    file(root).writeAsStringSync('base\n');
    git(root, ['add', '--', sample]);
    git(root, ['commit', '-qm', 'base']);
    file(root).writeAsStringSync('\uFEFF本地修改 😀\r\n');
    if (node) {
      Directory(p.join(root, 'node_modules')).createSync();
      entry(p.join('node_modules', 'dependency')).writeAsStringSync('package');
    }
    for (final name in ['x', 'y', 'z']) {
      entry(name).writeAsStringSync(name);
    }
    settings(limit, mute: mute);
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root,
      autoLsp: false,
      notifications: notices,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await run('workbench.scm.repositories.focus');
    await until(
        () => count(limit == 0 ? (node ? 5 : 4) : limit), 'initial rows');
    await tester.pump(const Duration(milliseconds: 400));
  }

  test('configured limits preserve zero and bound invalid input', () {
    expect(GitLimitSession.configured(null), 10000);
    expect(GitLimitSession.configured(-1), 10000);
    expect(GitLimitSession.configured(0), 0);
    expect(GitLimitSession.configured(2.5), 2);
    expect(GitLimitSession.configured(1e30), 0x7fffffff);
  });

  testWidgets(
      'warn once, protect hidden changes, expand temporarily, restore and load all with zero',
      (owner) async {
    await mount(owner);
    expect(limited(), isTrue);
    expect(warnings(), hasLength(1));
    expect(rows(), [sample, 'x', 'y']);
    final before = index();
    await run('git.stageAll');
    expect(index(), before);
    expect(notices.items.any((n) => n.message.contains('本次未执行')), isTrue);
    await run('git.refresh');
    expect(warnings(), hasLength(1));
    await tap('git-action-w-x');
    await until(() => visible('git-s-x') && limited(), 'single stage');
    expect(git(root, ['diff', '--cached', '--name-only']), 'x');
    final staged = index();
    await run('git.unstageAll');
    expect(index(), staged);
    await tester.enterText(key('commit-input'), 'keep draft');
    await run('git.commit');
    expect(index(), staged);
    expect(git(root, ['log', '-1', '--format=%s']), 'base');
    await tap('git-status-toggle-limit');
    await until(() => count(4) && !limited(), 'all');
    expect(rows(), contains('z'));
    expect(warnings(), isEmpty);
    expect(tester.widget<TextField>(key('commit-input')).controller!.text,
        'keep draft');
    await run('git.refresh');
    expect(count(4), isTrue);
    await tap('git-status-toggle-limit');
    await until(() => count(3) && limited(), 'restore');
    expect(warnings(), isEmpty);
    expect(entry(p.join('.vscode', 'settings.json')).existsSync(), isFalse);
    settings(0);
    await until(() => count(4) && !visible('git-status-limit'), 'no limit');
    await run('git.unstageAll');
    await until(() => index() == before && count(4), 'all unstage');
    expect(rows(), contains('z'));
    expect(getContext('git.statusLimited'), isFalse);
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets(
      'mute only the toast, distinguish exact and fewer, write workspace preference',
      (owner) async {
    await mount(owner, mute: true);
    expect(limited(), isTrue);
    expect(warnings(), isEmpty);
    entry('z').deleteSync();
    await run('git.refresh');
    expect(count(3), isTrue);
    expect(visible('git-status-limit'), isFalse);
    entry('y').deleteSync();
    await run('git.refresh');
    expect(count(2), isTrue);
    expect(getContext('git.statusLimited'), isFalse);
    settings(1);
    await until(
        () => limited() && count(1) && warnings().isNotEmpty, 'lower limit');
    final notice = warnings().single;
    final action = notice.actions.singleWhere((a) => a.key == 'git-limit-mute');
    final target = entry(p.join('.vscode', 'settings.json'));
    await action.run();
    await until(
        () => target.existsSync() && warnings().isEmpty, 'workspace mute');
    expect(
        target.readAsStringSync(), contains('"git.ignoreLimitWarning": true'));
    expect(
        jsonDecode(File(path('settings.json')).readAsStringSync())[
            'git.ignoreLimitWarning'],
        isFalse);
    await run('git.refresh');
    expect(limited(), isTrue);
    expect(warnings(), isEmpty);
    expect(rows(), [sample]);
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets(
      'known untracked directory requires explicit action and uses the ignore editor',
      (owner) async {
    await mount(owner, node: true, limit: 4);
    final ignore = entry('.gitignore');
    final action = warnings()
        .single
        .actions
        .singleWhere((a) => a.key == 'git-limit-ignore-folder');
    expect(ignore.existsSync(), isFalse);
    var done = false;
    final operation = action.run().whenComplete(() => done = true);
    await until(() => done, 'ignore');
    await operation;
    expect(ignore.readAsStringSync().trim(), 'node_modules');
    expect(git(root, ['check-ignore', 'node_modules/dependency']),
        'node_modules/dependency');
    expect(entry(p.join('node_modules', 'dependency')).readAsStringSync(),
        'package');
    expect(rows(), isNot(contains('node_modules/dependency')));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
