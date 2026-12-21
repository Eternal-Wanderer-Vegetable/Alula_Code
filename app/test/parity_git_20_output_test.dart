import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/git/git_output_panel.dart';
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
  late Directory profile;
  String path(String name) => p.join(profile.path, name);
  String root(String id) => p.join(profile.path, id, 'repo');
  File marker(String id, String name) => File(p.join(root(id), '.git', name));
  void mode(String id, String value) =>
      marker(id, 'output-mode').writeAsStringSync(value);
  late String exe;
  void checkSafe(String value) {
    for (final text in [
      'CANARY',
      'example.invalid',
      'Bearer',
      profile.path,
      'Authorization'
    ]) {
      expect(value, isNot(contains(text)));
    }
  }

  setUpAll(() async {
    mockNativeDragDrop();
    profile = Directory.systemTemp.createTempSync('alula-output-');
    exe = path(Platform.isWindows ? 'tool.exe' : 'tool');
    final build = await Process.run('rustc',
        ['../tools/vscode-parity/fixtures/git-20/output.rs', '-o', exe]);
    expect(build.exitCode, 0, reason: build.stderr.toString());
    for (final id in ['a', 'b']) {
      Directory(root(id)).createSync(recursive: true);
      final seed = File(p.join(root(id), 'seed.txt'))
        ..writeAsStringSync('\uFEFFbase😀\r\n');
      for (final args in [
        ['init', '-b', 'main'],
        [
          'remote',
          'add',
          'origin',
          'https://test:REMOTE_CANARY@example.invalid/a?key=QUERY_CANARY'
        ],
        ['add', 'seed.txt'],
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
            await Process.run('git', args, workingDirectory: root(id));
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }
      seed.writeAsStringSync('\uFEFFedit😀\r\n');
    }
  });
  tearDownAll(() async {
    if (profile.existsSync()) await deleteWatchedFixture(profile);
  });

  test(
      'same-name Git roots complete in order, cancel independently and redact across FFI',
      () async {
    final out = GitOutput();
    addTearDown(out.dispose);
    GitCli cli(String id) => GitCli(
        root: root(id),
        output: out,
        resolveInstallation: () async =>
            GitInstallation('ready', path: exe, optionalLocks: true));
    final a = cli('a'), b = cli('b');
    expect((await a.status()).single.path, 'seed.txt');
    expect(out.rows.single.stdout, isNull);
    out.configure(['status', 'commit']);
    mode('a', 'slow');
    final cancelled = expectLater(
        a.status(),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'cancelled')));
    for (var i = 0;
        i < 200 && !marker('a', 'output-started').existsSync();
        i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(marker('a', 'output-started').existsSync(), isTrue);
    expect(out.running.single.cancellable, isTrue);
    expect((await b.status()).single.path, 'seed.txt');
    expect(out.rows.last.stdout, ' M [path]');
    mode('b', 'error');
    try {
      await b.commit('ARG_CANARY\r\nmore');
      fail('expected authentication failure');
    } on GitError catch (e) {
      checkSafe(e.message);
      expect(e.message, contains('认证失败'));
    }
    expect(out.rows.last.stdout, matches(r'^\[\d+ bytes\]$'));
    out.running.single.cancel();
    await cancelled;
    mode('a', 'normal');
    expect(out.running, isEmpty);
    expect(out.rows.map((r) => r.sequence), [1, 2, 3, 4]);
    expect(out.rows.map((r) => r.repository),
        ['repo · R1', 'repo · R2', 'repo · R2', 'repo · R1']);
    expect(out.rows.map((r) => r.state), ['成功', '成功', '失败', '已取消']);
    expect(out.rows.map((r) => r.exitCode), [0, 0, 128, null]);
    expect(out.rootFor(out.rows[2].repository), root('b'));
    checkSafe(out.exportDiagnostics());
    for (final row in out.rows) {
      checkSafe(row.text);
    }
    final old = out.rows[2].repository;
    out.detach();
    expect(out.rootFor(old), isNull);
    expect(out.label(root('b')), isNot(old));
  });

  test(
      'history, roots and progress are bounded and late callbacks cannot duplicate entries',
      () {
    final out = GitOutput()..configure(['status']);
    addTearDown(out.dispose);
    final first = out.label('a');
    final ops = List.generate(
        GitOutput.maxActive, (i) => out.begin('a', ['add', 'ARG_CANARY'])!);
    expect(out.begin('a', ['status']), isNull);
    for (final op in ops) {
      op.started(() => fail('write cancelled'));
      expect(op.cancellable, isFalse);
      op.complete(0);
    }
    out.clear();
    for (var i = 0; i <= GitOutput.capacity; i++) {
      final op = out.begin('root-$i', ['status', 'ARG_CANARY'])!;
      op.complete(1,
          diagnostic: 'STDERR_CANARY', stdoutPreview: 'STDOUT_CANARY');
      op.complete(0);
    }
    expect(out.rootFor(first), isNull);
    expect(out.rows, hasLength(GitOutput.capacity));
    expect(out.rows.first.sequence, GitOutput.maxActive + 2);
    expect(out.rows.last.state, '失败');
    final write = out.begin('root', ['commit', 'ARG_CANARY'])!;
    out.detach();
    write.complete(0);
    expect(out.rows.last.message, contains('写入结果不明'));
    expect(out.rootFor(out.rows.last.repository), isNull);
    checkSafe(out.exportDiagnostics());
  });

  testWidgets(
      'show Output takes focus, exports safe diagnostics, retries only status and cancels reads',
      (tester) async {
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
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'git.path': exe,
      'git.commandsToLog': ['status'],
      'security.workspace.trust.enabled': false,
    }));
    late CommandService commands;
    final center = NotificationCenter();
    center.setDoNotDisturb(true);
    mode('a', 'error');
    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 200; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(reason);
    }

    Finder key(String name) => find.byKey(ValueKey(name));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root('a'),
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: center,
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    final stage = key('git-action-w-seed.txt');
    await until(() => stage.evaluate().isNotEmpty, 'initial Git status');
    await tester.tap(stage);
    await until(() => center.items.any((n) => n.sourceId == 'alula.git'),
        'failure notification');
    final failure = center.items.firstWhere((n) => n.sourceId == 'alula.git');
    checkSafe(failure.message);
    expect(failure.message, contains('认证失败'));
    expect(await commands.execute('git.showOutput'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    final panel = tester.widget<GitOutputPanel>(find.byType(GitOutputPanel));
    expect(panel.focus.hasFocus, isTrue);
    final out = panel.output;
    final row = out.rows.lastWhere((r) => r.command == 'add');
    expect(row.exitCode, 128);
    expect(failure.message, contains(row.repository));
    expect(out.rows.any((r) => r.stdout == ' M [path]'), isTrue);
    // The post-write status and ignored-path reads can push the original
    // failure outside the lazily built history. Locate it by sequence.
    final history = find.descendant(
        of: key('git-output-history'), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(key('git-output-row-${row.sequence}'), 120,
        scrollable: history, maxScrolls: 30);
    await tester.pumpAndSettle();
    expect(find.text(row.text), findsOneWidget);
    checkSafe(row.text);
    final exported = File(path('report.json'));
    await tester.tap(key('git-output-export'));
    await tester.pumpAndSettle();
    await tester.enterText(key('git-output-path'), exported.path);
    await tester.tap(key('git-output-confirm'));
    await tester.pumpAndSettle();
    await until(() => exported.existsSync() && exported.lengthSync() > 0,
        'diagnostic file');
    final report = exported.readAsStringSync();
    checkSafe(report);
    expect(jsonDecode(report), contains(equals(row.toJson())));
    mode('a', 'normal');
    center.dismissToast(failure.id);
    await tester.pumpAndSettle();
    final seq = out.rows.last.sequence;
    // Post-failure status reads can move the original failure off screen.
    final retry = key('git-output-retry-${row.sequence}');
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    await until(
        () => out.rows.any((r) =>
            r.sequence > seq && r.command == 'status' && r.state == '成功'),
        'read-only retry');
    expect(out.rows.where((r) => r.command == 'add'), hasLength(1));
    expect(stage, findsOneWidget);
    mode('a', 'slow');
    final refresh = commands.execute('git.refresh');
    await until(
        () => out.running.any((op) => op.command == 'status' && op.cancellable),
        'query progress');
    await tester.pump();
    await tester.tap(find.descendant(
        of: find.byType(GitOutputPanel),
        matching: find.byTooltip('取消 Git 查询')));
    await until(() => out.rows.last.state == '已取消', 'cancelled row');
    var done = false;
    unawaited(refresh.then((_) {
      done = true;
    }));
    await until(() => done, 'refresh completion');
    await tester.pumpAndSettle();
    expect(out.running, isEmpty);
    await tester.tap(key('git-output-clear'));
    await tester.pumpAndSettle();
    expect(out.rows, isEmpty);
    expect(find.text('暂无 Git 输出'), findsOneWidget);
  });
}
