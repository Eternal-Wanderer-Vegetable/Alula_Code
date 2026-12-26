import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_branch_name.dart';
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
  late Directory profile, root;
  late GitCli cli;
  late GitCommitDetails reader;
  late String first, last;
  late File file;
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
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return (result.stdout as String).trimRight();
  }

  const remote = 'refs/remotes/origin/topic/part';
  const tag = 'refs/tags/release';
  String branch() => git(['symbolic-ref', '--short', 'HEAD']);
  String head() => git(['rev-parse', 'HEAD']);
  String branches() =>
      git(['for-each-ref', '--format=%(refname) %(objectname)', 'refs/heads']);
  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-branch-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(path('repo'))..createSync();
    git(['init', '-q', '-b', 'main']);
    file = File(p.join(root.path, '中文 😀.txt'))
      ..writeAsStringSync('\uFEFFfirst 👩‍💻\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    first = head();
    git(['remote', 'add', 'origin', path('local.git')]);
    git(['update-ref', remote, first]);
    git(['tag', '-a', 'release', '-m', 'tag']);
    file.writeAsStringSync('\uFEFFlast 👩‍💻\r\n');
    git(['commit', '-qam', 'last']);
    last = head();
    git(['branch', 'topic/part']);
    cli = GitCli(root: root.path);
    reader = GitCommitDetails(cli);
    addTearDown(reader.close);
  });
  Future<GitBranchStart> target([String? id]) async {
    final catalog = await reader.referenceCatalog();
    return (
      catalog: catalog,
      source:
          id == null ? null : catalog.rows.singleWhere((i) => i.ref.id == id)
    );
  }

  test(
      'checkout starts at HEAD, history, annotated tag and remote without tracking',
      () async {
    git(['config', 'branch.autoSetupMerge', 'always']);
    for (final (name, id, commit, expected) in [
      ('dev/current', null, null, last),
      ('dev/历史', null, first, first),
      ('dev/tag', tag, null, first),
      ('dev/local', 'refs/heads/topic/part', null, last),
      ('dev/remote', remote, null, first)
    ]) {
      await cli.createBranch(name, await target(id),
          history: commit, current: () => true);
      expect(branch(), name);
      expect(head(), expected);
      expect(git(['for-each-ref', '--format=%(upstream)', 'refs/heads/$name']),
          '');
      expect(git(['status', '--porcelain']), '');
    }
    expect(git(['rev-parse', 'refs/heads/main']), last);
    expect(file.readAsStringSync(), 'first 👩‍💻\r\n');
  });
  test(
      'invalid names, stale source, retired owner and local edits never reset an existing branch',
      () async {
    final original = branches();
    final index = git(['ls-files', '--stage']);
    final bytes = file.readAsBytesSync();
    final start = await target(remote);
    for (final name in [
      'main',
      'foo//bar',
      '@{-1}',
      '--force',
      'HEAD',
      'topic',
      'bad?name'
    ]) {
      await expectLater(cli.createBranch(name, start, current: () => true),
          throwsA(isA<GitError>()));
      expect(branches(), original, reason: name);
      expect(git(['ls-files', '--stage']), index, reason: name);
      expect(file.readAsBytesSync(), bytes, reason: name);
    }
    await expectLater(cli.createBranch('cancel', start, current: () => false),
        throwsA(isA<GitError>()));
    git(['update-ref', remote, last]);
    await expectLater(cli.createBranch('expired', start, current: () => true),
        throwsA(isA<GitError>()));
    file.writeAsStringSync('local changes');
    await expectLater(
        cli.createBranch('dirty', await target(tag), current: () => true),
        throwsA(isA<GitError>()));
    expect(file.readAsStringSync(), 'local changes');
    expect(branches(), original);
    expect(branch(), 'main');
    expect(head(), last);
    git(['checkout', '--detach', '-q', last]);
    await expectLater(
        cli.createBranch('expired-head', start, current: () => true),
        throwsA(isA<GitError>()));
    expect(branches(), original);
  });
  test(
      'defaults, whitespace, path conflicts, random segments and validation settings',
      () async {
    final catalog = await reader.referenceCatalog();
    final config = <String, Object?>{};
    GitBranchNames names() => GitBranchNames((key) => config[key], catalog);
    expect(names().suggest(), '');
    expect(names().normalize('  --one two..three.lock  '), 'one-two-three-');
    expect(names().conflict('topic'), isNotNull);
    config.addAll({
      'git.branchPrefix': 'dev/',
      'git.branchWhitespaceChar': '_',
      'git.branchValidationRegex': '^dev/',
      'git.branchRandomName.enable': true,
      'git.branchRandomName.dictionary': ['colors', 'animals', 'numbers']
    });
    final policy = names();
    expect(policy.suggest(), matches(RegExp(r'^dev/[a-z]+_[a-z]+_[0-9]{3}$')));
    expect(policy.normalize('dev/new branch'), 'dev/new_branch');
    expect(await policy.validatePattern('dev/new'), isNull);
    expect(await policy.validatePattern('other'), contains('匹配'));
    config['git.branchValidationRegex'] = '[';
    config['git.branchRandomName.dictionary'] = ['invalid'];
    expect(names().suggest(), 'dev/');
    expect(await names().validatePattern('dev/new'), contains('无效'));
  });
  testWidgets(
      'workbench commands preserve the start, validate names, cancel and refresh',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.branchPrefix': 'dev/',
      'git.branchWhitespaceChar': '_',
      'git.checkoutType': ['tags']
    }));
    late CommandService commands;
    Finder key<T>(T value) => find.byKey(ValueKey<T>(value));
    Future<void> until(Finder f, {bool visible = true}) async {
      for (var i = 0; i < 300; i++) {
        if (f.evaluate().isNotEmpty == visible) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 90));
      }
      fail('timeout ${f.describeMatch(Plurality.one)} visible=$visible');
    }

    Future<void> tap(Finder f, {int buttons = kPrimaryButton}) async {
      await until(f);
      await tester.ensureVisible(f);
      await tester.tap(f, buttons: buttons);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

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
    final input = key('git-branch-name'),
        create = key('git-branch-create'),
        picker = key('quick-input');
    final original = branches();
    await until(key('git-browse-references'));
    unawaited(commands.execute('git.branchFrom'));
    await until(picker);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    await until(picker, visible: false);
    await tap(key('git-graph-$first'), buttons: kSecondaryMouseButton);
    await tap(find.text('从此提交创建分支…'));
    await until(input);
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<TextField>(input).controller!.text, 'dev/');
    expect(find.text('起点 · $first'), findsOneWidget);
    await tap(find.text('取消'));
    expect(branches(), original);
    await tap(key('git-browse-references'));
    await tap(key(('git-ref-menu', tag)));
    await tap(find.text('从此引用创建分支…'));
    await until(input);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('起点 · $tag'), findsOneWidget);
    await tester.enterText(input, 'main');
    await tap(create);
    expect(find.textContaining('已存在'), findsWidgets);
    await tester.enterText(input, 'bad//name');
    await tap(create);
    await until(find.textContaining('Git 不接受'));
    expect(branches(), original);
    await tester.enterText(input, 'dev/from tag');
    await tester.pump();
    expect(find.textContaining('dev/from_tag'), findsWidgets);
    await tap(create);
    await until(find.descendant(
        of: key('git-browse-references'), matching: find.text('dev/from_tag')));
    expect(head(), first);
    expect(branch(), 'dev/from_tag');
    unawaited(commands.execute('git.branchFrom'));
    await until(picker);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)),
        'origin/topic');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(input);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('起点 · $remote'), findsOneWidget);
    await tester.enterText(input, 'dev/remote');
    await tap(create);
    await until(find.descendant(
        of: key('git-browse-references'), matching: find.text('dev/remote')));
    expect(branch(), 'dev/remote');
    expect(head(), first);
    expect(git(['rev-parse', 'main']), last);
  });
}
