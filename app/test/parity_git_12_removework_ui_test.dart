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
  late String primary, linked, topicTip;
  const name = 'sample.txt', linkedText = '关联工作树 😀\n';
  const staged = 'staged\n', dirty = '未暂存\n', extra = '未跟踪\n';
  Finder key(String id) => find.byKey(ValueKey(id));
  Finder row(String path) => find.byKey(ValueKey(('git-repository', path)));
  final picker = key('git-delete-picker');
  final accept = key('git-delete-accept'), cancel = key('git-delete-cancel');
  File sample(String path) => File(p.join(path, name));
  File loose() => File(p.join(linked, 'loose.txt'));

  String git(List<String> args, {String? at}) {
    final result = Process.runSync('git', args,
        workingDirectory: at ?? primary, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  void checkTrees({bool removed = false}) {
    final fields = git(['worktree', 'list', '--porcelain', '-z']).split('\x00');
    expect(fields.where((s) => s.startsWith('worktree ')),
        hasLength(removed ? 1 : 2));
    expect(fields, contains('branch refs/heads/main'));
    expect(fields.contains('branch refs/heads/topic'), !removed);
    expect(Directory(linked).existsSync(), !removed);
    expect(git(['rev-parse', 'refs/heads/topic']), topicTip);
    expect(sample(primary).readAsStringSync(), 'main\n');
    expect(git(['status', '--porcelain']), isEmpty);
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

  Future<void> tap(Finder choice) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> run(String command, {String? path, Finder? decision}) async {
    var done = false;
    final action = commands.execute(command, arguments: path).whenComplete(() {
      done = true;
    });
    if (command == 'git.deleteWorktree') {
      await wait(() => done || picker.evaluate().isNotEmpty, 'worktree picker');
      expect(picker, findsOneWidget);
      await tap(key('git-delete-$linked'));
    }
    await wait(() => done || accept.evaluate().isNotEmpty, command);
    if (decision == null) {
      expect(accept, findsNothing);
      expect(cancel, findsNothing);
    } else {
      expect(accept, findsOneWidget);
      expect(cancel, findsOneWidget);
      await tap(decision);
    }
    await wait(() => done, 'finish $command');
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 500));
    expect(picker, findsNothing);
    expect(accept, findsNothing);
  }

  Future<void> open(WidgetTester owner,
      {bool current = false,
      bool openLinkedFile = false,
      bool changed = false}) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-removework-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    primary = path('main');
    linked = path('linked 中文');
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

    Directory(primary).createSync();
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    sample(primary).writeAsStringSync('main\n');
    git(['add', '--', name]);
    git(['commit', '-qm', 'base']);
    git(['worktree', 'add', '-q', '-b', 'topic', linked]);
    sample(linked).writeAsStringSync(linkedText);
    git(['commit', '-qam', 'linked only'], at: linked);
    topicTip = git(['rev-parse', 'HEAD'], at: linked);
    if (changed) {
      sample(linked).writeAsStringSync(staged);
      git(['add', '--', name], at: linked);
      sample(linked).writeAsStringSync(dirty);
      loose().writeAsStringSync(extra);
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'scm.alwaysShowRepositories': true,
      'git.autorefresh': false,
      'git.detectWorktrees': true,
      'git.detectWorktreesLimit': 2,
    }));
    final session = SessionStore(path: path('session.json'));
    if (openLinkedFile) {
      session.save({
        'v': 1,
        'focused': 'editor',
        'workspace': primary,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': sample(linked).path}
            ]
          }
        ]
      });
    }
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: current ? linked : primary,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            notifications: notices,
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    if (openLinkedFile) {
      await wait(() => find.byType(RustTextInputField).evaluate().isNotEmpty,
          'restore linked editor');
    }
    await commands.execute('workbench.view.scm');
    await wait(
        () =>
            commands.context['gitOpenRepositoryCount'] == (current ? 1 : 2) &&
            commands.context['gitRepositoryAvailable'] == true,
        'worktree discovery');
    if (openLinkedFile) await run('scm.setActiveProvider', path: primary);
    await wait(
        () =>
            commands.context['scmActiveRepositoryBranchName'] ==
                (current ? 'topic' : 'main') &&
            row(linked).evaluate().isNotEmpty,
        'active repository');
  }

  testWidgets(
      'cancelling then deleting removes only the linked folder and SCM row',
      (owner) async {
    await open(owner);
    await run('git.deleteWorktree', decision: cancel);
    checkTrees();
    expect(sample(linked).readAsStringSync(), linkedText);
    expect(row(linked), findsOneWidget);
    await run('git.deleteWorktree', decision: accept);
    await wait(
        () =>
            commands.context['gitOpenRepositoryCount'] == 1 &&
            commands.context['gitRepositoryAvailable'] == true &&
            row(primary).evaluate().isNotEmpty &&
            row(linked).evaluate().isEmpty,
        'linked SCM row removed');
    expect(row(primary), findsOneWidget);
    expect(commands.context['scmActiveRepositoryBranchName'], 'main');
    checkTrees(removed: true);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets(
      'cancelling removal keeps the staged, disk and untracked versions',
      (owner) async {
    await open(owner, changed: true);
    await run('git.deleteWorktree', decision: cancel);
    checkTrees();
    expect(git(['show', ':$name'], at: linked), staged);
    expect(sample(linked).readAsStringSync(), dirty);
    expect(loose().readAsStringSync(), extra);
    expect(row(linked), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets(
      'an open file in the linked tree blocks removal from the primary repository',
      (owner) async {
    await open(owner, openLinkedFile: true);
    RustTextInputField field() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first);
    final document = field().inputWindow.document;
    expect(document.resync().content, linkedText);
    expect(document.isDirty, isFalse);
    await run('git.repositories.deleteWorktree', path: linked);
    expect(field().inputWindow.document, same(document));
    expect(document.resync().content, linkedText);
    expect(row(linked), findsOneWidget);
    checkTrees();
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets(
      'the current workspace root is protected even with no open documents',
      (owner) async {
    await open(owner, current: true);
    await run('workbench.action.closeAllEditors');
    expect(find.byType(RustTextInputField), findsNothing);
    await run('git.deleteWorktree2', path: linked);
    expect(commands.context['scmActiveRepositoryBranchName'], 'topic');
    expect(row(linked), findsOneWidget);
    checkTrees();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
