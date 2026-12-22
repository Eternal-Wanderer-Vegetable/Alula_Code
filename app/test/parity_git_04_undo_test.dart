import 'dart:convert';
import 'dart:io';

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

  testWidgets(
      'undo preserves the index, draft history, worktree and concurrent refs',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-undo-');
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
      'git.useEditorAsCommitInput': false,
    }));
    String head() => git(['rev-parse', 'HEAD']).trim();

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

    const undo = 'git.undoCommit';
    Future<void> refresh() => run('git.refresh', []);
    String index() => git(['ls-files', '--stage', '-z']);
    void stage(String line) {
      file.writeAsStringSync('$line\n');
      git(['add', '--', 'tracked.txt']);
    }

    expect(commands.isEnabled(undo), isTrue);
    await enter('draft');
    await run(undo, []);
    expect(draft(), 'draft');
    git(['rev-parse', '--verify', '--quiet', 'HEAD'], exit: 1);
    stage('seed');
    final special = File(p.join(root.path, '-空 [1] 😀.txt'))
      ..writeAsStringSync('special\n');
    git(['--literal-pathspecs', 'add', '--', p.basename(special.path)]);
    git(['commit', '-qm', 'root 😀\n\nbody']);
    final rootHead = head();
    stage('only in index');
    file.writeAsStringSync('disk\n');
    await refresh();
    await run(undo, []);
    expect(head(), rootHead);
    expect(git(['show', ':tracked.txt']), 'only in index\n');
    expect(draft(), 'draft');
    git(['reset', '-q', 'HEAD', '--', 'tracked.txt']);
    final indexLock = File(p.join(root.path, '.git', 'index.lock'))
      ..createSync(exclusive: true)
      ..writeAsStringSync('external');
    await refresh();
    await run(undo, []);
    expect(head(), rootHead);
    expect(indexLock.readAsStringSync(), 'external');
    expect(draft(), 'draft');
    indexLock.deleteSync();
    await refresh();
    await run(undo, []);
    git(['rev-parse', '--verify', '--quiet', 'HEAD'], exit: 1);
    expect(index(), isEmpty);
    expect(special.readAsStringSync(), 'special\n');
    expect(file.readAsStringSync(), 'disk\n');
    expect(draft(), 'root 😀\n\nbody');
    await run('scm.viewPreviousCommit', []);
    expect(draft(), 'draft');
    await run('scm.viewNextCommit', []);
    expect(draft(), 'root 😀\n\nbody');

    stage('base');
    git(['commit', '-qm', 'base']);
    final base = head();
    stage('latest');
    git(['commit', '-qm', 'second\n\n😀 body']);
    final latest = head();
    stage('index');
    file.writeAsStringSync('disk\n');
    final extra = File(p.join(root.path, 'extra'))
      ..writeAsStringSync('only staged\n');
    git(['add', '--', 'extra']);
    final staged = index();
    await refresh();
    await enter('keep');
    final lock = File(p.join(root.path, '.git', 'refs', 'heads', 'main.lock'))
      ..createSync(exclusive: true)
      ..writeAsStringSync('sentinel');
    await run(undo, []);
    expect(head(), latest);
    expect(draft(), 'keep');
    expect(index(), staged);
    expect(lock.readAsStringSync(), 'sentinel');
    lock.deleteSync();
    await run(undo, []);
    expect(head(), base);
    expect(index(), staged);
    expect(draft(), 'second\n\n😀 body');
    expect(file.readAsStringSync(), 'disk\n');
    expect(extra.readAsStringSync(), 'only staged\n');

    git(['add', '.']);
    git(['commit', '-qm', 'main']);
    final main = head();
    final second =
        git(['commit-tree', 'HEAD^{tree}', '-p', base, '-m', 'side']).trim();
    final merge = git([
      'commit-tree',
      'HEAD^{tree}',
      '-p',
      main,
      '-p',
      second,
      '-m',
      'merge'
    ]).trim();
    git(['update-ref', 'HEAD', merge, main]);
    await refresh();
    await enter('merge draft');
    await run(undo, ['git-undo-cancel']);
    expect(head(), merge);
    expect(draft(), 'merge draft');
    final moved =
        git(['commit-tree', 'HEAD^{tree}', '-p', merge, '-m', 'external'])
            .trim();
    await run(undo, ['git-undo-merge'],
        during: () => git(['update-ref', 'HEAD', moved, merge]));
    expect(head(), moved);
    expect(draft(), 'merge draft');
    await run(undo, []);
    expect(head(), merge);
    expect(draft(), 'external');
    await run(undo, ['git-undo-merge']);
    expect(head(), main);
    expect(draft(), 'merge');
    expect(File(p.join(root.path, '.git', 'index.lock')).existsSync(), isFalse);
  });
}
