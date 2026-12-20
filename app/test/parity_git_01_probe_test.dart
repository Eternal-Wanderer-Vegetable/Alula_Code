import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  expect(finder, findsOneWidget);
}

void main() {
  setUpAll(mockNativeDragDrop);

  test('ABI checks disabled, ordered hints, fallback and cancellation',
      () async {
    final core = AlulaCore.load();
    expect(core.abiVersion, expectedAbiVersion);
    final probe = AlulaGitProbe(core);
    Future<Map<String, Object?>> run(List<String> paths,
            {bool enabled = true}) =>
        probe.run(enabled: enabled, paths: paths, excludedRoots: []);
    expect((await run([], enabled: false))['status'], 'disabled');
    final system = await run([]);
    expect(system['status'], 'ready');
    final path = system['path'] as String;
    expect(p.isAbsolute(path), isTrue);
    const missing = '\ufeff不存在 😀 e\u0301\r\n';
    final direct = await run([missing, path]);
    expect(direct['path'], path);
    expect(direct['fallback'], isFalse);
    expect((await run([missing]))['fallback'], isTrue);
    final cancelled = run([]);
    probe.cancel();
    expect((await cancelled)['status'], 'cancelled');
    expect((await run([]))['version'], system['version']);
  });

  test('discovery shares one result until retry or settings change', () async {
    final discovery = GitDiscovery(AlulaCore.load());
    addTearDown(discovery.invalidate);
    expect(discovery.configure(null, const []), isFalse);
    final pending = discovery.resolve();
    expect(discovery.resolve(), same(pending));
    final first = await pending;
    expect(first.path, isNotNull);
    discovery.invalidate();
    expect(discovery.resolve(), isNot(same(pending)));
    expect(discovery.configure(['missing', first.path], const []), isTrue);
    expect((await discovery.resolve()).path, first.path);
    expect(discovery.configure(['missing', first.path], const []), isFalse);
    expect(discovery.configure(first.path, const []), isTrue);
    expect((await discovery.resolve()).fallback, isFalse);
  });

  test('passive refresh handles nested folders and .git files', () async {
    final temp = Directory.systemTemp.createTempSync('alula-probe-marker-');
    addTearDown(() => deleteWatchedFixture(temp));
    final directory = Directory(p.join(temp.path, '子目录'))..createSync();
    final git = GitCli(root: directory.path);
    if (!Platform.environment.containsKey('GIT_DIR') &&
        !Platform.environment.containsKey('GIT_WORK_TREE') &&
        await git.worktreeRoot() == null) {
      expect(await git.mayHaveWorktree(), isFalse);
    }
    File(p.join(temp.path, '.git')).writeAsStringSync('gitdir: /elsewhere');
    expect(await git.mayHaveWorktree(), isTrue);
    Directory(p.join(directory.path, '.git')).createSync();
    expect(await git.mayHaveWorktree(), isTrue);
  });

  test('all commands use the selection and respect version capabilities',
      () async {
    const path = '/工具 😀/git';
    var tool = const GitInstallation('legacy', path: path, version: '1.9.5');
    final calls = <List<String>>[];
    final git = GitCli(
        root: '/repo',
        resolveInstallation: () async => tool,
        runner: (exe, args, {workingDirectory}) async {
          calls.add([exe, ...args]);
          return ProcessResult(1, 0, '', '');
        });
    await git.status(expandUntracked: true);
    expect(calls.single,
        [path, 'status', '--porcelain', '-z', '--untracked-files=all']);
    tool = const GitInstallation('ready', path: path, optionalLocks: true);
    await git.status();
    expect(calls.last,
        [path, '--no-optional-locks', 'status', '--porcelain', '-z']);
    tool = const GitInstallation('disabled');
    await expectLater(git.stage(['a']), throwsA(isA<GitUnavailable>()));
    expect(calls, hasLength(2));
  });

  testWidgets('SCM refresh follows setting changes without losing edits',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-git-probe-');
    File file(String path) => File(p.join(temp.path, path));
    final root = Directory(file('仓库 A😀').path)..createSync();
    final settings = file('settings.json');
    final doc = File(p.join(root.path, 'tracked.txt'));
    List<int> bytes(String text) =>
        [0xef, 0xbb, 0xbf, ...utf8.encode('$text\r\n')];
    doc.writeAsBytesSync(bytes('base'));
    void configure(bool enabled) => settings.writeAsStringSync(jsonEncode({
          'git.enabled': enabled,
          'git.path': [file('不存在 😀').path],
        }));
    configure(false);
    await tester.runAsync(() async {
      for (final args in [
        ['init', '-q'],
        ['add', 'tracked.txt'],
        [
          '-c',
          'user.name=Test',
          '-c',
          'user.email=test@example.invalid',
          'commit',
          '-qm',
          'base'
        ],
      ]) {
        final r = await Process.run('git', args, workingDirectory: root.path);
        expect(r.exitCode, 0, reason: r.stderr.toString());
      }
    });
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, temp);
      await deleteWatchedFixture(temp, tester: tester);
    });
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root.path,
      layoutStore: LayoutStore(path: file('layout.json').path),
      sessionStore: SessionStore(path: file('session.json').path),
      keybindingsStore: KeybindingsStore(path: file('keys.json').path),
      recentHistoryPath: file('recent.json').path,
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('explorer-node:${doc.path}')));
    await tester.pumpAndSettle();
    const text = 'dirty 😀 👩‍💻 e\u0301';
    await tester.enterText(find.byType(RustTextInputField), '$text\n');
    await tester.pump();
    unawaited(commands.execute('workbench.view.scm'));
    await tester.pumpAndSettle();
    final disabled = find.textContaining('Git 已禁用');
    final input = find.byKey(const ValueKey('commit-input'));
    expect(disabled, findsOneWidget);
    expect(commands.isEnabled('git.refresh'), isFalse);

    configure(true);
    await waitFor(tester, input);
    expect(commands.isEnabled('git.refresh'), isTrue);
    expect(doc.readAsBytesSync(), bytes('base'));
    configure(false);
    await waitFor(tester, disabled);
    expect(input, findsNothing);
    expect(commands.isEnabled('git.refresh'), isFalse);
    await tester.tap(find.byType(RustTextInputField));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(doc.readAsBytesSync(), bytes(text));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty window can retry Git and save a loose file',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-git-empty-');
    File file(String path) => File(p.join(temp.path, path));
    final doc = file('独立 😀.txt')..writeAsStringSync('original');
    file('settings.json').writeAsStringSync(jsonEncode({
      'git.path': file('无效 路径').path,
      'workbench.localHistory.enabled': false,
    }));
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, temp);
      await deleteWatchedFixture(temp, tester: tester);
    });
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      startupFile: doc.path,
      useDesktopStartupEditor: true,
      layoutStore: LayoutStore(path: file('layout.json').path),
      sessionStore: SessionStore(path: file('session.json').path),
      keybindingsStore: KeybindingsStore(path: file('keys.json').path),
      recentHistoryPath: file('recent.json').path,
      onCommandServiceReady: (s) => commands = s,
    )));

    final editor = find.byType(RustTextInputField);
    await waitFor(tester, editor);
    unawaited(commands.execute('workbench.view.scm'));
    await tester.pumpAndSettle();
    final fallback = find.textContaining('已回退到系统 Git');
    await waitFor(tester, fallback);
    expect(commands.isEnabled('git.refresh'), isFalse);
    final retry = find.byKey(const ValueKey('git-probe-retry'));
    await tester.tap(retry);
    await tester.pump();
    await tester.enterText(editor, 'saved 😀');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(doc.readAsStringSync(), 'saved 😀');
    expect(tester.takeException(), isNull);
  });
}
