import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_changes_list.dart';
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
  late NotificationCenter notices;
  late CommandService commands;
  late SessionStore session;
  late String src, target, first, second;
  late File draft;
  final launched = <String>[];
  const dirty = '未保存 👩‍💻', bytes = [0, 13, 10, 255];
  Finder key(String id) => find.byKey(ValueKey(id));

  Future<void> until(bool Function() ready, String label) async {
    for (var i = 0; i < 500; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail(
        '$label ${commands.context["gitOpenRepositoryCount"]} ${notices.items.map((n) => n.message)}');
  }

  Future<void> tap(Finder item) async {
    await until(() => item.evaluate().isNotEmpty, 'action $item');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
  }

  void preserved() {
    final doc = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, dirty);
    expect(draft.readAsStringSync(), 'disk');
    expect(session.tryLoad()?['workspace'], first);
  }

  Future<void> open(WidgetTester owner,
      {int roots = 1, String? policy, bool failWindow = false}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-afterclone-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    notices = NotificationCenter()..setDoNotDisturb(true);
    launched.clear();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    src = path('source repo.git');
    final parent = path('目标 😀');
    target = p.join(parent, 'source repo');
    first = path('甲');
    second = path('乙');
    for (final d in [src, first, second, parent]) {
      Directory(d).createSync();
    }
    void git(List<String> args) {
      final r = Process.runSync('git', args, workingDirectory: src);
      expect(r.exitCode, 0, reason: r.stderr.toString());
    }

    git(['init', '-b', 'trunk']);
    File(p.join(src, 'file.bin')).writeAsBytesSync(bytes);
    git(['add', 'file.bin']);
    git([
      '-c',
      'user.name=Clone',
      '-c',
      'user.email=test@example.invalid',
      '-c',
      'commit.gpgSign=false',
      'commit',
      '-m',
      'seed'
    ]);
    final manifest = File(path('pair.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': first},
          {'path': second}
        ]
      }));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.autoRepositoryDetection': false,
      'git.defaultCloneDirectory': parent,
      if (policy != null) 'git.openAfterClone': policy,
      'git.autofetch': false,
      'git.openRepositoryInParentFolders': 'never',
    }));
    session = SessionStore(path: path('session.json'));
    if (roots == 1) {
      draft = File(p.join(first, 'draft.txt'))..writeAsStringSync('disk');
      session.save({
        'v': 1,
        'focused': 'editor',
        'workspace': first,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': draft.path}
            ]
          }
        ]
      });
    }
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: roots == 0
          ? null
          : roots == 2
              ? manifest.path
              : first,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: session,
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: notices,
      workspaceWindowLauncher: (entry, {additionalFiles}) async {
        launched.add(entry.path);
        if (failWindow) throw const FileSystemException('unavailable');
      },
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    if (roots == 1) {
      await tester.enterText(key('rust-bounded-text-input'), dirty);
      await tester.pump(const Duration(milliseconds: 600));
      preserved();
    }
    await commands.execute('workbench.view.scm');
    await tester.pumpAndSettle();
    expect(commands.byId('git.continueInLocalClone'), isNull);
  }

  Future<void> clone(
      {String? choose, Future<void> Function()? interact}) async {
    CommandExecutionStatus? status;
    final task =
        commands.execute('git.clone', arguments: src).then((s) => status = s);
    await tap(find.widgetWithText(FilledButton, '克隆'));
    if (choose != null) await tap(key('git-clone-$choose'));
    await interact?.call();
    await until(() => status != null, 'clone');
    expect(await task, CommandExecutionStatus.executed);
    await tester.pump(const Duration(seconds: 1));
    expect(File(p.join(target, 'file.bin')).readAsBytesSync(), bytes);
    expect(File(p.join(target, '.git', 'HEAD')).readAsStringSync().trim(),
        'ref: refs/heads/trunk');
  }

  Future<void> active() async {
    final list = find.byType(GitChangesList);
    await until(
        () =>
            commands.context['scmActiveRepositoryBranchName'] == 'trunk' &&
            list.evaluate().isNotEmpty &&
            tester.widget<GitChangesList>(list.first).repository == target,
        'active clone');
    expect(commands.context['gitOpenRepositoryCount'], 1);
    expect(launched, isEmpty);
  }

  testWidgets('empty window offers open but no add', (owner) async {
    await open(owner, roots: 0);
    await clone(interact: () async {
      await until(() => key('git-clone-here').evaluate().isNotEmpty, 'choice');
      expect(key('git-clone-add'), findsNothing);
      expect(key('git-clone-window'), findsOneWidget);
      await tap(key('git-clone-here'));
    });
    await active();
    expect(session.tryLoad()?['workspace'], target);
  });
  for (final (roots, policy) in [(0, 'whenNoFolderOpen'), (2, 'always')]) {
    testWidgets('$policy replaces $roots roots automatically', (owner) async {
      await open(owner, roots: roots, policy: policy);
      await clone();
      await active();
      expect(session.tryLoad()?['workspace'], target);
      expect(session.tryLoad()?['workspaceFolders'], isNull);
    });
  }
  for (final roots in [1, 2]) {
    testWidgets('add to $roots roots and ignore duplicate folder',
        (owner) async {
      await open(owner,
          roots: roots, policy: roots == 1 ? 'whenNoFolderOpen' : 'prompt');
      await clone(choose: 'add');
      await active();
      final expected = [first, if (roots == 2) second, target];
      expect(session.tryLoad()?['workspaceFolders'], expected);
      final add = commands.execute('workbench.action.addRootFolder');
      await tester.pumpAndSettle();
      await tester.enterText(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField)),
          target);
      await tap(find.widgetWithText(FilledButton, '添加'));
      await add;
      await tester.pump(const Duration(seconds: 1));
      expect(session.tryLoad()?['workspaceFolders'], expected);
      await active();
      if (roots == 1) preserved();
    });
  }
  for (final choice in ['later', 'window', 'failure', 'cancel', 'moved']) {
    testWidgets('$choice keeps the checkout and original unsaved buffer',
        (owner) async {
      await open(owner,
          policy: choice == 'failure'
              ? 'alwaysNewWindow'
              : choice == 'moved'
                  ? 'always'
                  : null,
          failWindow: choice == 'failure');
      await clone(
          choose: switch (choice) {
            'failure' || 'moved' => null,
            'cancel' => 'here',
            _ => choice
          },
          interact: () async {
            if (choice == 'cancel') await tap(key('editor-close-cancel'));
            if (choice == 'moved') {
              await until(
                  () => key('editor-close-dirty-dialog').evaluate().isNotEmpty,
                  'dirty');
              Directory(target).renameSync('$target-moved');
              Directory(target).createSync();
              await tap(key('editor-close-discard'));
              target = '$target-moved';
            }
          });
      preserved();
      expect(launched, [if (choice == 'window' || choice == 'failure') target]);
      expect(commands.context['gitOpenRepositoryCount'], 0);
      if (choice == 'moved') {
        expect(notices.items.any((n) => n.message.contains('目标目录')), isTrue);
      }
    });
  }
}
