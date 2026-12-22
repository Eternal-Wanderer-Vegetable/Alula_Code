import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  test('identity policy only changes commit options', () async {
    final calls = <List<String>>[];
    final git = GitCli(
        root: Directory.current.path,
        runner: (executable, args, {workingDirectory}) async {
          calls.add(args);
          return ProcessResult(1, 0, '', '');
        });
    await git.commit('提交😀', requireUserConfig: true);
    await git.commit('another', requireUserConfig: false);
    await git.commit('尾注', signOff: true, requireUserConfig: true);
    await git.commit('尾注', signOff: true);
    await git.commit('签名', signCommit: true);
    await git.commit('签名和尾注',
        requireUserConfig: true, signCommit: true, signOff: true);
    expect(calls, [
      ['-c', 'user.useConfigOnly=true', 'commit', '-m', '提交😀'],
      ['commit', '-m', 'another'],
      ['-c', 'user.useConfigOnly=true', 'commit', '--signoff', '-m', '尾注'],
      ['commit', '--signoff', '-m', '尾注'],
      ['commit', '-S', '-m', '签名'],
      ['-c', 'user.useConfigOnly=true', 'commit', '-S', '--signoff', '-m', '签名和尾注'],
    ]);
  });

  testWidgets('sign-off respects the index, retries and Git trailer order',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-signoff-');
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
    final lock = File(p.join(root.path, '.git', 'index.lock'));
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
    const base = 'one\nbase\ntail\n';
    file.writeAsStringSync(base);
    git(['add', '--', name]);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'git.autorefresh': false,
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
    Future<void> run(Future<Object?> pending) async {
      var done = false;
      final result = pending.whenComplete(() => done = true);
      await until(() => done, 'sign-off');
      await result;
      await tester.pumpAndSettle();
    }

    const trailer = 'Signed-off-by: 张三 <fixture@example.invalid>';
    const message = '主题 😀\n\n多段正文\n\n$trailer';
    const review = 'Reviewed-by: 李四 <li@example.invalid>';
    void check(String expected, String blob) {
      expect(git(['log', '-1', '--format=%B']), '$expected\n\n');
      expect(git(['cat-file', 'commit', 'HEAD']), isNot(contains('\ngpgsig')));
      expect(git(['show', 'HEAD:$name']), blob);
      expect(draft(), isEmpty);
    }

    file.writeAsStringSync('unstaged\n');
    await run(commands.execute('git.refresh'));
    await tester.enterText(input, message);
    await tester.pump();
    lock.createSync();
    await run(commands.execute('git.commitStagedSigned'));
    expect(draft(), message);
    final n = center.items.singleWhere((n) =>
        n.actions.any((action) => action.label == '重试提交'));
    lock.deleteSync();
    await run(center.runPrimaryAction(n, n.actions.last));
    check(message, base);
    expect(git(['status', '--porcelain', '-z']), ' M $name\x00');

    await tester.enterText(input, '$message\n$review');
    await tester.pump();
    await run(commands.execute('git.commitAllSigned'));
    check('$message\n$review\n$trailer', 'unstaged\n');

    file.writeAsStringSync('locked\n');
    git(['add', '--', name]);
    await run(commands.execute('git.refresh'));
    await tester.enterText(input, '重试保留尾注');
    await tester.pump();
    lock.createSync();
    await run(commands.execute('git.commitSigned'));
    expect(draft(), '重试保留尾注');
    final retry = center.items.singleWhere((n) =>
        n.actions.any((action) => action.label == '重试提交'));
    lock.deleteSync();
    await run(center.runPrimaryAction(retry, retry.actions.last));
    check('重试保留尾注\n\n$trailer', 'locked\n');
  });

  testWidgets(
      'first and partial commits, rejected writes and dirty index paths',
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
    final lock = File(p.join(root.path, '.git', 'index.lock'));
    String git(List<String> args, {int exit = 0}) {
      final r = Process.runSync('git', args,
          workingDirectory: root.path, stdoutEncoding: utf8);
      expect(r.exitCode, exit, reason: '$args ${r.stderr}');
      return r.stdout as String;
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', '']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgsign', 'false']);
    const base = 'one\nbase\ntail\n';
    file.writeAsStringSync(base);
    git(['add', '--', name]);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'git.autorefresh': false,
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

    await until(
        () => key('explorer-node:${file.path}').evaluate().isNotEmpty, 'file');
    await tester.tap(key('explorer-node:${file.path}'));
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    await until(() => editor.evaluate().isNotEmpty, 'editor');
    await commands.execute('workbench.view.scm');
    final input = key('commit-input');
    await until(() => input.evaluate().isNotEmpty, 'input');

    String draft() => tester.widget<TextField>(input).controller!.text;
    String buffer() =>
        tester.state<RustTextInputFieldState>(editor).editingValue.text;
    String head() => git(['rev-parse', 'HEAD']).trim();
    String index() => git(['ls-files', '--stage', '-z']);
    const normal = 'git.commit', staged = 'git.commitStaged';
    Future<void> run(String command,
        {String? message,
        String? choice,
        bool twice = false,
        void Function()? during}) async {
      if (message != null) {
        await tester.enterText(input, message);
        await tester.pump();
      }
      var done = false;
      final pending = commands.execute(command).whenComplete(() => done = true);
      if (twice) unawaited(commands.execute(command));
      if (choice != null) {
        final button = key('git-commit-$choice');
        await until(() => button.evaluate().isNotEmpty, 'prompt $choice');
        await tester.pumpAndSettle();
        during?.call();
        await tester.tap(button);
      }
      await until(() => done, command);
      await pending;
      await tester.pumpAndSettle();
    }

    void check(String parent, String tree, String message, String content) {
      expect(git(['log', '-1', '--format=%P']).trim(), parent);
      expect(git(['rev-parse', 'HEAD^{tree}']).trim(), tree);
      expect(git(['log', '-1', '--format=%an <%ae>']).trim(),
          'SCM Fixture <fixture@example.invalid>');
      expect(git(['log', '-1', '--format=%B']), '$message\n\n');
      expect(git(['show', 'HEAD:$name']), content);
      expect(git(['show', ':$name']), content);
      expect(draft(), isEmpty);
    }

    const first = '初始提交😀\n\n正文';
    final original = index();
    await run(normal, message: first);
    expect(center.items.any((n) => n.message.contains('user.name')), isTrue);
    expect(draft(), first);
    expect(index(), original);
    expect(git(['rev-parse', '--verify', '--quiet', 'HEAD'], exit: 1), isEmpty);
    git(['config', 'user.name', 'SCM Fixture']);
    final firstTree = git(['write-tree']).trim();
    await run(normal);
    check('', firstTree, first, base);
    final initial = head();

    const part = 'one\nstaged\ntail\n', work = '${part}working only\n';
    file.writeAsStringSync(part);
    git(['add', '--', name]);
    final partialTree = git(['write-tree']).trim();
    file.writeAsStringSync(work);
    await run('git.refresh');
    final before = index();
    lock.createSync(exclusive: true);
    await run(staged, message: '仅提交暂存');
    expect(center.items.any((n) => n.message.contains('index.lock')), isTrue);
    expect(head(), initial);
    expect(index(), before);
    expect(draft(), '仅提交暂存');
    lock.deleteSync();
    await run(staged, twice: true);
    check(initial, partialTree, '仅提交暂存', part);
    expect(git(['rev-list', '--count', 'HEAD']).trim(), '2');
    expect(git(['status', '--porcelain', '-z']), ' M $name\x00');
    expect(file.readAsStringSync(), work);
    final partial = head();
    await run(staged, message: 'no staged changes');
    expect(head(), partial);
    expect(draft(), 'no staged changes');

    git(['add', '--', name]);
    final workTree = git(['write-tree']).trim();
    await run('git.refresh');
    const edited = '${work}unsaved\n';
    await tester.enterText(editor, edited);
    await tester.pump();
    final untouched = index();
    await run(normal, message: '取消', choice: 'cancel');
    expect(head(), partial);
    expect(index(), untouched);
    expect(draft(), '取消');
    expect(file.readAsStringSync(), work);
    expect(buffer(), edited);
    await run(normal, message: '保留编辑', choice: 'index');
    check(partial, workTree, '保留编辑', work);
    expect(file.readAsStringSync(), work);
    expect(buffer(), edited);

    final previous = head();
    final blob = git(['rev-parse', 'HEAD^:$name']).trim();
    git(['update-index', '--cacheinfo', '100644', blob, name]);
    await run('git.refresh');
    await run(staged,
        message: '保存提交',
        choice: 'index',
        during: () => git(['add', '--', name]));
    expect(head(), previous);
    expect(draft(), '保存提交');
    expect(buffer(), edited);
    expect(git(['show', ':$name']), work);
    git(['update-index', '--cacheinfo', '100644', blob, name]);
    await run('git.refresh');
    await run(staged, choice: 'save');
    expect(file.readAsStringSync(), edited);
    check(previous, git(['write-tree']).trim(), '保存提交', edited);
    expect(git(['status', '--porcelain', '-z']), isEmpty);
    expect(git(['rev-list', '--count', 'HEAD']).trim(), '4');
  });
}
