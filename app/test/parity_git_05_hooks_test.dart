import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_commit_hooks.dart';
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

  test('diagnostic source filters and LSP thresholds', () {
    bool check(String? source, int severity, Map<String, String> rules) =>
        blocksGitCommit({'source': source, 'severity': severity}, rules);
    expect(check(null, 1, {'*': 'error'}), isFalse);
    expect(check('', 1, {'*': 'error'}), isFalse);
    expect(check('ts', 1, {'*': 'error', 'ts': 'none'}), isFalse);
    expect(check('ts', 2, {'*': 'error', 'ts': 'warning'}), isTrue);
    expect(check('ts', 3, {'*': 'warning', 'ts': 'error'}), isFalse);
    expect(check('ts', 2, {'*': 'warning', 'ts': 'error'}), isTrue);
    expect(check('ts', 3, {'*': 'information'}), isTrue);
    expect(check('ts', 4, {'*': 'hint'}), isTrue);
    expect(check('ts', 1, {'*': 'none'}), isFalse);
  });
  testWidgets('no verify requires opt-in and never skips settings diagnostics',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-hooks-');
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
    final file = File(p.join(root.path, '.vscode', 'settings.json'))
      ..createSync(recursive: true);
    file.writeAsStringSync('{}\n');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    final baseHead = git(['rev-parse', 'HEAD']);
    final record = File(p.join(root.path, '.git', 'observed'));
    for (final name in ['pre-commit', 'prepare-commit-msg', 'commit-msg']) {
      final hook = File(p.join(root.path, '.git', 'hooks', name))
        ..createSync(recursive: true);
      final action = name == 'prepare-commit-msg'
          ? 'exit 0\n'
          : 'echo fixture-canary >&2\nexit 1\n';
      hook.writeAsStringSync('#!/bin/sh\necho $name >> .git/observed\n$action');
      if (!Platform.isWindows) {
        expect(Process.runSync('chmod', ['+x', hook.path]).exitCode, 0);
      }
    }
    file.writeAsStringSync('{"editor.fontSize":"not a number"}\n');
    git(['add', '.']);
    final settings = File(path('settings.json'));
    void configure(bool allow) => settings.writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          'git.allowNoVerifyCommit': allow,
          'git.diagnosticsCommitHook.enabled': true,
          'git.diagnosticsCommitHook.sources': {'*': 'hint'},
        }));
    configure(false);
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
      sessionStore: SessionStore(path: path('session.json'))
        ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []}),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: center,
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();

    var opened = false;
    final opening = commands
        .execute('workbench.action.openWorkspaceSettingsFile')
        .whenComplete(() => opened = true);
    await until(() => opened, 'open settings');
    await opening;
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    final input = key('commit-input');
    await until(() => input.evaluate().isNotEmpty, 'input');
    String draft() => tester.widget<TextField>(input).controller!.text;
    const noVerify = 'git.commitStagedNoVerify';
    const normal = 'git.commit';
    const diagnostic = 'git-diagnostics-';
    const prompt = 'git-no-verify-';
    const draftText = '验证 😀\n\n保留正文';

    Future<void> run(String cmd, List<String> choices) async {
      var done = false;
      final pending = commands.execute(cmd).whenComplete(() => done = true);
      for (final name in choices) {
        await until(() => done || key(name).evaluate().isNotEmpty, name);
        expect(key(name), findsOneWidget, reason: '$cmd $name');
        await tester.pumpAndSettle();
        await tester.tap(key(name));
        await tester.pump();
      }
      await until(() => done, cmd);
      await pending;
      await tester.pumpAndSettle();
    }

    await tester.enterText(input, draftText);
    await tester.pump();
    for (final item in GitNoVerifyCommit.values) {
      expect(commands.isEnabled(item.id), isFalse);
    }
    await run(noVerify, []);
    expect(record.existsSync(), isFalse);
    expect(draft(), draftText);
    configure(true);
    await until(() => commands.isEnabled(noVerify), 'allow');
    for (final item in GitNoVerifyCommit.values) {
      expect(commands.isEnabled(item.id), isTrue);
    }
    await run(noVerify, ['${prompt}cancel']);
    await run(noVerify, ['${prompt}proceed', '${diagnostic}cancel']);
    expect(record.existsSync(), isFalse);
    expect(draft(), draftText);
    await run(normal, ['${diagnostic}proceed']);
    expect(record.readAsLinesSync(), ['pre-commit']);
    expect(center.items.any((n) => n.message.contains('Git 钩子')), isTrue);
    expect(
        center.items.any((n) => n.message.contains('fixture-canary')), isFalse);
    expect(draft(), draftText);
    expect(git(['rev-parse', 'HEAD']), baseHead);
    await run(noVerify, ['${prompt}remember', '${diagnostic}proceed']);
    expect(record.readAsLinesSync(), ['pre-commit', 'prepare-commit-msg']);
    expect(git(['rev-parse', 'HEAD^']), baseHead);
    expect(draft(), isEmpty);
    expect(jsonDecode(settings.readAsStringSync())['git.confirmNoVerifyCommit'],
        false);
    expect(git(['log', '-1', '--format=%B']), '$draftText\n\n');
    expect(File(p.join(root.path, '.git', 'index.lock')).existsSync(), isFalse);
  });
}
