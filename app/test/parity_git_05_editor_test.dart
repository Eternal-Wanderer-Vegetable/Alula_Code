import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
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

  test('a supervised Git editor waits, discards and retires on runner close',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula commit editor ');
    final root = temp.resolveSymbolicLinksSync();
    addTearDown(() => temp.deleteSync(recursive: true));
    String git(List<String> args) {
      final p = Process.runSync('git', args,
          workingDirectory: root, stdoutEncoding: utf8);
      expect(p.exitCode, 0, reason: p.stderr.toString());
      return p.stdout as String;
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    final file = File(p.join(root, '文 件.txt'))..writeAsStringSync('one\n');
    git(['add', '.']);
    final runner = AlulaGitRunner(AlulaCore.load());
    final client = GitCli(root: root, commands: runner);
    await client.commitInEditor(
        verbose: true,
        requireUserConfig: true,
        edit: (text) async {
          expect(text, contains('diff --git'));
          expect(text, contains('+one'));
          return '\ufeff标题😀\r\n\r\n# comment\r\n正文\r\n$text';
        });
    final commit = git(['rev-parse', 'HEAD']);
    final message = git(['log', '-1', '--format=%B']);
    expect(message, contains('标题😀\n\n正文'));
    expect(message, isNot(contains('diff --git')));
    file.writeAsStringSync('two\n');
    git(['add', '.']);
    final cancel = throwsA(
        isA<GitRunFailure>().having((e) => e.status, 'status', 'cancelled'));
    await expectLater(
        client.commitInEditor(
            verbose: false,
            requireUserConfig: true,
            edit: (text) async {
              expect(text, isNot(contains('diff --git')));
              return null;
            }),
        cancel);
    final messageFile = File(p.join(root, '.git', 'COMMIT_EDITMSG'));
    await expectLater(
        client.commitInEditor(
            verbose: false,
            requireUserConfig: true,
            edit: (text) async {
              messageFile.writeAsStringSync('other process\n');
              return 'stale reply';
            }),
        throwsA(isA<GitError>()));
    expect(messageFile.readAsStringSync(), 'other process\n');
    expect(git(['rev-parse', 'HEAD']), commit);
    final ready = Completer<void>();
    final answer = Completer<String?>();
    final waiting = client.commitInEditor(
        verbose: false,
        requireUserConfig: true,
        edit: (text) {
          ready.complete();
          return answer.future;
        });
    final check = expectLater(waiting, cancel);
    await ready.future.timeout(const Duration(seconds: 15));
    runner.close();
    answer.complete('late');
    await check;
    expect(git(['rev-parse', 'HEAD']), commit);
    expect(git(['show', ':文 件.txt']), 'two\n');
    expect(File(p.join(root, '.git', 'index.lock')).existsSync(), isFalse);
  });

  testWidgets('the real Git message tab saves, accepts, discards and closes',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-commit-');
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

    const name = 'sample 文件.txt';
    final root = Directory(path('repo'))..createSync();
    final file = File(p.join(root.path, name));
    String git(List<String> args, {int exit = 0}) {
      final r = Process.runSync('git', args,
          workingDirectory: root.path, stdoutEncoding: utf8);
      expect(r.exitCode, exit, reason: '$args ${r.stderr}');
      return r.stdout as String;
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgsign', 'false']);

    file.writeAsStringSync('base\n');
    git(['add', '--', name]);
    git(['commit', '-qm', 'base']);
    file.writeAsStringSync('work\n');
    git(['add', '--', name]);
    File(p.join(root.path, '.git', 'template.txt'))
        .writeAsStringSync('标题 😀\n\n# 模板说明\n正文\n'.replaceAll('\n', '\r\n'));
    git(['config', 'commit.template', '.git/template.txt']);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'git.autorefresh': false,
      'git.verboseCommit': true,
      'security.workspace.trust.enabled': false,
    }));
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
      fail('$reason ${center.items.map((n) => n.message)}');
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

    final editor = find.byType(RustTextInputField);
    String buffer() =>
        tester.state<RustTextInputFieldState>(editor).editingValue.text;
    String head() => git(['rev-parse', 'HEAD']);
    const accept = 'git.commitMessageAccept',
        discard = 'git.commitMessageDiscard';
    bool finished = false;
    late Future<Object?> pending;
    Future<void> start() async {
      await tester.enterText(input, '');
      await tester.pump();
      finished = false;
      pending =
          commands.execute('git.commit').then<Object?>((_) => finished = true);
      await until(() => key(accept).evaluate().isNotEmpty, 'message editor');
      await tester.pumpAndSettle();
      expect(commands.isEnabled(accept), isTrue);
      expect(finished, isFalse);
      expect(buffer(), contains('# 模板说明'));
      expect(buffer(), contains('diff --git'));
    }

    Future<void> finish(String cmd) async {
      final close = commands.execute(cmd);
      await until(() => finished, 'finish $cmd');
      await close;
      await pending;
      await tester.pumpAndSettle();
      expect(key(accept), findsNothing);
      expect(commands.isEnabled(accept), isFalse);
      expect(draft(), isEmpty);
      expect(
          File(p.join(root.path, '.git', 'index.lock')).existsSync(), isFalse);
    }

    final base = head();
    await until(() => draft().contains('标题'), 'template');
    await start();
    await tester.enterText(editor, 'discarded');
    await tester.pump();
    await finish(discard);
    expect(head(), base);
    await start();
    await finish('workbench.action.closeActiveEditor');
    expect(head(), base);
    await start();
    await tester.enterText(editor, 'new 😀\n\n# remove\nbody\n\n${buffer()}');
    await tester.pump();
    await commands.execute('workbench.action.files.save');
    await tester.pump(const Duration(seconds: 1));
    expect(finished, isFalse);
    expect(head(), base);
    expect(File(path('session.json')).readAsStringSync(),
        isNot(contains('diff --git')));
    await finish(accept);
    expect(
        git(['log', '-1', '--format=%B']), 'new 😀\n\nbody\n\n标题 😀\n\n正文\n\n');
    expect(git(['rev-parse', 'HEAD^']), base);
    expect(git(['status', '--porcelain']), isEmpty);
  });
}
