import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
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
  testWidgets(
      'popping from a stash diff reloads the clean editor and SCM, then the repository list refreshes to empty',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-stash-pop-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    final root = Directory(path('repo'))..createSync();
    final notices = NotificationCenter()..setDoNotDisturb(true);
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

    String git(List<String> args) {
      final result = Process.runSync('git', args,
          workingDirectory: root.path, stdoutEncoding: utf8);
      expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
      return (result.stdout as String).trimRight();
    }

    const name = 'sample.txt', base = 'before\n', saved = '恢复 👩‍💻\n';
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'stash.index', 'false']);
    final file = File(p.join(root.path, name))..writeAsStringSync(base);
    final other = File(p.join(root.path, 'other.txt'))..writeAsStringSync(base);
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    final head = git(['rev-parse', 'HEAD']);
    final index = git(['ls-files', '--stage']);
    other.writeAsStringSync('older\n');
    git(['stash', 'push', '-qm', 'older']);
    final older = git(['rev-parse', 'refs/stash']);
    file.writeAsStringSync('staged\n');
    git(['add', '--', name]);
    file.writeAsStringSync(saved);
    git(['stash', 'push', '-qm', 'abc']);
    final chosen = git(['rev-parse', 'refs/stash']);
    expect(git(['show', '$chosen^2:$name']), 'staged');
    expect(git(['status', '--porcelain']), isEmpty);

    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
    }));
    final session = SessionStore(path: path('session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': root.path,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': file.path}
            ]
          }
        ]
      });
    late CommandService commands;
    Finder key(String id) => find.byKey(ValueKey(id));
    RustTextInputField editor() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first);
    String content() => editor().inputWindow.document.resync().content;
    Future<void> wait(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 90));
      }
      fail('timeout $label. ${notices.items.map((n) => n.message)}');
    }

    Future<void> until(Finder finder) => wait(
        () => finder.evaluate().isNotEmpty,
        finder.describeMatch(Plurality.one));
    Future<void> tap(Finder finder) async {
      await until(finder);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> run(String id, [Future<void> Function()? interact]) async {
      var done = false;
      final action = commands.execute(id).whenComplete(() {
        done = true;
      });
      await interact?.call();
      await wait(() => done, id);
      expect(await action, CommandExecutionStatus.executed);
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            notifications: notices,
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    await until(key('rust-bounded-text-input'));
    await commands.execute('workbench.view.scm');
    await until(key('commit-input'));
    expect(content(), base);
    expect(key('git-w-$name'), findsNothing);

    await run('git.stashView', () => tap(key('qi-#0: abc')));
    await until(key('git-multi-side-$name'));
    final view = tester.widget<GitMultiDiffView>(find.byType(GitMultiDiffView));
    expect(view.input.head, chosen);
    await run('git.stashPopEditor');
    expect(key('git-multi'), findsNothing);
    await until(key('git-w-$name'));
    expect(key('git-s-$name'), findsNothing);
    await wait(() => content() == saved, 'clean editor reload');
    expect(editor().inputWindow.document.isDirty, isFalse);
    expect(file.readAsStringSync(), saved);
    expect(other.readAsStringSync(), base);
    expect(git(['ls-files', '--stage']), index);
    expect(git(['stash', 'list', '--format=%H']), older);

    await run('git.repositories.stashView', () async {
      final browser = key('git-stash-browser');
      await until(key('git-stash-row-0'));
      await tap(key('git-stash-pop-0'));
      await until(
          find.descendant(of: browser, matching: find.text('此仓库没有储藏。')));
      expect(key('git-stash-row-0'), findsNothing);
      await tap(find.descendant(of: browser, matching: find.text('关闭')));
    });
    await until(key('git-w-other.txt'));
    expect(git(['stash', 'list']), isEmpty);
    expect(other.readAsStringSync(), 'older\n');
    expect(key('git-multi'), findsNothing);

    await run('git.stashPopLatest');
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['ls-files', '--stage']), index);
    expect(git(['stash', 'list']), isEmpty);
    expect(file.readAsStringSync(), saved);
    expect(other.readAsStringSync(), 'older\n');
    expect(content(), saved);
    expect(editor().inputWindow.document.isDirty, isFalse);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
