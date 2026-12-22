import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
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

  test('allow-empty in the Git editor still rejects a blank message', () async {
    final temp = Directory.systemTemp.createTempSync('alula empty editor ');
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
    Future<void> commit(String text) => client.commitInEditor(
        verbose: false,
        requireUserConfig: true,
        allowEmpty: true,
        edit: (_) async => text);
    await commit('标题😀\r\n\r\n正文\r\n');
    final head = git(['rev-parse', 'HEAD']);
    expect(git(['log', '-1', '--format=%B']), '标题😀\n\n正文\n\n');
    expect(git(['ls-tree', 'HEAD']), isEmpty);
    await expectLater(commit('  \n '), throwsA(isA<GitError>()));
    expect(git(['rev-parse', 'HEAD']), head);
    expect(File(p.join(root, '.git', 'index.lock')).existsSync(), isFalse);
  });

  testWidgets(
      'explicit empty commits use only the confirmed index and require a message',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-empty-');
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
    final settings = File(path('settings.json'))
      ..writeAsStringSync(jsonEncode({
        'security.workspace.trust.enabled': false,
        'git.autorefresh': false,
        'git.enableSmartCommit': true,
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
    const empty = 'git.commitEmpty';
    const yes = 'git-empty-proceed';
    const cancel = 'git-empty-cancel';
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
        if (name == 'git-empty-message-accept') {
          await tester.enterText(key('git-empty-message'), 'concurrent change');
          await tester.pumpAndSettle();
        }
        during?.call();
        await tester.tap(key(name));
        await tester.pump();
      }
      await until(() => done, cmd);
      await pending;
      await tester.pumpAndSettle();
    }

    expect(commands.isEnabled(empty), isTrue);
    expect(commands.isEnabled('git.commitEmptyNoVerify'), isFalse);
    await enter('初始 😀');
    await run(empty, [cancel]);
    expect(draft(), '初始 😀');
    git(['rev-parse', '--verify', '--quiet', 'HEAD'], exit: 1);
    await run(empty, [yes]);
    expect(draft(), isEmpty);
    expect(git(['log', '-1', '--format=%P']).trim(), isEmpty);
    expect(git(['ls-tree', 'HEAD']), isEmpty);
    final initial = head(), original = tree();

    await enter('clean');
    await run('git.commit', [cancel]);
    expect(draft(), 'clean');
    expect(head(), initial);
    await run('git.commit', [yes]);
    expect(git(['rev-parse', 'HEAD^']).trim(), initial);
    expect(tree(), original);

    file.writeAsStringSync('base\n');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    final parent = head(), baseTree = tree();
    file.writeAsStringSync('dirty\n');
    final extra = File(p.join(root.path, 'extra.txt'))
      ..writeAsStringSync('extra\n');
    await run('git.refresh', []);
    await enter('empty');
    await run(empty, ['git-empty-remember']);
    expect(git(['rev-parse', 'HEAD^']).trim(), parent);
    expect(tree(), baseTree);
    expect(git(['show', ':tracked.txt']), 'base\n');
    expect(file.readAsStringSync(), 'dirty\n');
    expect(extra.readAsStringSync(), 'extra\n');
    expect(jsonDecode(settings.readAsStringSync())['git.confirmEmptyCommits'],
        false);
    final clean = head();
    await enter('  \n ');
    await run(empty, []);
    expect(draft(), '  \n ');
    expect(head(), clean);

    await enter('');
    await run(empty, ['git-empty-message-cancel']);
    expect(head(), clean);
    await enter('only index');
    git(['add', '--', 'tracked.txt']);
    file.writeAsStringSync('worktree\n');
    await run('git.refresh', []);
    await run(empty, []);
    expect(git(['rev-parse', 'HEAD^']).trim(), clean);
    expect(git(['show', 'HEAD:tracked.txt']), 'dirty\n');
    expect(git(['status', '--porcelain', '-z']),
        ' M tracked.txt\x00?? extra.txt\x00');
    final last = head();
    // Change the index while the message prompt is open.
    await enter('');
    await run(empty, ['git-empty-message-accept'], during: () {
      git(['add', '--', 'tracked.txt']);
    });
    expect(head(), last);
    expect(draft(), 'concurrent change');
    expect(git(['show', ':tracked.txt']), 'worktree\n');
    expect(File(p.join(root.path, '.git', 'index.lock')).existsSync(), isFalse);
  });
}
