import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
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
  late File file;
  const name = 'sample.txt';
  const base = 'committed\n', disk = 'on disk\n', dirty = '未保存 👩‍💻';
  Finder key(String id) => find.byKey(ValueKey(id));
  final commit = key('commit-input'), message = key('git-stash-message');
  String text(Finder f) => tester.widget<TextField>(f).controller!.text;
  String editor() => tester
      .widget<RustTextInputField>(find.byType(RustTextInputField).first)
      .inputWindow
      .document
      .resync()
      .content;
  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root.path, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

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
      () => finder.evaluate().isNotEmpty, finder.describeMatch(Plurality.one));
  Future<void> tap(Finder finder) async {
    await until(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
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
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> open(WidgetTester owner,
      {bool staged = false, bool extra = false}) async {
    tester = owner;
    notices = NotificationCenter()..setDoNotDisturb(true);
    final temp = Directory.systemTemp.createTempSync('alula-stash-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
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
    root = Directory(path('repo'))..createSync();
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    file = File(p.join(root.path, name))..writeAsStringSync(base);
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    file.writeAsStringSync(disk);
    if (staged) git(['add', '--', name]);
    if (extra) {
      File(p.join(root.path, 'extra.txt')).writeAsStringSync('loose\n');
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.promptToSaveFilesBeforeStash': 'always',
      'git.useCommitInputAsStashMessage': staged,
    }));
    final session = SessionStore(path: path('session.json'));
    session.save({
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
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            notifications: notices,
            onCommandServiceReady: (s) => commands = s)));
    await tester.pump(const Duration(milliseconds: 500));
    final input = key('rust-bounded-text-input');
    await until(input);
    expect(editor(), disk);
    await commands.execute('workbench.view.scm');
    await until(commit);
    if (!staged) {
      await tester.enterText(input, dirty);
      await tester.pump(const Duration(milliseconds: 500));
      expect(editor(), dirty);
    }
  }

  testWidgets('a narrow SCM panel keeps all three stash actions reachable',
      (owner) async {
    await open(owner, staged: true);
    tester.view.physicalSize = const Size(800, 600);
    await tester.pump(const Duration(milliseconds: 500));
    final sidebar = key('wb-region-sidebar');
    final rect = tester.getRect(sidebar);
    if (rect.width >= 240) {
      await tester.dragFrom(
          Offset(rect.right + 1, rect.center.dy), Offset(176 - rect.width, 0));
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(tester.getSize(sidebar).width, lessThan(240));
    expect(key('git-stash-menu'), findsNothing);
    await tap(key('git-change-view'));
    expect(find.text('储藏更改…'), findsOneWidget);
    expect(find.text('储藏更改（包括未跟踪的文件）…'), findsOneWidget);
    await tap(find.text('仅储藏暂存的更改…'));
    await until(message);
    await tap(find.text('取消'));
    await wait(() => commands.context['gitStashInProgress'] == false, 'cancel');
    expect(git(['stash', 'list']), isEmpty);
    expect(git(['show', ':$name']), disk);
  });

  testWidgets(
      'cancelling the save prompt keeps all edits, proceeding stashes only the disk versions',
      (owner) async {
    await open(owner, extra: true);
    const command = 'git.stashIncludeUntracked';
    final loose = File(p.join(root.path, 'extra.txt'));
    await run(command, () async {
      await until(key('git-stash-save-dialog'));
      await tap(find.text('取消'));
    });
    expect(git(['stash', 'list']), isEmpty);
    expect(editor(), dirty);
    expect(file.readAsStringSync(), disk);
    expect(loose.readAsStringSync(), 'loose\n');
    await run(command, () async {
      await tap(key('git-stash-keep'));
      await until(message);
      expect(text(message), isEmpty);
      await tap(key('git-stash-create'));
    });
    expect(git(['show', 'refs/stash:$name']), disk);
    expect(git(['show', 'refs/stash^3:extra.txt']), 'loose\n');
    expect(loose.existsSync(), isFalse);
    expect(file.readAsStringSync(), base);
    expect(editor(), dirty);
  });

  testWidgets(
      'saving first includes the edited buffer in the stash and refreshes the clean editor',
      (owner) async {
    await open(owner);
    await run('git.stash', () async {
      await tap(key('git-stash-save'));
      await until(message);
      expect(file.readAsStringSync(), dirty);
      await tap(key('git-stash-create'));
    });
    expect(git(['show', 'refs/stash:$name']), dirty);
    expect(file.readAsStringSync(), base);
    await wait(() => editor() == base, 'clean editor reload');
  });

  testWidgets(
      'saving before a staged stash leaves the saved edit out of the index',
      (owner) async {
    await open(owner, staged: true);
    await tester.enterText(key('rust-bounded-text-input'), dirty);
    await tester.pump(const Duration(milliseconds: 500));
    await run('git.stashStaged', () async {
      await tap(key('git-stash-save'));
      await until(message);
      expect(file.readAsStringSync(), dirty);
      expect(git(['show', ':$name']), disk);
      await tap(find.text('取消'));
    });
    expect(git(['stash', 'list']), isEmpty);
    expect(git(['show', ':$name']), disk);
    expect(editor(), dirty);
    expect(file.readAsStringSync(), dirty);
  });

  testWidgets(
      'a staged stash prefills the commit draft, respects cancel and retains a failed message for retry',
      (owner) async {
    await open(owner, staged: true);
    const command = 'git.stashStaged';
    const draft = '提交草稿', retry = '储藏消息 😀';
    await tester.enterText(commit, draft);
    await tester.pump();
    await run(command, () async {
      await until(message);
      expect(text(message), draft);
      await tap(find.text('取消'));
    });
    expect(git(['stash', 'list']), isEmpty);
    expect(text(commit), draft);
    final lock = File(p.join(root.path, '.git', 'index.lock'));
    await run(command, () async {
      await until(message);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(message, retry);
      await tester.pump();
      lock.createSync(exclusive: true);
      await tap(key('git-stash-create'));
    });
    expect(git(['stash', 'list']), isEmpty);
    expect(git(['show', ':$name']), disk);
    expect(file.readAsStringSync(), disk);
    expect(text(commit), draft);
    expect(notices.items.any((n) => n.sourceId == 'alula.git'), isTrue);
    lock.deleteSync();
    await run(command, () async {
      await until(message);
      expect(text(message), retry);
      await tap(key('git-stash-create'));
    });
    expect(git(['log', '-1', '--format=%s', 'refs/stash']).trimRight(),
        endsWith(retry));
    expect(git(['show', 'refs/stash^2:$name']), disk);
    expect(git(['show', ':$name']), base);
    expect(file.readAsStringSync(), base);
    expect(text(commit), draft);
  });
}
