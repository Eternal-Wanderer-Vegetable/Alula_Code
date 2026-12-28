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
  late WidgetTester tester;
  late Directory profile;
  late NotificationCenter notices;
  late CommandService commands;
  late String src, parent;
  String path(String leaf) => p.join(profile.path, leaf);
  final clone = find.byKey(const ValueKey('git-clone'));
  final source = find.byKey(const ValueKey('git-clone-source'));
  final field = find.byType(TextFormField);

  Future<void> until(bool Function() ready, String label) async {
    for (var i = 0; i < 360; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail('$label ${notices.items.map((n) => n.message)}');
  }

  Future<void> open(WidgetTester owner,
      {bool empty = false, bool enabled = true}) async {
    tester = owner;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-clone-ui-');
    profile = Directory(temp.resolveSymbolicLinksSync());
    notices = NotificationCenter()..setDoNotDisturb(true);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    src = path('source repo.git');
    parent = path('克隆 位置');
    Directory(parent).createSync();
    Directory(path('workspace')).createSync();
    expect(Process.runSync('git', ['init', '--bare', src]).exitCode, 0);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.enabled': enabled,
      'git.autorefresh': false,
      'git.autoRepositoryDetection': false,
      'git.defaultCloneDirectory': empty ? '~/clones' : parent,
      'git.autofetch': false,
      'git.openRepositoryInParentFolders': 'never',
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: empty ? null : path('workspace'),
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: notices,
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    await tester.pumpAndSettle();
    expect(commands.byId('git.clone')?.title, '克隆');
    expect(commands.isEnabled('git.clone'), enabled);
    if (enabled) await until(() => clone.evaluate().isNotEmpty, 'SCM welcome');
  }

  Future<void> tap(Finder item) async {
    await until(() => item.evaluate().isNotEmpty, 'action $item');
    await tester.ensureVisible(item);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
  }

  testWidgets(
      'welcome accepts a local source, blocks duplicate entry and uses the configured parent',
      (owner) async {
    await open(owner);
    await tap(clone);
    expect(commands.isEnabled('git.clone'), isFalse);
    await tester.enterText(source, 'git clone "$src"');
    await tap(find.text('选择父目录'));
    expect(tester.widget<TextFormField>(field).initialValue, parent);
    await tap(find.widgetWithText(FilledButton, '克隆'));
    await tap(find.byKey(const ValueKey('git-clone-later')));
    await until(() => commands.isEnabled('git.clone'), 'clone complete');
    final target = p.join(parent, 'source repo');
    expect(File(p.join(target, '.git', 'HEAD')).existsSync(), isTrue,
        reason: notices.items.map((n) => n.message).toString());
    expect(notices.items.any((n) => n.message.contains(target)), isTrue);
    expect(commands.context['gitOpenRepositoryCount'], 0);
  });
  testWidgets(
      'empty window validates input and cancels both pickers without logging the raw source',
      (owner) async {
    await open(owner, empty: true);
    await tap(clone);
    await tester.enterText(source, 'https://name:SECRET@example.org/test');
    await tap(find.text('选择父目录'));
    expect(find.textContaining('口令'), findsOneWidget);
    await tap(find.text('取消'));
    final task =
        commands.execute('git.clone', arguments: Uri.file(src).toString());
    await until(() => field.evaluate().isNotEmpty, 'parent');
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE']!;
    expect(tester.widget<TextFormField>(field).initialValue,
        p.normalize(p.join(home, 'clones')));
    await tap(find.text('取消'));
    expect(await task, CommandExecutionStatus.executed);
    expect(Directory(parent).listSync(), isEmpty);
    expect(notices.items.any((n) => n.message.contains('SECRET')), isFalse);
    expect(commands.isEnabled('git.clone'), isTrue);
  });
  testWidgets('disabled Git hides the clone action', (owner) async {
    await open(owner, enabled: false);
    expect(clone, findsNothing);
  });
}
