import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/git/git_cli.dart';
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

  test('an external HEAD update wins while the amend editor is open', () async {
    final temp = Directory.systemTemp.createTempSync('alula amend editor ');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = temp.resolveSymbolicLinksSync();
    String git(List<String> args) {
      final proc = Process.runSync('git', args,
          workingDirectory: root, stdoutEncoding: utf8);
      expect(proc.exitCode, 0, reason: proc.stderr.toString());
      return proc.stdout as String;
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    final client = GitCli(root: root, commands: runner);
    final file = File(p.join(root, 'tracked.txt'))..writeAsStringSync('base\n');
    git(['add', '.']);
    git(['commit', '-qm', 'original']);
    final old = git(['rev-parse', 'HEAD']).trim();
    file.writeAsStringSync('index\n');
    git(['add', '.']);
    file.writeAsStringSync('disk\n');
    final next =
        git(['commit-tree', 'HEAD^{tree}', '-p', old, '-m', 'external']).trim();
    var opened = false;
    await expectLater(
        client.commitInEditor(
            verbose: false,
            requireUserConfig: true,
            amend: true,
            edit: (text) async {
              expect(text, startsWith('original'));
              opened = true;
              git(['update-ref', 'HEAD', next, old]);
              return 'stale\n';
            }),
        throwsA(isA<GitError>()));
    expect(opened, isTrue);
    expect(git(['rev-parse', 'HEAD']).trim(), next);
    expect(git(['show', ':tracked.txt']), 'index\n');
    expect(file.readAsStringSync(), 'disk\n');
    expect(File(p.join(root, '.git', 'index.lock')).existsSync(), isFalse);
  });

  testWidgets(
      'amend binds author, parent, message and scope to the selected HEAD',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-amend-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });

    final root = Directory(path('repo'))..createSync();
    String git(List<String> args, {int exit = 0}) {
      final r = Process.runSync('git', args,
          workingDirectory: root.path, stdoutEncoding: utf8);
      expect(r.exitCode, exit, reason: '$args ${r.stderr}');
      return r.stdout as String;
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', '张三']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgsign', 'false']);
    final file = File(p.join(root.path, 'tracked.txt'));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.allowNoVerifyCommit': true,
      'git.useEditorAsCommitInput': false,
    }));
    String head() => git(['rev-parse', 'HEAD']).trim();
    String tree() => git(['rev-parse', 'HEAD^{tree}']).trim();
    late CommandService commands;
    final center = NotificationCenter()..setDoNotDisturb(true);
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 240; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(
          '$reason ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).take(40)} ${center.items.map((n) => n.message)}');
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: center,
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();

    await commands.execute('workbench.view.scm');
    final input = key('commit-input');
    await until(() => input.evaluate().isNotEmpty, 'input');
    String draft() => tester.widget<TextField>(input).controller!.text;
    Future<void> enter(String message) async {
      await tester.enterText(input, message);
      await tester.pump();
    }

    Future<void> run(String cmd, List<String> choices,
        {void Function()? during}) async {
      var done = false;
      final pending = commands.execute(cmd).whenComplete(() => done = true);
      for (final name in choices) {
        await until(() => done || key(name).evaluate().isNotEmpty, name);
        expect(key(name), findsOneWidget, reason: '$cmd $name');
        await tester.pumpAndSettle();
        during?.call();
        await tester.tap(key(name));
        await tester.pump();
      }
      await until(() => done, cmd);
      await pending;
      await tester.pumpAndSettle();
    }

    const normal = 'git.commitAmend', staged = 'git.commitStagedAmend';
    const all = 'git.commitAllAmend', bypass = 'git.commitAllAmendNoVerify';
    const cancel = 'git-no-verify-cancel', yes = 'git-no-verify-proceed';
    for (final command in GitAmend.values) {
      expect(commands.isEnabled(command.id), isTrue);
    }
    await enter('no head');
    await run(normal, []);
    git(['rev-parse', '--verify', '--quiet', 'HEAD'], exit: 1);
    expect(draft(), 'no head');
    expect(find.textContaining('没有可修订的提交'), findsOneWidget);

    void stage(String line) {
      file.writeAsStringSync('$line\n');
      git(['add', '--', 'tracked.txt']);
    }

    stage('parent');
    git(['commit', '-qm', 'base']);
    final parent = head();
    stage('old');
    const original = '原说明 😀\n\n正文';
    git([
      'commit',
      '-qm',
      original,
      '--author=Original <original@example.invalid>',
      '--date=2025-12-01T00:01:02Z'
    ]);
    final old = head();
    final author = git(['log', '-1', '--format=%an <%ae> %at']);
    final extra = File(p.join(root.path, 'new.txt'))
      ..writeAsStringSync('keep\n');
    stage('index');
    file.writeAsStringSync('disk\n');
    await run('git.refresh', []);
    await enter('');
    await run(normal, []);
    expect(head(), isNot(old));
    void check(String message, String selected) {
      expect(git(['log', '-1', '--format=%an <%ae> %at']), author);
      expect(git(['log', '-1', '--format=%P']).trim(), parent);
      expect(git(['log', '-1', '--format=%B']), '$message\n\n');
      expect(git(['show', 'HEAD:tracked.txt']), '$selected\n');
      expect(draft(), isEmpty);
    }

    check(original, 'index');
    final previous = tree();
    await enter('message only');
    await run(staged, []);
    expect(tree(), previous);
    check('message only', 'index');
    expect(git(['status', '--porcelain', '-z']),
        ' M tracked.txt\x00?? new.txt\x00');
    final amended = head();
    stage('partial');
    file.writeAsStringSync('disk\n');
    await run('git.refresh', []);
    final hook = File(p.join(root.path, '.git', 'hooks', 'pre-commit'))
      ..createSync(recursive: true);
    hook.writeAsStringSync('#!/bin/sh\nexit 1\n');
    if (!Platform.isWindows) {
      expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
    }
    await enter('blocked');
    await run(staged, []);
    expect(head(), amended);
    expect(draft(), 'blocked');
    expect(git(['show', ':tracked.txt']), 'partial\n');
    expect(file.readAsStringSync(), 'disk\n');
    await run(bypass, [cancel]);
    expect(head(), amended);
    expect(git(['status', '--porcelain', '-z']),
        'MM tracked.txt\x00?? new.txt\x00');
    expect(git(['show', ':tracked.txt']), 'partial\n');
    expect(extra.readAsStringSync(), 'keep\n');
    hook.deleteSync();
    await enter('all');
    await run(all, []);
    check('all', 'disk');
    expect(git(['show', 'HEAD:new.txt']), 'keep\n');
    expect(git(['status', '--porcelain']), isEmpty);

    stage('late index');
    file.writeAsStringSync('late work\n');
    await run('git.refresh', []);
    await enter('must not rewrite');
    final before = head();
    final moved =
        git(['commit-tree', 'HEAD^{tree}', '-p', before, '-m', 'external'])
            .trim();
    await run(bypass, [yes],
        during: () => git(['update-ref', 'HEAD', moved, before]));
    expect(head(), moved);
    expect(git(['show', ':tracked.txt']), 'late index\n');
    expect(file.readAsStringSync(), 'late work\n');
    expect(draft(), 'must not rewrite');
    expect(File(p.join(root.path, '.git', 'index.lock')).existsSync(), isFalse);
  });
}
