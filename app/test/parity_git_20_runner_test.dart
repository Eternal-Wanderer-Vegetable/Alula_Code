import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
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

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
      'SCM slow status allows save, switches root and retires descendants',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-git-runner-');
    String path(String name) => p.join(profile.path, name);
    final exe = path(Platform.isWindows ? '工具 😀.exe' : '工具 😀');
    final first = Directory(path('仓库 A😀'))..createSync();
    final second = Directory(path('仓库 B'))..createSync();
    File mode(Directory root) => File(p.join(root.path, '.git', 'runner-mode'));
    List<int> bytes(String text) =>
        [0xef, 0xbb, 0xbf, ...utf8.encode('$text\r\n')];
    File doc(Directory root) => File(p.join(root.path, 'file.txt'));
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    await tester.runAsync(() async {
      final build = await Process.run('rustc',
          ['../tools/vscode-parity/fixtures/git-20/runner.rs', '-o', exe]);
      expect(build.exitCode, 0, reason: build.stderr.toString());
      for (final root in [first, second]) {
        doc(root).writeAsBytesSync(bytes('base'));
        for (final args in [
          ['init', '-b', 'main'],
          ['add', 'file.txt'],
          [
            '-c',
            'user.name=Test',
            '-c',
            'user.email=user@example.invalid',
            'commit',
            '-qm',
            'base'
          ]
        ]) {
          final result =
              await Process.run('git', args, workingDirectory: root.path);
          expect(result.exitCode, 0, reason: result.stderr.toString());
        }
        mode(root).writeAsStringSync('slow');
      }
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'git.path': exe,
      'security.workspace.trust.enabled': false,
    }));
    late CommandService commands;
    final core = AlulaCore.load();
    bool active(Directory dir) => core.runtime
        .processSnapshot()
        .where((row) =>
            row.kind == 'git' &&
            row.label == 'git status' &&
            row.workspace == dir.path &&
            row.name == p.basename(exe))
        .any((row) => row.parentPid == row.rootPid);
    Future<void> until(bool Function() condition, String reason) async {
      for (var i = 0; i < 120; i++) {
        if (condition()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(reason);
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: first.path,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    await until(() => active(first), 'first tree');
    await tester.tap(find.byKey(ValueKey('explorer-node:${doc(first).path}')));
    await tester.pumpAndSettle();
    const text = 'edit 👨‍💻 e\u0301';
    await tester.enterText(find.byType(RustTextInputField), '$text\n');
    await tester.pump();
    expect(active(first), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(doc(first).readAsBytesSync(), bytes(text));
    await until(() => active(first), 'refreshed tree');
    final switching = commands.execute('file.openFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.labelText == '文件夹路径'),
        second.path);
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(await switching, CommandExecutionStatus.executed);
    await until(() => active(second), 'second tree');
    expect(
        core.runtime
            .processSnapshot()
            .where((row) => row.kind == 'git' && row.workspace == first.path),
        isEmpty);
    await tester.runAsync(() async {
      File(p.join(second.path, 'staged.txt')).writeAsStringSync('staged');
      final result = await Process.run('git', ['add', 'staged.txt'],
          workingDirectory: second.path);
      expect(result.exitCode, 0);
    });
    mode(second).writeAsStringSync('normal');
    unawaited(commands.execute('workbench.view.scm'));
    await tester.pumpAndSettle();
    unawaited(commands.execute('git.refresh'));
    final input = find.byKey(const ValueKey('commit-input'));
    await until(
        () => input.evaluate().isNotEmpty, 'refresh after cancellation');
    expect(find.textContaining('stale.txt'), findsNothing);
    expect(doc(second).readAsBytesSync(), bytes('base'));
    mode(second).writeAsStringSync('late');
    unawaited(commands.execute('git.refresh'));
    await until(() => active(second), 'late status');
    mode(second).writeAsStringSync('normal');
    unawaited(commands.execute('git.refresh'));
    await until(() => !active(second), 'cancelled late status');
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 650)));
    await tester.pump();
    expect(find.textContaining('stale.txt'), findsNothing);

    mode(second).writeAsStringSync('verbose');
    await tester.enterText(input, 'keep message');
    await tester.tap(find.byKey(const ValueKey('commit-button')));
    await until(() => File(p.join(second.path, '.git', 'reread')).existsSync(),
        'reread after uncertain write');
    await until(() => find.textContaining('verified.txt').evaluate().isNotEmpty,
        'display fresh result');
    expect(tester.widget<TextField>(input).controller!.text, 'keep message');

    mode(second).writeAsStringSync('slow');
    unawaited(commands.execute('git.refresh'));
    await until(() => active(second), 'tree before dispose');
    await tester.pumpWidget(const SizedBox.shrink());
    await until(
        () => core.runtime
            .processSnapshot()
            .where((row) => row.kind == 'git' && row.workspace == second.path)
            .isEmpty,
        'dispose');
    expect(tester.takeException(), isNull);
  });
}
