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
  late String target, source;
  const tracked = 'sample.txt', loose = 'loose.txt';
  const base = 'base\n', staged = 'staged\n', disk = '本地修改 👩‍💻\n';
  const extra = '新增文件\n', dirty = '尚未保存 😀';
  Finder key(String id) => find.byKey(ValueKey(id));
  final editor = key('rust-bounded-text-input');
  final picker = key('git-migrate-source'),
      confirm = key('git-migrate-confirm');
  File file(String root, String name) => File(p.join(root, name));
  RustTextInputField field() =>
      tester.widget<RustTextInputField>(find.byType(RustTextInputField).first);

  String git(List<String> args, {String? at}) {
    final result = Process.runSync('git', args,
        workingDirectory: at ?? target, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  String status(String root) => git(['status', '--porcelain', '-z'], at: root);
  void unchanged() {
    expect(status(source), 'MM $tracked\x00?? $loose\x00');
    expect(git(['show', ':$tracked'], at: source), staged);
    expect(file(source, tracked).readAsStringSync(), disk);
    expect(file(source, loose).readAsStringSync(), extra);
    expect(status(target), isEmpty);
    expect(file(target, tracked).readAsStringSync(), base);
    expect(file(target, loose).existsSync(), isFalse);
    expect(git(['stash', 'list']), isEmpty);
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

  Future<void> run(String command,
      {String? root, Future<void> Function(bool Function())? interact}) async {
    var done = false;
    final action = commands.execute(command, arguments: root).whenComplete(() {
      done = true;
    });
    await interact?.call(() => done);
    await wait(() => done, command);
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> migrate({bool? proceed}) async {
    await run('git.migrateWorktreeChanges', interact: (done) async {
      await wait(() => done() || picker.evaluate().isNotEmpty, 'source picker');
      expect(picker, findsOneWidget);
      await tap(key('git-migrate-$source'));
      await wait(() => done() || confirm.evaluate().isNotEmpty, 'confirmation');
      if (proceed == null) {
        expect(confirm, findsNothing);
      } else {
        expect(confirm, findsOneWidget);
        await tap(key(proceed ? 'git-migrate-proceed' : 'git-migrate-cancel'));
      }
    });
    expect(picker, findsNothing);
    expect(confirm, findsNothing);
  }

  Future<void> open(WidgetTester owner, {bool editSource = false}) async {
    tester = owner;
    final temp = Directory.systemTemp.createTempSync('alula-migrate-ui-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    target = path('main');
    source = path('linked 中文');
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

    Directory(target).createSync();
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'commit.gpgSign', 'false']);
    file(target, tracked).writeAsStringSync(base);
    git(['add', '--', tracked]);
    git(['commit', '-qm', 'base']);
    git(['worktree', 'add', '-q', '-b', 'topic', source]);
    file(source, tracked).writeAsStringSync(staged);
    git(['add', '--', tracked], at: source);
    file(source, tracked).writeAsStringSync(disk);
    file(source, loose).writeAsStringSync(extra);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.detectWorktrees': true,
      'git.detectWorktreesLimit': 2,
    }));
    final session = SessionStore(path: path('session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': target,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': p.join(editSource ? source : target, tracked)}
            ]
          }
        ]
      });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: target,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            notifications: notices,
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    await wait(() => editor.evaluate().isNotEmpty, 'open editor');
    expect(field().inputWindow.document.resync().content,
        editSource ? disk : base);
    await commands.execute('workbench.view.scm');
    await wait(
        () =>
            commands.context['gitOpenRepositoryCount'] == 2 &&
            commands.context['gitRepositoryAvailable'] == true,
        'linked repository');
    // Editing a linked file normally makes its repository active.
    if (editSource) await run('scm.setActiveProvider', root: target);
    await wait(
        () =>
            commands.context['scmActiveRepositoryBranchName'] == 'main' &&
            commands.context['gitRepositoryAvailable'] == true,
        'active target');
  }

  testWidgets(
      'cancel preserves both trees and proceeding moves changes into the working tree',
      (owner) async {
    await open(owner);
    await migrate(proceed: false);
    unchanged();
    await migrate(proceed: true);
    expect(status(source), isEmpty);
    expect(file(source, tracked).readAsStringSync(), base);
    expect(file(source, loose).existsSync(), isFalse);
    expect(status(target), ' M $tracked\x00?? $loose\x00');
    expect(git(['show', ':$tracked']), base);
    expect(file(target, tracked).readAsStringSync(), disk);
    expect(file(target, loose).readAsStringSync(), extra);
    expect(git(['stash', 'list']), isEmpty);
    await wait(() => field().inputWindow.document.resync().content == disk,
        'target editor reload');
  }, timeout: const Timeout(Duration(minutes: 3)));

  for (final editSource in [false, true]) {
    testWidgets(
        'an unsaved ${editSource ? 'source' : 'target'} editor blocks migration',
        (owner) async {
      await open(owner, editSource: editSource);
      await tester.enterText(editor, dirty);
      await tester.pump(const Duration(milliseconds: 500));
      final document = field().inputWindow.document;
      expect(document.isDirty, isTrue);
      expect(commands.context['scmActiveRepositoryBranchName'], 'main');
      await migrate();
      expect(notices.items.any((n) => n.message.contains('未保存')), isTrue);
      expect(field().inputWindow.document, same(document));
      expect(document.isDirty, isTrue);
      expect(document.resync().content, dirty);
      unchanged();
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
