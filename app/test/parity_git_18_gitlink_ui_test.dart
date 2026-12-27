import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_change_editor.dart';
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
  late String root, child, a, b, c;
  const local = '\uFEFF本地修改 😀\r\n';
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
    git(repo, ['config', 'submodule.$name.url', './$name']);
    git(repo, ['add', '.gitmodules']);
    git(repo, ['update-index', '--add', '--cacheinfo', '160000,$commit,$name']);
  }

  void point(String oid) =>
      git(root, ['update-index', '--add', '--cacheinfo', '160000,$oid,alpha']);
  Finder key(String id) => find.byKey(ValueKey(id));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  String patch() => visible('git-change-single')
      ? tester.widget<SelectableText>(key('git-change-single')).data!
      : '';
  int revision() =>
      tester.widget<GitChangesList>(find.byType(GitChangesList)).batchRevision;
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

  Future<void> mount(WidgetTester owner,
      {bool mixed = false, bool ordinary = false}) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-gitlink-ui-');
    final dir = temp.resolveSymbolicLinksSync();
    profile = Directory(p.join(dir, 'profile'))..createSync();
    root = p.join(dir, 'repo');
    child = p.join(root, 'alpha');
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
    final admin = p.join(root, '.git', 'modules', 'alpha');
    create(root, 'main');
    create(child, 'feature', admin);
    a = head(child);
    link(root, 'alpha', a);
    git(root, ['commit', '-qm', 'link']);
    file(child).writeAsStringSync('B\n');
    git(child, ['commit', '-qam', 'second']);
    b = head(child);
    if (mixed) point(b);
    file(child).writeAsStringSync('C\n');
    git(child, ['commit', '-qam', 'third']);
    c = head(child);
    if (ordinary) file(root).writeAsStringSync('edit\n');
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'scm.alwaysShowRepositories': true,
      'git.autoRepositoryDetection': false,
      'git.autorefresh': false,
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
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await run('workbench.scm.repositories.focus');
    await until(
        () => visible('git-w-alpha') && visible('git-discard-alpha'), 'parent');
  }

  Future<void> confirmTarget(String target) async {
    await tap('git-discard-alpha');
    await until(() => visible('git-discard-module-alpha'), 'confirm');
    final text =
        tester.widget<SelectableText>(key('git-discard-module-alpha')).data!;
    expect(text, contains('当前    $c'));
    expect(text, contains('目标    $target'));
  }

  Future<void> failure(String reason) async {
    await until(
        () => find.textContaining('项需核对').evaluate().isNotEmpty, 'failure');
    expect(find.textContaining(reason), findsOneWidget);
    expect(key('git-discard-confirm'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('关闭').last);
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets(
      'SCM gitlink separates index and working patches, cancel and then update only to the index',
      (owner) async {
    await mount(owner, mixed: true);
    final parent = index(root), before = index(child);
    await tap('git-s-alpha');
    await until(
        () => patch().contains('+Subproject commit $b'), 'staged patch');
    expect(patch(), contains('-Subproject commit $a'));
    expect(patch(), isNot(contains(c)));
    final editor = tester.widget<GitChangeEditor>(find.byType(GitChangeEditor));
    expect(editor.preview.left, isNull);
    expect(editor.preview.right.readOnly, isTrue);
    expect(editor.preview.right.uri.path, endsWith('/alpha.diff'));
    expect(jsonDecode(Uri.decodeComponent(editor.preview.right.uri.query)),
        {'path': child, 'ref': 'index', 'submoduleOf': root});
    await tap('git-w-alpha');
    await until(
        () => patch().contains('+Subproject commit $c'), 'working patch');
    expect(patch(), contains('-Subproject commit $b'));
    expect(patch(), isNot(contains(a)));
    expect(key('git-change-history'), findsOneWidget);
    await confirmTarget(b);
    await tap('git-discard-cancel');
    await tester.pumpAndSettle();
    expect(head(child), c);
    expect(index(child), before);
    expect(index(root), parent);
    await confirmTarget(b);
    final old = revision();
    await tap('git-discard-confirm');
    await until(() => revision() > old, 'refresh');
    expect(key('git-w-alpha'), findsNothing);
    expect(key('git-s-alpha'), findsOneWidget);
    await until(() => patch() == '当前没有子模块差异。', 'empty comparison');
    expect(head(child), b);
    expect(git(child, ['branch', '--show-current']), isEmpty);
    expect(file(child).readAsStringSync(), 'B\n');
    expect(git(child, ['status', '--porcelain']), isEmpty);
    expect(index(root), parent);
    expect(git(root, ['status', '--porcelain']), 'M  alpha');
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets(
      'external checkout refreshes the parent patch, dirty only and missing targets are visible',
      (owner) async {
    await mount(owner);
    final parent = index(root);
    await tap('git-w-alpha');
    await until(() => patch().contains('+Subproject commit $c'), 'original');
    git(root, ['submodule', 'update', '--', 'alpha']);
    await run('git.refresh');
    await until(() => patch() == '当前没有子模块差异。', 'external checkout');
    expect(key('git-w-alpha'), findsNothing);
    expect(head(child), a);
    file(child).writeAsStringSync(local);
    await run('git.refresh');
    await until(
        () => patch().contains('+Subproject commit $a-dirty'), 'dirty patch');
    expect(patch(), contains('-Subproject commit $a'));
    expect(patch(), isNot(contains('本地修改')));
    await tap('git-discard-alpha');
    await failure('存在本地修改');
    expect(index(root), parent);
    expect(file(child).readAsBytesSync(), utf8.encode(local));
    git(child, ['restore', '--', sample]);
    point(head(root));
    await run('git.refresh');
    await tap('git-discard-alpha');
    await failure('本地缺少');
    expect(head(child), a);
    expect(file(child).readAsStringSync(), 'feature\n');
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets(
      'a change during confirmation blocks checkout and a fresh mixed discard handles the file and gitlink',
      (owner) async {
    await mount(owner, ordinary: true);
    final parent = index(root), before = index(child);
    await confirmTarget(a);
    file(child).writeAsStringSync(local);
    await tap('git-discard-confirm');
    await failure('重新确认');
    expect(head(child), c);
    expect(index(child), before);
    expect(file(child).readAsBytesSync(), utf8.encode(local));
    expect(file(root).readAsStringSync(), 'edit\n');
    git(child, ['restore', '--', sample]);
    await run('git.refresh');
    await tap('scm-inline-git.cleanAll');
    await until(
        () => visible('git-discard-module-alpha'), 'mixed confirmation');
    final old = revision();
    await tap('git-discard-confirm');
    await until(() => revision() > old, 'mixed refresh');
    expect(file(root).readAsStringSync(), 'main\n');
    expect(index(root), parent);
    expect(head(child), a);
    expect(git(root, ['status', '--porcelain']), isEmpty);
    expect(git(child, ['status', '--porcelain']), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
