import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_branch_actions.dart';
import 'package:alula_app/git/git_graph_pane.dart';
import 'package:alula_app/git/git_working_sets.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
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

void main() {
  setUpAll(mockNativeDragDrop);
  test(
      'protection follows slash-separated local names and ignores empty patterns',
      () {
    final rules = GitBranchProtection([' ', ' main ', 'release/*', 'team/**']);
    expect(rules.matches('Main'), isFalse);
    expect(rules.matches('main'), isTrue);
    expect(rules.matches('release/v1'), isTrue);
    expect(rules.matches('release/x/y'), isFalse);
    expect(rules.matches('team/x/y'), isTrue);
    expect(GitBranchProtection('other').matches('other'), isTrue);
  });
  test('moving and retiring a working set preserves other repositories', () {
    final sets = GitWorkingSets();
    final a = p.absolute('a'), b = p.absolute('b');
    sets.save(
        a, 'old', [(path: p.join(a, 'file'), group: 'one', active: true)]);
    sets.save(b, 'old', []);
    sets.moveBranch(a, 'old', 'new');
    expect(sets.read(a, 'old'), isNull);
    expect(sets.read(a, 'new')!.single.path, p.join(a, 'file'));
    sets.moveBranch(a, 'new', null);
    expect(sets.read(a, 'new'), isNull);
    expect(sets.read(b, 'old'), isEmpty);
  });
  late Directory profile, root;
  late String base, head, topic;
  late CommandService commands;
  late WidgetTester tester;
  String path(String name) => p.join(profile.path, name);

  String git(List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Alice',
          '-c',
          'user.email=a@example.invalid',
          '-c',
          'commit.gpgsign=false',
          '-c',
          'tag.gpgSign=false',
          '-c',
          'core.autocrlf=false',
          ...args
        ],
        workingDirectory: root.path,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String refs() =>
      git(['for-each-ref', '--format=%(refname) %(objectname) %(upstream)']);
  bool exists(String branch) =>
      git(['for-each-ref', '--format=%(refname)', 'refs/heads/$branch'])
          .isNotEmpty;

  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-manage-ui-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(path('repo'))..createSync();
    git(['init', '-q', '-b', 'main']);
    File(p.join(root.path, '中文 😀.txt'))
        .writeAsStringSync('\uFEFFfirst 👩‍💻\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    base = git(['rev-parse', 'HEAD']);
    git(['branch', '--no-track', 'stable']);
    git(['commit', '--allow-empty', '-qm', 'second']);
    head = git(['rev-parse', 'HEAD']);
    git(['remote', 'add', 'origin', path('local.git')]);
    git(['update-ref', 'refs/remotes/origin/demo', head]);
    git(['branch', '--set-upstream-to=origin/demo', 'main']);
    git(['tag', 'release']);
    topic = git(['commit-tree', 'HEAD^{tree}', '-p', head, '-m', 'unmerged']);
    git(['branch', '--no-track', 'topic', topic]);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.branchProtection': ['main', 'topic*'],
      'git.checkoutType': ['tags'],
    }));
  });

  Finder key<T>(T value) => find.byKey(ValueKey<T>(value));
  Finder active(String branch) => find.descendant(
      of: key('git-browse-references'), matching: find.text(branch));
  Future<void> wait(bool Function() done, String label) async {
    for (var i = 0; i < 300; i++) {
      if (done()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 90));
    }
    fail('timeout $label');
  }

  Future<void> until(Finder finder) => wait(
      () => finder.evaluate().isNotEmpty, finder.describeMatch(Plurality.one));
  Future<void> tap(Finder finder, {int buttons = kPrimaryButton}) async {
    await until(finder);
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(finder, buttons: buttons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  bool idle() {
    final graph = find.byType(GitGraphPane);
    return graph.evaluate().isNotEmpty &&
        tester.widget<GitGraphPane>(graph).isWriting?.call() != true;
  }

  Future<void> openWorkbench(WidgetTester owner) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
    });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (s) => commands = s)));
    await tester.pump(const Duration(milliseconds: 500));
    await commands.execute('workbench.view.scm');
    await until(active('main'));
  }

  testWidgets(
      'rename preselects the protected current branch and preserves tracking after refresh',
      (owner) async {
    await openWorkbench(owner);
    final original = refs(), input = key('git-branch-name');
    unawaited(commands.execute('git.renameBranch'));
    await until(input);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<TextField>(input).controller!.text, 'main');
    expect(find.textContaining('受保护'), findsWidgets);
    await tester.enterText(input, 'stable');
    await tap(key('git-branch-create'));
    expect(find.textContaining('已存在'), findsWidgets);
    await tap(find.text('取消'));
    expect(refs(), original);
    unawaited(commands.execute('git.renameBranch'));
    await until(input);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(input, 'dev/new name');
    await tap(key('git-branch-create'));
    await until(active('dev/new-name'));
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/dev/new-name');
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['rev-parse', '--symbolic-full-name', '@{u}']),
        'refs/remotes/origin/demo');
    expect(exists('main'), isFalse);
  });

  testWidgets(
      'delete picker only lists other local branches and graph removes a merged branch directly',
      (owner) async {
    git(['branch', '--no-track', 'origin/demo']);
    await openWorkbench(owner);
    final original = refs();
    unawaited(commands.execute('git.deleteBranch'));
    await until(key('qi-stable'));
    expect(key('qi-topic'), findsOneWidget);
    for (final excluded in ['main', 'release', 'origin/demo']) {
      expect(key('qi-$excluded'), findsNothing);
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(refs(), original);
    await tap(key('git-graph-$base'), buttons: kSecondaryMouseButton);
    await tap(find.text('删除分支 stable'));
    await wait(() => idle() && !exists('stable'), 'merged branch removed');
    expect(key('git-branch-delete-confirm'), findsNothing);
    expect(key('git-branch-unmerged-confirm'), findsNothing);
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['rev-parse', 'topic']), topic);
  });

  Future<void> requestDelete() async {
    await tap(key('git-browse-references'));
    await tap(key(('git-ref-menu', 'refs/heads/topic')));
    await tap(find.text('删除分支…'));
    await until(key('git-branch-delete-confirm'));
    expect(find.textContaining('受保护'), findsWidgets);
    expect(key('git-branch-unmerged-confirm'), findsNothing);
  }

  testWidgets(
      'repository deletion asks twice for an unmerged protected branch and honours both cancellations',
      (owner) async {
    await openWorkbench(owner);
    final original = refs();
    await requestDelete();
    await tap(find.text('取消'));
    expect(refs(), original);
    await requestDelete();
    await tap(key('git-branch-delete-accept'));
    await until(key('git-branch-unmerged-confirm'));
    await tap(find.text('取消'));
    await wait(idle, 'cancelled write');
    expect(refs(), original);
  });

  testWidgets(
      'repository removes the selected branch only after force confirmation',
      (owner) async {
    await openWorkbench(owner);
    await requestDelete();
    await tap(key('git-branch-delete-accept'));
    await tap(key('git-branch-unmerged-accept'));
    await wait(() => idle() && !exists('topic'), 'unmerged branch removed');
    expect(git(['rev-parse', 'stable']), base);
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['status', '--porcelain']), isEmpty);
  });
}
