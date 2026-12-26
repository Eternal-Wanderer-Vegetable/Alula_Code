import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_blame_host.dart';
import 'package:alula_app/git/git_blame_hover.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

Finder key(String name) => find.byKey(ValueKey(name));
final status = key('git-blame-status');
final hover = key('git-blame-hover');

Future<void> until(
    WidgetTester tester, bool Function() done, String name) async {
  for (int i = 0; i < 250; i++) {
    if (done()) return;
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 80));
  }
  fail('Timeout waiting for $name');
}

Future<TestGesture> mouseOver(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 350));
  return mouse;
}

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'a late commit cannot survive escape, a same-path root switch or disable',
      (tester) async {
    final pending = <Completer<void>>[];
    final first = '1' * 40, second = '2' * 40;
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final document = Object();
    final stamp = Object();
    var root = 'first';
    var enabled = true;
    Future<ProcessResult> run(String exe, List<String> args,
        {String? workingDirectory}) async {
      final owner = p.basename(workingDirectory!);
      final id = owner == 'first' ? first : second;
      switch (args.first) {
        case 'cat-file':
          return ProcessResult(
              1, 0, args[1] == '-s' ? '4' : utf8.encode('one\n'), '');
        case 'blame':
          return ProcessResult(
              1,
              0,
              '$id 1 1 1\nauthor $owner\nauthor-mail <a@b>\nauthor-time 3\nsummary base\nfilename file\n',
              '');
        case 'log':
          final wait = Completer<void>();
          pending.add(wait);
          await wait.future;
          return ProcessResult(
              1,
              0,
              [id, first, owner, 'a@b', '3', 'late $owner', ''].join('\x00'),
              '');
        default:
          fail('cancelled request continued to $args');
      }
    }

    GitBlameSource active() {
      final owner = root;
      return GitBlameSource(
          git: GitCli(root: p.absolute(root), runner: run),
          document: document,
          version: 1,
          snapshot: stamp,
          commit: root == 'first' ? first : second,
          path: 'file',
          readText: () => 'one\n',
          isCurrent: () => root == owner);
    }

    Future<void> build() async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: GitBlameHost(
                  active: active,
                  child: Center(
                      child: enabled
                          ? GitBlameStatus(
                              document: document,
                              line: () => 1,
                              edits: () => null,
                              focus: focus,
                              template: r'${authorName}',
                              actions: GitBlameActions(
                                  revision: 0,
                                  shortLength: 7,
                                  similarity: 50,
                                  error: fail,
                                  settings: () => fail('settings'),
                                  open: (_, __) => fail('open')),
                            )
                          : const SizedBox.shrink())))));
      if (enabled) {
        await until(tester, () => find.text(root).evaluate().isNotEmpty, root);
      }
    }

    await build();
    for (int i = 0; i < 3; i++) {
      final mouse = await mouseOver(tester, status);
      expect(pending, hasLength(i + 1));
      expect(hover, findsOneWidget);
      await mouse.removePointer();
      if (i == 0) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        if (i == 1) {
          root = 'second';
        } else {
          enabled = false;
        }
        await build();
      }
      pending[i].complete();
      await tester.pumpAndSettle();
      expect(hover, findsNothing);
      expect(find.textContaining('late '), findsNothing);
      if (enabled) expect(find.text(root), findsOneWidget);
    }
    expect(status, findsNothing);
  });

  testWidgets(
      'status, inline hover and actions follow the active line without editing',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-hover-');
    String path(String name) => p.join(profile.path, name);
    final root = Directory(path('root'))..createSync();
    String git(List<String> args) {
      final result = Process.runSync('git', args,
          workingDirectory: root.path, stdoutEncoding: utf8);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      return (result.stdout as String).trim();
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    const name = '中文 😀.txt';
    final file = File(p.join(root.path, name));
    void write(String second, String third) =>
        file.writeAsStringSync('\uFEFF👩‍💻 e\u0301\r\n$second\r\n$third\r\n');
    write('second', 'third');
    git(['add', '.']);
    git(['commit', '-qm', 'base', '-m', 'body']);
    final hash = git(['rev-parse', 'HEAD']);
    git(['commit', '-q', '--allow-empty', '-m', 'newer']);
    final head = git(['rev-parse', 'HEAD']);
    write('staged', 'third');
    git(['add', '.']);
    write('staged', 'working');
    final disk = file.readAsBytesSync();
    final index = git(['ls-files', '--stage', '-z']);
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
        ],
      });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.blame.editorDecoration.enabled': true,
      'git.blame.statusBarItem.template': r'${authorName} · ${hashShort}',
      'git.commitShortHashLength': 10,
    }));
    tester.view.physicalSize = const Size(1900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (s) => commands = s)));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    await until(tester, () => status.evaluate().isNotEmpty, 'default status');
    final input =
        tester.widget<TextField>(key('rust-bounded-text-input').first);
    final controller = input.controller!;
    final original = controller.text;
    Future<void> move(int offset) async {
      input.focusNode!.requestFocus();
      controller.selection = TextSelection.collapsed(offset: offset);
      await tester.pumpAndSettle();
    }

    await move(1);
    final label = 'Alice · ${hash.substring(0, 10)}';
    expect(find.descendant(of: status, matching: find.text(label)),
        findsOneWidget);
    final mouse = await mouseOver(tester, status);
    await until(tester,
        () => find.textContaining('1 个文件变更').evaluate().isNotEmpty, 'stats');
    expect(find.textContaining('alice@example.invalid'), findsOneWidget);
    expect(find.textContaining('body'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(key('git-blame-copy')));
    await tester.pump();
    await tester.tap(key('git-blame-copy'));
    await tester.pumpAndSettle();
    expect(copied, [hash]);
    expect(hover, findsNothing);
    await mouse.moveTo(tester.getCenter(key('editor-line-end-1')));
    await tester.pump(const Duration(milliseconds: 350));
    await until(tester, () => hover.evaluate().isNotEmpty, 'inline hover');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(hover, findsNothing);
    await mouse.removePointer();
    await move(original.indexOf('staged'));
    expect(find.descendant(of: status, matching: find.text('尚未提交（已暂存）')),
        findsOneWidget);
    await move(original.indexOf('working'));
    expect(find.descendant(of: status, matching: find.text('尚未提交')),
        findsOneWidget);
    await tester.tap(status);
    await tester.pumpAndSettle();
    expect(key('git-multi'), findsNothing);
    await move(original.length);
    expect(status, findsNothing);
    await move(1);
    final settings = File(path('settings.json'));
    settings.writeAsStringSync(jsonEncode({
      ...jsonDecode(settings.readAsStringSync()) as Map<String, dynamic>,
      'git.blame.editorDecoration.disableHover': true,
    }));
    const toggle = 'git.blame.toggleStatusBarItem';
    await commands.execute(toggle);
    await tester.pumpAndSettle();
    expect(status, findsNothing);
    expect(key('editor-line-end-1'), findsOneWidget);
    final disabled = await mouseOver(tester, key('editor-line-end-1'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(hover, findsNothing);
    await disabled.removePointer();
    await commands.execute(toggle);
    await tester.pumpAndSettle();
    expect(status, findsOneWidget);
    final focus = tester
        .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
        .keyboardFocus!;
    await commands.execute('workbench.action.focusStatusBar');
    await tester.pumpAndSettle();
    for (int i = 0;
        i < 8 && !focus.entry(StatusBarEntry.gitBlame).hasFocus;
        i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(focus.entry(StatusBarEntry.gitBlame).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input.focusNode!.hasFocus, isTrue);
    await tester.tap(status);
    await until(
        tester,
        () => key('git-multi-list-commit-$hash').evaluate().isNotEmpty,
        'original commit');
    expect(key('git-multi-file-$name'), findsOneWidget);
    expect(tester.widget<Text>(key('git-multi-title')).data,
        startsWith('${hash.substring(0, 10)} - base'));
    expect(controller.text, original);
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['ls-files', '--stage', '-z']), index);
    expect(file.readAsBytesSync(), disk);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
