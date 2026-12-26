import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_multi_diff_view.dart';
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
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late Directory root;
  late File tracked, loose;
  late String oldest, middle, newest, head, index, status;
  const name = 'sample.txt', disk = '未暂存 👩‍💻\r\n', untracked = '新建 😀\n';
  Finder key(String id) => find.byKey(ValueKey(id));
  final dialog = key('git-stash-drop-dialog');
  final confirm = key('git-stash-drop-confirm');
  GitMultiDiffView view() =>
      tester.widget<GitMultiDiffView>(find.byType(GitMultiDiffView));

  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root.path, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  void checkRepository(List<String> ids) {
    final rows = git(['stash', 'list', '--format=%H']);
    expect(const LineSplitter().convert(rows), ids);
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['ls-files', '--stage']), index);
    expect(git(['status', '--porcelain']), status);
    expect(tracked.readAsBytesSync(), utf8.encode(disk));
    expect(loose.readAsBytesSync(), utf8.encode(untracked));
  }

  Future<void> wait(bool Function() done, String label) async {
    for (var i = 0; i < 500; i++) {
      if (done()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail('timeout $label. ${notices.items.map((n) => n.message)}');
  }

  Future<void> until(Finder f) =>
      wait(() => f.evaluate().isNotEmpty, f.describeMatch(Plurality.one));
  Future<void> tap(Finder f) async {
    await until(f);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> run(String id, Future<void> Function() interact) async {
    var done = false;
    final action = commands.execute(id).whenComplete(() {
      done = true;
    });
    await interact();
    await wait(() => done, id);
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 400));
    expect(dialog, findsNothing);
  }

  Future<void> showStash(int number, String id) async {
    await run('git.stashView', () => tap(key('qi-#$number: abc')));
    await until(key('git-multi-side-$name'));
    expect(view().input.head, id);
  }

  Future<void> checkDialog({int? number, String? id}) async {
    await until(dialog);
    void shows(String text) => expect(
        find.descendant(of: dialog, matching: find.text(text)), findsOneWidget);
    shows(root.path);
    if (number == null) {
      shows('共 3 条储藏');
    } else {
      shows('#$number: abc');
      shows(id!);
    }
  }

  Future<void> open(WidgetTester owner) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-stash-drop-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    root = Directory(path('repo'))..createSync();
    notices = NotificationCenter()..setDoNotDisturb(true);
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    tracked = File(p.join(root.path, name))..writeAsStringSync('base\n');
    git(['add', '--', name]);
    git(['commit', '-qm', 'base']);
    head = git(['rev-parse', 'HEAD']);
    String push(String text) {
      tracked.writeAsStringSync('$text\n');
      git(['stash', 'push', '-qm', 'abc']);
      return git(['rev-parse', 'refs/stash']);
    }

    oldest = push('oldest');
    middle = push('middle');
    newest = push('newest');
    tracked.writeAsStringSync('staged\n');
    git(['add', '--', name]);
    tracked.writeAsStringSync(disk);
    loose = File(p.join(root.path, 'loose.txt'))..writeAsStringSync(untracked);
    index = git(['ls-files', '--stage']);
    status = git(['status', '--porcelain']);
    expect(const LineSplitter().convert(status), ['MM $name', '?? loose.txt']);

    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            notifications: notices,
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    await commands.execute('workbench.view.scm');
    await until(key('git-w-$name'));
    await until(key('git-s-$name'));
  }

  testWidgets(
      'cancel preserves both stash tabs, editor drop closes only its tab and repository drop refreshes in place',
      (owner) async {
    await open(owner);
    await showStash(0, newest);
    await showStash(1, middle);
    await run('git.stashDropEditor', () async {
      await checkDialog(number: 1, id: middle);
      await tap(key('git-stash-drop-cancel'));
    });
    expect(view().input.head, middle);
    expect(view().tabs.map((tab) => tab.head), [newest, middle]);
    checkRepository([newest, middle, oldest]);

    await run('git.stashDropEditor', () async {
      await checkDialog(number: 1, id: middle);
      await tap(confirm);
    });
    await until(key('git-multi-side-$name'));
    expect(view().tabs.single.head, newest);
    expect(view().input.head, newest);
    checkRepository([newest, oldest]);

    await run('git.repositories.stashView', () async {
      await tap(key('git-stash-drop-0'));
      await checkDialog(number: 0, id: newest);
      await tap(confirm);
      await until(find.descendant(
          of: key('git-stash-row-0'),
          matching: find.textContaining(oldest.substring(0, 12))));
      expect(key('git-stash-row-1'), findsNothing);
      await tap(find.descendant(
          of: key('git-stash-browser'), matching: find.text('关闭')));
    });
    expect(view().input.head, newest);
    checkRepository([oldest]);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets(
      'clear rejects a reordered stash list with the same count and tip, then clears a fresh confirmation without closing the diff',
      (owner) async {
    await open(owner);
    await showStash(0, newest);
    await run('git.stashDropAll', () async {
      await checkDialog();
      // Reinsert the bottom entry above the middle and restore the same tip.
      git(['stash', 'drop', 'stash@{2}']);
      git(['stash', 'drop', 'stash@{0}']);
      git(['stash', 'store', '-m', 'On main: abc', oldest]);
      git(['stash', 'store', '-m', 'On main: abc', newest]);
      checkRepository([newest, oldest, middle]);
      await tap(confirm);
    });
    expect(
        notices.items.any(
            (n) => n.sourceId == 'alula.git' && n.message.contains('重新确认')),
        isTrue);
    expect(view().input.head, newest);
    checkRepository([newest, oldest, middle]);

    await run('git.stashDropAll', () async {
      await checkDialog();
      await tap(confirm);
    });
    expect(view().input.head, newest);
    checkRepository([]);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
