import 'dart:convert';
import 'dart:io';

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
  late Directory profile;
  late NotificationCenter notices;
  late CommandService commands;
  late String first, second, extra;
  late List<String> launches;
  const name = '中文 👋.txt';
  final bytes = utf8.encode('\uFEFF已有文件 😀\r\n');
  String path(String leaf) => p.join(profile.path, leaf);
  File file(String folder) => File(p.join(folder, name));
  File head(String folder) => File(p.join(folder, '.git', 'HEAD'));
  Finder key<T>(T value) => find.byKey(ValueKey<T>(value));
  final init = key('git-init');

  Future<void> until(bool Function() ready, String label) async {
    for (var i = 0; i < 360; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail(
        '$label, ${commands.context["gitOpenRepositoryCount"]}, ${notices.items.map((n) => n.message)}');
  }

  Future<void> open(WidgetTester owner,
      {bool empty = false,
      bool multi = false,
      bool enabled = true,
      bool automatic = false,
      String branch = 'main'}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-init-ui-');
    profile = Directory(temp.resolveSymbolicLinksSync());
    notices = NotificationCenter()..setDoNotDisturb(true);
    launches = [];
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    first = path('甲 😀');
    second = path('乙 中文');
    extra = path('外部');
    for (final folder in [first, second, extra]) {
      Directory(folder).createSync();
      file(folder).writeAsBytesSync(bytes);
    }
    final manifest = File(path('pair.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': first, 'name': 'A'},
          {'path': second, 'name': 'B'}
        ]
      }));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.enabled': enabled,
      'git.autorefresh': automatic,
      'git.autoRepositoryDetection': false,
      'git.defaultBranchName': branch,
      'git.branchWhitespaceChar': '_',
      'git.autofetch': false,
      'git.openRepositoryInParentFolders': 'never',
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: empty ? null : (multi ? manifest.path : first),
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: notices,
      workspaceWindowLauncher: (entry, {additionalFiles}) async =>
          launches.add(entry.path),
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    await tester.pumpAndSettle();
    expect(commands.byId('git.init')?.title, '初始化仓库');
    expect(commands.isEnabled('git.init'), enabled);
    if (!empty && enabled) {
      await until(() => init.evaluate().isNotEmpty, 'SCM welcome');
    }
  }

  Future<void> tap(Finder item) async {
    await until(() => item.evaluate().isNotEmpty, 'action $item');
    await tester.ensureVisible(item);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
  }

  Future<void> finish(Future<CommandExecutionStatus> task) async {
    CommandExecutionStatus? status;
    final end = task.then((s) => status = s);
    await until(() => status != null, 'git.init');
    expect(await end, CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> choose(String folder) async {
    final field = find.byType(TextFormField);
    await until(() => field.evaluate().isNotEmpty, 'directory dialog');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(field, folder);
    await tap(find.widgetWithText(FilledButton, '初始化仓库').last);
  }

  Future<void> active(String folder, String branch) async {
    final list = find.byType(GitChangesList);
    await until(
        () =>
            commands.context['scmActiveRepositoryBranchName'] == branch &&
            commands.context['git.initInProgress'] != true &&
            list.evaluate().isNotEmpty &&
            tester.widget<GitChangesList>(list.first).repository == folder,
        'new repository');
    final changes = tester.widget<GitChangesList>(list.first);
    expect(changes.entries.single.path, name);
    expect(changes.entries.single.isUntracked, isTrue);
    expect(commands.context['git.head'], '');
    expect(commands.context['gitOpenRepositoryCount'], 1);
    expect(commands.isEnabled('git.init'), isTrue);
    expect(head(folder).readAsStringSync().trim(), 'ref: refs/heads/$branch');
    expect(file(folder).readAsBytesSync(), bytes);
    expect(key('commit-input'), findsOneWidget);
  }

  testWidgets(
      'single-folder welcome initializes directly and publishes unborn SCM',
      (owner) async {
    await open(owner, branch: '--first branch', automatic: true);
    await tap(init);
    await active(first, 'first_branch');
    expect(head(second).existsSync(), isFalse);
    expect(notices.items.where((n) => n.sourceId == 'alula.git'), isEmpty);
  });

  testWidgets('multi-root can cancel or select just the second root',
      (owner) async {
    await open(owner, multi: true);
    await tap(init);
    expect(commands.isEnabled('git.init'), isFalse);
    expect(find.text(first), findsWidgets);
    expect(find.text(second), findsWidgets);
    await tap(find.text('取消'));
    await until(() => commands.isEnabled('git.init'), 'picker closed');
    expect(head(first).existsSync() || head(second).existsSync(), isFalse);
    final task = commands.execute('git.init');
    await tap(key(('git-init-root', second)));
    await finish(task);
    await active(second, 'main');
    expect(head(first).existsSync(), isFalse);
  });

  testWidgets(
      'empty window can cancel directory or HOME warning and open only in SCM',
      (owner) async {
    await open(owner, empty: true);
    expect(init, findsNothing);
    final cancelled = commands.execute('git.init');
    await tap(find.text('取消'));
    await finish(cancelled);
    final warning = commands.execute('git.init');
    await tap(find.widgetWithText(FilledButton, '初始化仓库'));
    await until(() => key('git-init-confirm-home').evaluate().isNotEmpty,
        'HOME warning');
    await tap(find.text('取消').last);
    await finish(warning);
    final task = commands.execute('git.init');
    await choose(extra);
    await tap(find.text('仅在源代码管理中打开'));
    await finish(task);
    await active(extra, 'main');
    expect(launches, isEmpty);
  });

  for (final choice in ['打开', '在新窗口中打开', '添加到工作区']) {
    testWidgets('external directory offers $choice after creation',
        (owner) async {
      await open(owner);
      final task = commands.execute('git.init');
      await tap(key('git-init-choose'));
      await choose(extra);
      await tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text(choice)));
      await finish(task);
      if (choice == '在新窗口中打开') {
        expect(launches, [extra]);
        expect(commands.context['gitOpenRepositoryCount'], 0);
      } else {
        await active(extra, 'main');
        expect(launches, isEmpty);
      }
      expect(head(first).existsSync(), isFalse);
      expect(head(extra).existsSync(), isTrue);
      expect(file(extra).readAsBytesSync(), bytes);
    });
  }

  testWidgets(
      'existing root and nested folder are rejected without another write',
      (owner) async {
    await open(owner);
    await tap(init);
    await active(first, 'main');
    final config = File(p.join(first, '.git', 'config'));
    final configBytes = config.readAsBytesSync();
    final again = commands.execute('git.init');
    await tap(key(('git-init-root', first)));
    await finish(again);
    expect(notices.items.any((n) => n.message.contains('未重新初始化')), isTrue);
    final nested = Directory(p.join(first, 'nested'))..createSync();
    final task = commands.execute('git.init');
    await tap(key('git-init-choose'));
    await choose(nested.path);
    await finish(task);
    expect(notices.items.any((n) => n.message.contains('未创建嵌套仓库')), isTrue);
    expect(nested.listSync(), isEmpty);
    expect(config.readAsBytesSync(), configBytes);
    expect(file(first).readAsBytesSync(), bytes);
  });

  testWidgets('invalid initial branch is rejected before creating metadata',
      (owner) async {
    await open(owner, branch: 'x?y');
    await tap(init);
    await until(
        () => notices.items
            .any((n) => n.message.contains('git.defaultBranchName')),
        'invalid branch');
    expect(Directory(p.join(first, '.git')).existsSync(), isFalse);
    expect(file(first).readAsBytesSync(), bytes);
  });

  testWidgets('disabled Git hides initialization', (owner) async {
    await open(owner, enabled: false);
    expect(init, findsNothing);
    expect(head(first).existsSync(), isFalse);
  });
}
