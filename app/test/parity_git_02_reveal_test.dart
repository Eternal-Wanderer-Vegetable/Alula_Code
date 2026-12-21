import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/path_actions.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/material_tooltip.dart';
import 'helpers/native_drag_drop.dart';

Finder key(String id) => find.byKey(ValueKey(id));
const sample = 'app 😀.txt';
const staged = 'git-s-$sample', working = 'git-w-$sample';
FocusNode listFocus(WidgetTester tester) =>
    tester.widget<Focus>(key('git-changes-list-focus')).focusNode!;
Future<void> toggle(WidgetTester tester, String id) async {
  final modifier = defaultTargetPlatform == TargetPlatform.macOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.tap(key(id));
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Future<void> menu(WidgetTester tester, String id, String item) async {
  await tester.tap(key(id), buttons: kSecondaryMouseButton);
  await tester.pumpAndSettle();
  await tester.tap(key('scm-context-$item'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(mockNativeDragDrop);
  test('platform-specific reveal uses file arguments and parent fallback', () {
    final path = p.absolute("dir 😀", "a'b.txt");
    expect(gitRevealCommand(TargetPlatform.macOS), 'git.revealFileInOS.mac');
    expect(
        gitRevealCommand(TargetPlatform.windows), 'git.revealFileInOS.windows');
    expect(gitRevealCommand(TargetPlatform.linux), 'git.revealFileInOS.linux');
    expect(gitRevealCommand(TargetPlatform.android), isNull);
    final mac = WorkbenchPathActions.revealCommands(path,
            platform: TargetPlatform.macOS)
        .single;
    expect(mac.executable, '/usr/bin/open');
    expect(mac.arguments, ['-R', path]);
    final linux = WorkbenchPathActions.revealCommands(path,
        platform: TargetPlatform.linux);
    expect(linux.first.arguments,
        contains('org.freedesktop.FileManager1.ShowItems'));
    expect(linux.first.arguments.join(' '), contains('a%27b.txt'));
    expect(linux.last.arguments, [p.dirname(path)]);
  });
  testWidgets(
      'selected side identities, keyboard, inline settings and untracked group',
      (tester) async {
    GitStatusEntry entry(String xy, String name) =>
        GitStatusEntry(x: xy[0], y: xy[1], path: name);
    final entries = [
      entry('MM', sample),
      entry(' D', 'gone.txt'),
      entry('??', 'new.txt')
    ];
    final actions = <String>[];
    final selections = <GitFileSelection>[];
    Widget surface({bool show = true, bool diff = true}) => MaterialApp(
        home: Scaffold(
            body: GitChangesList(
                repository: 'left',
                entries: entries,
                untracked: GitUntrackedMode.separate,
                showInlineOpen: show,
                openDiffOnClick: diff,
                onFileAction: (id, selection) async {
                  actions.add(id);
                  selections.add(selection);
                },
                onStage: (_) async {},
                onUnstage: (_) async {},
                onOpen: (entry,
                    {required staged, required preserveFocus}) async {
                  actions.add('diff');
                })));
    await tester.pumpWidget(surface());
    await toggle(tester, staged);
    await toggle(tester, working);
    await tester.tap(key('git-inline-w-$sample'));
    await tester.pumpAndSettle();
    expect(actions.single, 'git.openFile2');
    expect(selections.single.targets.map((t) => t.group),
        [GitChangeGroup.staged, GitChangeGroup.workingTree]);
    expect(listFocus(tester).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    await tester.tap(key('scm-context-open-file'));
    await tester.pumpAndSettle();
    expect(actions.last, 'git.openFile');
    expect(selections.last.targets.length, 2);
    await menu(tester, 'git-w-gone.txt', 'open-file');
    expect(selections.last.targets.single.entry.path, 'gone.txt');
    await tester.tap(key('git-u-new.txt'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(key('scm-context-system'), findsNothing);
    expect(key('scm-context-explorer'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.pumpWidget(surface(diff: false));
    await tester.tap(key('git-inline-s-$sample'));
    expect(actions.last, 'diff');
    await tester.tap(key(staged));
    await tester.pumpAndSettle();
    expect(actions.last, 'git.openFile');
    expect(selections.last.preserveFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(selections.last.preserveFocus, isFalse);
    await tester.pumpWidget(surface(show: false));
    expect(key('git-inline-s-$sample'), findsNothing);
  });
  testWidgets(
      'two roots, deleted paths, dirty document, selection, focus, system and Explorer',
      (tester) async {
    tester.view.physicalSize = const Size(1640, 1120);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-git-reveal-');
    final dir = temp.resolveSymbolicLinksSync();
    final profile = Directory(p.join(dir, 'profile'))..createSync();
    String path(String name) => p.join(profile.path, name);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 120));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    final left = p.join(dir, 'left', 'same'),
        right = p.join(dir, 'right', 'same');
    File file(String root, String name) => File(p.join(root, name));
    const suffix = ' 👩‍💻 e\u0301\r\n';
    for (final root in [left, right]) {
      final side = p.basename(p.dirname(root));
      Directory(root).createSync(recursive: true);
      void git(List<String> args) {
        final r = Process.runSync(
            'git',
            [
              '-c',
              'user.name=fixture',
              '-c',
              'user.email=fixture@example.invalid',
              '-c',
              'commit.gpgsign=false',
              ...args
            ],
            workingDirectory: root);
        expect(r.exitCode, 0, reason: r.stderr.toString());
      }

      git(['init', '-q', '-b', side]);
      for (final name in [sample, 'second.txt', 'gone.txt', 'removed.txt']) {
        file(root, name).writeAsStringSync('base\n');
      }
      git(['add', '.']);
      git(['commit', '-qm', 'first']);
      file(root, sample).writeAsStringSync('staged\n');
      git(['add', sample]);
      file(root, sample).writeAsBytesSync(utf8.encode('\uFEFF$side$suffix'));
      if (root == left) {
        file(root, 'second.txt').writeAsStringSync('second');
        file(root, 'gone.txt').deleteSync();
        git(['rm', '-q', 'removed.txt']);
      }
    }
    final manifest = File(p.join(dir, 'pair.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ]
      }));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'scm.repositories.selectionMode': 'multiple',
    }));
    final center = NotificationCenter()..setDoNotDisturb(true);
    late CommandService commands;
    final reveals = <String>[];
    var revealOk = true;
    final editor = find.byType(RustTextInputField);
    TextEditingValue value() =>
        tester.state<RustTextInputFieldState>(editor).editingValue;
    Future<void> until(bool Function() ready, String label) async {
      for (var i = 0; i < 300; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(
          '$label ${commands.context["scmActiveRepositoryBranchName"]} ${center.items.map((n) => n.message)}');
    }

    bool visible(String id) => key(id).evaluate().isNotEmpty;
    Future<void> active(String name) async {
      await until(
          () =>
              commands.context['scmActiveRepositoryBranchName'] == name &&
              visible(working),
          name);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: center,
      explorerPathRevealer: (path) async {
        reveals.add(path);
        return revealOk;
      },
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    await active('left');
    await tester.tap(key('git-inline-s-$sample'));
    await until(
        () => editor.evaluate().length == 1 && value().text.startsWith('left'),
        'inline');
    expect(listFocus(tester).hasFocus, isTrue);
    const draft = 'draft left 👩‍💻 e\u0301\n';
    await tester.enterText(editor, draft);
    await tester.pump();
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: draft, selection: TextSelection(baseOffset: 2, extentOffset: 5)));
    await tester.pump();
    final before = value();
    expect(before.selection.baseOffset, 2);
    await menu(tester, working, 'open-file');
    await until(() => listFocus(tester).hasFocus, 'return to list');
    expect(value(), before);
    for (final id in [staged, working, 'git-w-gone.txt', 'git-w-second.txt']) {
      await toggle(tester, id);
    }
    await tester.tap(find.byKey(ValueKey(('git-visible', right))));
    await active('right');
    await toggle(tester, working);
    unawaited(commands.execute('git.openFile'));
    await until(() => value().text.startsWith('right'), 'right via command');
    await tester.pumpAndSettle();
    List<Text> tabs() => tester
        .widgetList<Text>(find.byType(Text))
        .where((w) => w.key.toString().contains('editor-tab-label-'))
        .toList();
    expect(tabs().where((w) => w.data!.contains('app')), hasLength(2));
    expect(tabs().any((w) => w.data!.contains('second.txt')), isTrue);
    expect(tabs().any((w) => w.data!.contains('gone.txt')), isFalse);
    expect(tabs().every((w) => w.style!.fontStyle != FontStyle.italic), isTrue);
    expect(listFocus(tester).hasFocus, isTrue);
    await menu(tester, working, 'system');
    await until(() => reveals.isNotEmpty, 'system right');
    expect(reveals.single, file(right, sample).path);
    revealOk = false;
    await menu(tester, working, 'system');
    await until(() => center.items.any((n) => n.message.contains('系统文件管理器')),
        'system failure');
    expect(listFocus(tester).hasFocus, isTrue);
    await menu(tester, working, 'explorer');
    final node = find.byKey(ValueKey((right, file(right, sample).path)));
    await until(() => node.evaluate().isNotEmpty, 'Explorer');
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, contains('tree'));
    await commands.execute('workbench.view.scm');
    await active('right');
    await tester.tap(find.byKey(ValueKey(('git-visible', left))));
    await active('left');
    await tester.tap(key('git-inline-w-$sample'));
    await until(() => value().text == draft, 'left draft');
    expect(value(), before);
    file(left, 'removed.txt').writeAsStringSync('unrelated');
    await menu(tester, 'git-s-removed.txt', 'open-file');
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pumpAndSettle();
    expect(value(), before);
    expect(tabs().any((w) => w.data!.contains('removed.txt')), isFalse);
    file(left, 'second.txt').renameSync(p.join(left, 'moved.txt'));
    await menu(tester, 'git-w-second.txt', 'system');
    await until(
        () => center.items.any((n) => n.message.contains('找不到 second.txt')),
        'moved');
    expect(reveals, hasLength(2));
    expect(listFocus(tester).hasFocus, isTrue);
    file(left, 'moved.txt').renameSync(p.join(left, 'second.txt'));
    await tester.tap(find.byMaterialTooltip('拆分编辑器').first);
    await tester.pumpAndSettle();
    expect(key('editor-tab-strip-editor-2'), findsOneWidget);
    await tester.tap(key('git-inline-w-second.txt'));
    await until(
        () => tabs().any((t) =>
            t.key.toString().contains('editor-tab-label-editor-2-') &&
            t.data!.contains('second.txt')),
        'opened in second group');
    expect(tester.state<RustTextInputFieldState>(editor.first).editingValue,
        before);
    expect(
        file(left, sample).readAsBytesSync(), utf8.encode('\uFEFFleft$suffix'));
    expect(file(right, sample).readAsBytesSync(),
        utf8.encode('\uFEFFright$suffix'));
  },
      variant: TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS
      }));
}
