import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_smart_commit.dart';
import 'package:alula_app/git/git_status_store.dart';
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

  test('only mixed + all can include untracked paths', () {
    final snapshot = GitStatusSnapshot('root', 1, (
      branch: 'main',
      head: null,
      tracking: const GitBranchStatus(),
      metadata: const <String>[],
      entries: const [
        GitStatusEntry(x: '!', y: '!', path: 'ignored'),
        GitStatusEntry(x: '?', y: '?', path: 'new'),
        GitStatusEntry(x: 'A', y: ' ', path: 'already'),
        GitStatusEntry(x: 'M', y: 'M', path: 'partial'),
        GitStatusEntry(x: ' ', y: 'D', path: 'deleted'),
        GitStatusEntry(x: ' ', y: 'R', path: 'to', origPath: 'from'),
      ]
    ));
    for (final mode in ['mixed', 'separate', 'hidden']) {
      for (final scope in ['all', 'tracked']) {
        final settings = {
          'git.untrackedChanges': mode,
          'git.smartCommitChanges': scope
        };
        final policy = gitCommitPolicy((key) => settings[key]);
        expect(commitPaths(snapshot, policy), [
          if (mode == 'mixed' && scope == 'all') 'new',
          'partial',
          'deleted',
          'from',
          'to',
        ]);
      }
    }
  });

  testWidgets(
      'smart commit choices, file changes, user settings and explicit all',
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

    const name = 'tracked.txt';
    final root = Directory(path('repo'))..createSync();
    File doc(String path) => File(p.join(root.path, path));
    final file = doc(name);
    final extra = doc('新 文件.txt');
    final settings = File(path('settings.json'));
    Object? user(String key) => jsonDecode(settings.readAsStringSync())[key];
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
    doc('.gitignore').writeAsStringSync('ignore\n');
    git(['add', '.']);
    git(['commit', '-qm', 'seed']);
    doc('ignore').writeAsStringSync('hidden');
    extra.writeAsStringSync('v1');
    final nested = Directory(p.join(root.path, 'nested'))..createSync();
    Directory(p.join(nested.path, '.git')).createSync();
    expect(
        await tester.runAsync(
            () => belongsToCommitRoot(root.path, p.join('nested', 'test.txt'))),
        isFalse);
    nested.deleteSync(recursive: true);
    settings.writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.smartCommitChanges': 'all',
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
    String head() => git(['rev-parse', 'HEAD']).trim();
    String index() => git(['ls-files', '--stage', '-z']);
    const normal = 'git.commit', staged = 'git.commitStaged';
    Future<void> run(String command,
        {String? message, String? choice, void Function()? during}) async {
      if (message != null) {
        await tester.enterText(input, message);
        await tester.pump();
      }
      var done = false;
      final pending = commands.execute(command).whenComplete(() => done = true);
      if (choice != null) {
        final button = key('git-smart-$choice');
        await until(() => button.evaluate().isNotEmpty, 'prompt $choice');
        await tester.pumpAndSettle();
        during?.call();
        await tester.tap(button);
      }
      await until(() => done, command);
      await pending;
      await tester.pumpAndSettle();
    }

    const all = 'git.commitAll';
    final initial = head(), original = index();
    await run(normal, message: 'cancel', choice: 'cancel');
    expect(draft(), 'cancel');
    expect(user('git.enableSmartCommit'), isNull);
    await run(normal,
        message: 'changed',
        choice: 'once',
        during: () => extra.writeAsStringSync('new version'));
    expect(head(), initial);
    expect(draft(), 'changed');
    await run(normal,
        message: 'late',
        choice: 'once',
        during: () => doc('late.txt').writeAsStringSync('late'));
    expect(head(), initial);
    expect(index(), original);
    expect(draft(), 'late');
    doc('late.txt').deleteSync();
    await run('git.refresh');
    await run(staged, message: 'index only');
    expect(head(), initial);
    await run(normal, message: 'only new', choice: 'once');
    expect(git(['show', 'HEAD:新 文件.txt']), 'new version');
    expect(user('git.enableSmartCommit'), isNull);
    expect(draft(), isEmpty);
    file.writeAsStringSync('changed');
    await run('git.refresh');
    await run(normal, message: 'always', choice: 'always');
    expect(user('git.enableSmartCommit'), isTrue);
    expect(doc('.vscode/settings.json').existsSync(), isFalse);
    expect(git(['show', 'HEAD:$name']), 'changed');
    file.writeAsStringSync('index');
    git(['add', '--', name]);
    file.writeAsStringSync('disk');
    await run('git.refresh');
    await run(normal, message: 'index wins');
    expect(git(['show', 'HEAD:$name']), 'index');
    await run(normal, message: 'auto');
    expect(git(['show', 'HEAD:$name']), 'disk');
    file.writeAsStringSync('index2');
    git(['add', '--', name]);
    file.writeAsStringSync('disk2');
    await run('git.refresh');
    await run(all, message: 'all');
    expect(git(['show', 'HEAD:$name']), 'disk2');
    expect(git(['status', '--ignored', '--porcelain', '-z']), '!! ignore\x00');
    expect(git(['rev-list', '--count', 'HEAD']).trim(), '6');
  });
}
