import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_output_panel.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
      'interrupted push offers a read-only check and preserves edits on reopen',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-interrupt-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    final exe = path(Platform.isWindows ? 'fixture.exe' : 'fixture');
    final root = (Directory(path('client'))..createSync()).path;
    final bare = path('origin.git');
    final doc = File(p.join(root, 'draft.txt'));
    final mode = File(p.join(root, '.git', 'interrupt-mode'));
    final log = File(p.join(root, '.git', 'interrupt-log'));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    await tester.runAsync(() async {
      final build = await Process.run('rustc',
          ['../tools/vscode-parity/fixtures/git-20/interrupt.rs', '-o', exe]);
      expect(build.exitCode, 0, reason: build.stderr.toString());
    });
    String git(List<String> args, {String? cwd}) {
      final result = Process.runSync(
          'git',
          [
            '-c',
            'user.name=Test',
            '-c',
            'user.email=test@example.invalid',
            '-c',
            'commit.gpgSign=false',
            '-c',
            'core.autocrlf=false',
            ...args
          ],
          workingDirectory: cwd ?? root,
          environment: {
            'GIT_CONFIG_NOSYSTEM': '1',
            'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
            'GIT_ALLOW_PROTOCOL': 'file',
          });
      expect(result.exitCode, 0, reason: args.first);
      return (result.stdout as String).trimRight();
    }

    git(['init', '-qb', 'main']);
    doc.writeAsStringSync('seed\n');
    git(['add', '--', 'draft.txt']);
    git(['commit', '-qm', 'base']);
    final base = git(['rev-parse', 'HEAD']);
    git(['clone', '--bare', '--no-hardlinks', root, bare]);
    git(['remote', 'add', 'origin', bare]);
    git(['update-ref', 'refs/remotes/origin/main', base]);
    git(['branch', '--set-upstream-to=origin/main', 'main']);
    git(['commit', '--allow-empty', '-qm', 'outgoing']);
    final tip = git(['rev-parse', 'HEAD']);
    const bytes = '\uFEFF磁盘 👩‍💻\r\n';
    doc.writeAsBytesSync(utf8.encode(bytes));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'git.path': exe,
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false,
      'git.showPushSuccessNotification': true,
      'files.autoSave': 'off',
    }));
    File(path('git-autofetch-informed')).createSync();
    late CommandService commands;
    late NotificationCenter center;
    final editor = find.byType(RustTextInputField);
    Future<void> wait(bool Function() ready, String reason) async {
      for (var i = 0; i < 550; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 35)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('$reason ${center.items.map((n) => n.message)}');
    }

    Future<void> open(String id) async {
      center = NotificationCenter()..setDoNotDisturb(true);
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: root,
        autoLsp: false,
        layoutStore: LayoutStore(path: path('layout-$id.json')),
        sessionStore: SessionStore(path: path('session-$id.json')),
        keybindingsStore: KeybindingsStore(path: path('keys.json')),
        recentHistoryPath: path('recent.json'),
        notifications: center,
        onCommandServiceReady: (s) => commands = s,
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('explorer-node:${doc.path}')));
      await tester.pumpAndSettle();
      await commands.execute('workbench.view.scm');
      await wait(
          () =>
              commands.context['git.head'] == tip &&
              commands.context['git.statusPending'] != true &&
              commands.isEnabled('git.push'),
          'ready');
    }

    Future<void> complete(Future<dynamic> task) async {
      var done = false;
      final pending = task.whenComplete(() => done = true);
      await wait(() => done, 'operation to settle');
      await pending;
      await tester.pump(const Duration(milliseconds: 300));
    }

    await open('initial');
    const edit = '继续输入 👩‍💻 e\u0301\n';
    await tester.enterText(editor, edit);
    await tester.pump();
    mode.writeAsStringSync('before');
    await complete(commands.execute('git.push'));
    final first = center.items.singleWhere((n) => n.sourceId == 'alula.git');
    expect(first.message, contains('未指向预期提交'));
    expect(first.actions.map((a) => a.label), ['再次核对远端分支', '刷新仓库状态']);
    expect(log.readAsLinesSync(), ['push', 'ls-remote']);
    expect(git(['rev-parse', 'main'], cwd: bare), base);
    expect(
        tester.state<RustTextInputFieldState>(editor).editingValue.text, edit);
    center.dismiss(first.id);

    // The user explicitly retries once. This time Git completes, but neither
    // the receipt nor the automatic verification can be delivered.
    mode.writeAsStringSync('after');
    await complete(commands.execute('git.push'));
    final second = center.items.singleWhere((n) => n.sourceId == 'alula.git');
    expect(second.message, contains('推送结果不明'));
    expect(second.severity, WorkbenchNotificationSeverity.warning);
    expect(second.message, contains(tip.substring(0, 8)));
    expect(find.textContaining('推送结果不明'), findsWidgets);
    expect(git(['rev-parse', 'main'], cwd: bare), tip);
    mode.writeAsStringSync('online');
    final check = second.actions.first;
    await complete(center.runPrimaryAction(second, check));
    await check.run();
    expect(center.items.any((n) => n.message.contains('当前指向预期提交')), isTrue);
    expect(center.items.any((n) => n.message.contains('推送成功')), isFalse);
    expect(find.textContaining('远端分支已指向预期提交'), findsWidgets);
    expect(find.textContaining('推送结果不明'), findsNothing);
    final progress = tester.widgetList<GitProgress>(find.byType(GitProgress));
    expect(progress, isNotEmpty);
    expect(
        progress.first.output.running
            .where((op) => ['ls-remote', 'push'].contains(op.command)),
        isEmpty);
    expect(doc.readAsBytesSync(), utf8.encode(bytes));
    expect(
        tester.state<RustTextInputFieldState>(editor).editingValue.text, edit);
    await tester.tap(editor);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(doc.readAsBytesSync(), utf8.encode('\uFEFF${edit.trimRight()}\r\n'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    await open('reopened');
    expect(
        tester.state<RustTextInputFieldState>(editor).editingValue.text, edit);
    await first.actions.first.run();
    await tester.enterText(editor, '$edit重开后保存 😀\n');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(doc.readAsBytesSync(),
        utf8.encode('\uFEFF${edit.trimRight()}\r\n重开后保存 😀\r\n'));
    expect(log.readAsLinesSync(),
        ['push', 'ls-remote', 'push', 'ls-remote', 'ls-remote']);
    expect(git(['rev-parse', 'HEAD']), tip);
    expect(git(['rev-parse', 'origin/main']), tip);
    expect(git(['show', ':draft.txt']), 'seed');
    expect(tester.takeException(), isNull);
  });
}
