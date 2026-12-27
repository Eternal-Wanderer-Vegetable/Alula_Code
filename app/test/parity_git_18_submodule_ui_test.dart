import 'dart:convert';
import 'dart:io';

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
  late String root, child, deep, pending, other;
  String path(String name) => p.join(profile.path, name);
  File file(String repo) => File(p.join(repo, sample));

  String git(String at, List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: at, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$at $args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  void create(String repo, String branch, [String? admin]) {
    Directory(repo).createSync(recursive: true);
    if (admin != null) Directory(p.dirname(admin)).createSync(recursive: true);
    git(repo, [
      'init',
      '-q',
      '-b',
      branch,
      if (admin != null) '--separate-git-dir=$admin'
    ]);
    if (admin != null) {
      git(repo, [
        'config',
        'core.worktree',
        p.relative(repo, from: admin).replaceAll(p.separator, '/')
      ]);
    }
    git(repo, ['config', 'user.name', 'Alice']);
    git(repo, ['config', 'user.email', 'alice@example.invalid']);
    git(repo, ['config', 'core.autocrlf', 'false']);
    git(repo, ['config', 'commit.gpgsign', 'false']);
    file(repo).writeAsStringSync('$branch\n');
    git(repo, ['add', '--', sample]);
    git(repo, ['commit', '-qm', 'base']);
  }

  String head(String repo) => git(repo, ['rev-parse', 'HEAD']);
  String index(String repo) => git(repo, ['ls-files', '--stage', '-z']);
  void link(String repo, String name, String commit) {
    for (final key in ['path', 'url']) {
      git(repo, [
        'config',
        '-f',
        '.gitmodules',
        'submodule.$name.$key',
        key == 'path' ? name : './$name'
      ]);
    }
    if (name != 'pending') {
      git(repo, ['config', 'submodule.$name.url', './$name']);
    }
    git(repo, ['add', '.gitmodules']);
    git(repo, ['update-index', '--add', '--cacheinfo', '160000,$commit,$name']);
  }

  void settings({bool detect = true, bool ignore = false, int limit = 10}) {
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'scm.alwaysShowRepositories': true,
      'git.autoRepositoryDetection': false,
      'git.autorefresh': false,
      'git.detectSubmodules': detect,
      'git.ignoreSubmodules': ignore,
      'git.detectSubmodulesLimit': limit,
    }));
  }

  Finder key(String key) => find.byKey(ValueKey(key));
  Finder row(String dir) => find.byKey(ValueKey(('git-repository', dir)));
  Finder module(String dir) => find.byKey(ValueKey(('git-submodule', dir)));
  final openChild = key('git-open-submodule-w-child');
  final input = key('commit-input');
  String message() => tester.widget<TextField>(input).controller!.text;
  Object? getContext(String key) => commands.context[key];
  bool active(String branch) =>
      getContext('scmActiveRepositoryBranchName') == branch &&
      getContext('gitRepositoryAvailable') == true &&
      getContext('git.statusPending') != true &&
      input.evaluate().isNotEmpty;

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

  Future<void> run(String command, [String? dir]) async {
    var done = false;
    final future = commands
        .execute(command, arguments: dir)
        .whenComplete(() => done = true);
    await until(() => done, command);
    expect(await future, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> tap(Finder target, String branch) async {
    await until(() => target.evaluate().isNotEmpty, 'target $branch');
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(target);
    await tester.pump();
    await until(() => active(branch), branch);
  }

  Future<void> mount(WidgetTester owner, {int limit = 10}) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-submodule-ui-');
    final dir = temp.resolveSymbolicLinksSync();
    profile = Directory(p.join(dir, 'profile'))..createSync();
    root = p.join(dir, 'repo');
    child = p.join(root, 'child');
    pending = p.join(root, 'pending');
    deep = p.join(child, 'deep');
    other = p.join(dir, 'other');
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
    final admin = p.join(root, '.git', 'modules', 'child');
    create(root, 'main');
    create(other, 'separate');
    create(child, 'feature', admin);
    create(deep, 'inner', p.join(admin, 'modules', 'deep'));
    Directory(pending).createSync();
    link(child, 'deep', head(deep));
    git(child, ['commit', '-qm', 'nested']);
    link(root, 'pending', head(child));
    link(root, 'child', head(child));
    git(root, ['commit', '-qm', 'links']);
    file(child).writeAsStringSync('next\n');
    git(child, ['commit', '-qam', 'advance child']);
    for (final at in [root, child, deep]) {
      file(at).writeAsStringSync('\uFEFF${p.basename(at)} 😀\r\n');
    }
    settings(limit: limit);
    final manifest = File(p.join(dir, 'modules.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': root},
          {'path': other}
        ]
      }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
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
    await until(() => active('main') && openChild.evaluate().isNotEmpty,
        'parent gitlink');
  }

  testWidgets(
      'gitlink opens the child, isolates writes and refreshes, and retires descendants with the workspace root',
      (owner) async {
    await mount(owner);
    expect(getContext('gitOpenRepositoryCount'), 4);
    expect(row(pending), findsNothing);
    expect(module(child), findsOneWidget);
    expect(module(deep), findsOneWidget);
    expect(module(other), findsNothing);
    final original = index(root), inner = index(deep);
    final old = tester.widget<GitChangesList>(find.byType(GitChangesList));
    await tester.enterText(input, 'parent draft');
    await tap(openChild, 'feature');
    expect(message(), isEmpty);
    expect(key('git-w-deep'), findsOneWidget);
    await tester.enterText(input, 'child draft');
    final before = index(child);
    await old.onStage(sample);
    expect(index(child), before);
    expect(index(root), original);
    await tap(key('git-action-w-$sample'), 'feature');
    await until(
        () => key('git-s-$sample').evaluate().isNotEmpty, 'stage child');
    expect(index(child), isNot(before));
    expect(index(root), original);
    expect(index(deep), inner);
    final staged = index(child);
    await tap(row(deep), 'inner');
    expect(key('git-w-$sample'), findsOneWidget);
    await run('git.openRepository', pending);
    expect(active('inner'), isTrue);
    expect(notices.items.any((n) => n.message.contains('未初始化')), isTrue);
    await tap(row(root), 'main');
    expect(message(), 'parent draft');
    await tap(key('git-action-w-child'), 'main');
    await until(
        () => key('git-s-child').evaluate().isNotEmpty, 'stage gitlink');
    expect(index(root), contains('160000 ${head(child)} 0\tchild\x00'));
    expect(git(root, ['diff', '--cached', '--name-only']), 'child');
    expect(index(child), staged);
    expect(index(deep), inner);
    await tap(key('git-action-s-child'), 'main');
    await until(() => key('git-s-child').evaluate().isEmpty && active('main'),
        'unstage gitlink');
    expect(index(root), original);
    expect(index(child), staged);
    expect(index(deep), inner);
    await tap(row(child), 'feature');
    expect(message(), 'child draft');
    final marker = File(p.join(deep, '.git'));
    final bytes = marker.readAsBytesSync();
    marker.deleteSync();
    await run('git.refresh');
    expect(row(deep), findsNothing);
    expect(getContext('gitOpenRepositoryCount'), 3);
    marker.writeAsBytesSync(bytes);
    await run('git.refresh');
    expect(module(deep), findsOneWidget);
    await run('removeRootFolder', root);
    await until(
        () => active('separate') && getContext('gitOpenRepositoryCount') == 1,
        'remove parent');
    for (final at in [root, child, deep]) {
      expect(row(at), findsNothing);
    }
    await run('git.refresh');
    expect(getContext('gitOpenRepositoryCount'), 1);
    expect(index(child), staged);
    expect(index(deep), inner);
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets(
      'uninitialized slot consumes the limit, manual open bypasses detection and ignore affects status alone',
      (owner) async {
    await mount(owner, limit: 1);
    expect(getContext('gitOpenRepositoryCount'), 2);
    expect(row(child), findsNothing);
    expect(
        notices.items
            .any((n) => n.message.contains('git.detectSubmodulesLimit')),
        isTrue);
    final original = index(root);
    settings(detect: false, ignore: true);
    await until(() => active('main') && key('git-w-child').evaluate().isEmpty,
        'ignore parent');
    expect(key('git-w-$sample'), findsOneWidget);
    await run('git.openRepository', child);
    await until(() => active('feature'), 'manual child');
    expect(module(child), findsOneWidget);
    expect(row(deep), findsNothing);
    expect(key('git-w-$sample'), findsOneWidget);
    expect(key('git-w-deep'), findsNothing);
    settings(detect: false);
    await until(
        () => active('feature') && key('git-w-deep').evaluate().isNotEmpty,
        'resource setting reload');
    expect(getContext('gitOpenRepositoryCount'), 3);
    await run('git.close', child);
    await until(() => active('main') && openChild.evaluate().isNotEmpty,
        'closed manual child');
    expect(row(child), findsNothing);
    settings(ignore: true);
    await until(() => active('main') && openChild.evaluate().isEmpty,
        'enable auto detection');
    await run('git.reopenClosedRepositories', child);
    await until(() => active('feature') && module(deep).evaluate().isNotEmpty,
        'reopen');
    await run('git.closeOtherRepositories', child);
    await until(
        () => active('feature') && getContext('gitOpenRepositoryCount') == 1,
        'retain child');
    expect(row(root), findsNothing);
    expect(index(root), original);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
