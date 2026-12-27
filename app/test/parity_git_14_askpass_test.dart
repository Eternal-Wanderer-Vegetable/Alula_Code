import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_output_panel.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  final core = AlulaCore.load();
  late Directory profile;
  late String tool;
  String path(String file) => p.join(profile.path, file);
  String root(String id) => p.join(profile.path, id, '同名 😀');
  File marker(String id, String name) =>
      File(p.join(root(id), '.git', 'askpass-$name'));
  void mode(String id, String name) =>
      marker(id, 'mode').writeAsStringSync(name);
  String report(String id) {
    final f = marker(id, 'report');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  bool active(String id) => core.runtime
      .processSnapshot()
      .any((row) => row.kind == 'git' && row.workspace == root(id));
  void safe(String text) {
    // Do not send the checked string itself to the test reporter.
    expect(text.contains('fixture-'), isFalse);
    expect(text.contains('user@'), isFalse);
    expect(text.contains('ALULA_GIT_ASKPASS_'), isFalse);
  }

  setUpAll(() async {
    mockNativeDragDrop();
    profile = Directory.systemTemp.createTempSync('alula-askpass-');
    tool = path(Platform.isWindows ? '隔离 Git.exe' : '隔离 Git');
    final compile = await Process.run('rustc', [
      '--edition',
      '2021',
      '../tools/vscode-parity/fixtures/git-14/runner.rs',
      '-o',
      tool
    ]);
    expect(compile.exitCode, 0, reason: compile.stderr.toString());
    for (final id in ['a', 'b', 'ui']) {
      Directory(root(id)).createSync(recursive: true);
      final init = await Process.run('git', ['init', '-b', 'main'],
          workingDirectory: root(id));
      expect(init.exitCode, 0);
      File(p.join(root(id), 'file.txt'))
          .writeAsBytesSync(utf8.encode('\ufeffbefore 👨‍💻 e\u0301\r\n'));
    }
  });
  tearDownAll(() async {
    if (profile.existsSync()) await profile.delete(recursive: true);
  });

  const args = [
    'status',
    '--porcelain',
    '-z',
    '--branch',
    '--ahead-behind',
    '--untracked-files=all'
  ];
  AlulaGitRunner owner(Future<String?> Function(GitAskpassPrompt) handle,
      {bool enabled = true}) {
    final runner = AlulaGitRunner(core,
        askpass: GitAskpass(enabled: (_) => enabled, prompt: handle));
    addTearDown(runner.close);
    return runner;
  }

  test(
      'ABI, two windows, same root and duplicate names stay bound to the launching PID',
      () async {
    expect(core.abiVersion, expectedAbiVersion);
    expect(() => AlulaCore.validateAbiVersion(expectedAbiVersion - 1),
        throwsStateError);
    mode('a', 'alpha');
    mode('b', 'beta');
    final offers = <String, GitAskpassPrompt>{};
    final replies = <String, Completer<String?>>{};
    final ready = Completer<void>();
    AlulaGitRunner window(String window) => owner((request) {
          final key = '$window/${request.host}';
          offers[key] = request;
          final reply = replies[key] = Completer<String?>();
          if (offers.length == 3) ready.complete();
          return reply.future;
        });
    final first = window('one');
    final second = window('two');
    final a = first.execute(tool, root('a'), args);
    final b = first.execute(tool, root('b'), args);
    final c = second.execute(tool, root('a'), args);
    await ready.future.timeout(const Duration(seconds: 12));
    expect(offers.values.map((r) => r.pid).toSet(), hasLength(3));
    for (final call in [
      ('two', 'alpha', 'a', c),
      ('one', 'beta', 'b', b),
      ('one', 'alpha', 'a', a),
    ]) {
      final key = '${call.$1}/${call.$2}.example.test';
      final request = offers[key]!;
      expect(request.kind, 'password');
      expect(request.root, root(call.$3));
      replies[key]!.complete('fixture-${call.$2}-688');
      final result = await call.$4;
      expect(result.pid, request.pid);
      expect(result.exitCode, 0);
      expect((result.stdout as String).contains('file.txt'), isTrue);
      await request.closed;
      expect(report(call.$3), contains('password ${request.pid} '));
    }
    for (final id in ['a', 'b']) {
      safe(report(id));
      expect(active(id), isFalse);
    }
  });

  test(
      'sequential challenges, SSH, failed echo and an opt-out keep replies out of reports',
      () async {
    final kinds = <String>[];
    final runner = owner((request) async {
      kinds.add(request.kind);
      safe(request.host);
      if (request.kind == 'confirm') {
        expect(request.fingerprint,
            'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');
      }
      return switch (request.kind) {
        'confirm' => 'yes',
        'username' => 'fixture-user-688',
        'passphrase' => 'fixture-passphrase-688',
        _ => 'fixture-${request.host.split('.').first}-688',
      };
    });
    for (final name in ['sequence', 'passphrase', 'confirm', 'echo']) {
      mode('b', name);
      final result =
          await runner.execute(tool, root('b'), args, logStdout: true);
      final rows =
          report('b').split('\n').where((line) => line.startsWith('$name '));
      expect(rows.last.endsWith(' ok'), isTrue);
      expect(result.exitCode == 0, name != 'echo');
      safe(result.toString());
      expect(result.stdoutPreview, isNull);
    }
    expect(
        kinds, ['username', 'password', 'passphrase', 'confirm', 'password']);
    mode('b', 'disabled');
    final disabled =
        owner((_) async => fail('Unexpected prompt'), enabled: false);
    expect((await disabled.execute(tool, root('b'), args)).exitCode, 0);
    expect(report('b'), contains(' 0 disabled'));
    safe(report('b'));
  });

  test('cancel, deadline and owner close retire helpers and discard late input',
      () async {
    for (final action in ['cancel', 'timeout', 'close']) {
      mode('b', 'beta');
      final offered = Completer<GitAskpassPrompt>();
      final reply = Completer<String?>();
      final runner = owner((request) {
        offered.complete(request);
        return reply.future;
      });
      final command = runner.execute(tool, root('b'), args,
          timeout: Duration(seconds: action == 'timeout' ? 3 : 15));
      final failed = expectLater(
          command,
          throwsA(isA<GitRunFailure>().having((e) => e.status, 'status',
              action == 'timeout' ? 'timeout' : 'cancelled')));
      final request = await offered.future.timeout(const Duration(seconds: 10));
      if (action == 'close') runner.close();
      if (action == 'cancel') reply.complete(null);
      await failed;
      await request.closed;
      if (!reply.isCompleted) reply.complete('fixture-beta-688');
      expect(active('b'), isFalse);
      expect(
          report('b').split('\n').any(
              (row) => row.contains(' ${request.pid} ') && row.endsWith(' ok')),
          isFalse);
    }
  });

  for (final integrated in [false, true]) {
    testWidgets(
        'SCM routes only opted-in requests, editor usable while waiting, integrated=$integrated',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await flushLocalHistory(tester, profile);
      });
      File(path('settings.json')).writeAsStringSync(jsonEncode({
        'git.path': tool,
        'git.autorefresh': false,
        'git.commandsToLog': ['status'],
        if (!integrated) 'git.useIntegratedAskPass': false,
        'security.workspace.trust.enabled': false,
      }));
      mode('ui', integrated ? 'alpha' : 'disabled');
      late CommandService commands;
      Finder key(String name) => find.byKey(ValueKey(name));
      final input = key('git-askpass-input');
      final panel = key('git-askpass-panel');
      Future<void> until(bool Function() done, String why) async {
        for (var i = 0; i < 220; i++) {
          if (done()) return;
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 45)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        fail(why);
      }

      final center = NotificationCenter()..setDoNotDisturb(true);
      final session = path('session-$integrated.json');
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: root('ui'),
        notifications: center,
        layoutStore: LayoutStore(path: path('layout.json')),
        sessionStore: SessionStore(path: session),
        keybindingsStore: KeybindingsStore(path: path('keys.json')),
        recentHistoryPath: path('recent.json'),
        onCommandServiceReady: (service) => commands = service,
      )));
      await tester.pumpAndSettle();
      if (!integrated) {
        await until(
            () => report('ui').contains(' 0 disabled'), 'disabled status');
        expect(panel, findsNothing);
        await until(() => !active('ui'), 'disabled command finished');
        return;
      }
      await until(() => input.evaluate().isNotEmpty, 'first request');
      expect(panel, findsOneWidget);
      expect(find.textContaining('alpha.example.test'), findsWidgets);
      final doc = File(p.join(root('ui'), 'file.txt'));
      await tester.tap(key('explorer-node:${doc.path}'));
      await tester.pumpAndSettle();
      const text = 'after 👨‍💻 e\u0301';
      await tester.enterText(find.byType(RustTextInputField), '$text\n');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(doc.readAsBytesSync(), utf8.encode('\ufeff$text\r\n'));
      expect(panel, findsOneWidget);
      await tester.enterText(input, 'fixture-alpha-688');
      await tester.tap(key('git-askpass-submit'));
      await until(
          () => report('ui').contains(' ok') && panel.evaluate().isEmpty,
          'accepted');
      await commands.execute('workbench.view.scm');
      await until(
          () => key('commit-input').evaluate().isNotEmpty, 'SCM is ready');
      mode('ui', 'echo');
      unawaited(commands.execute('git.refresh'));
      await until(() => input.evaluate().isNotEmpty, 'echo request');
      await tester.enterText(input, 'fixture-echo-688');
      await tester.tap(key('git-askpass-submit'));
      await until(
          () =>
              report('ui')
                  .split('\n')
                  .any((s) => s.startsWith('echo ') && s.endsWith(' ok')) &&
              !active('ui'),
          'failed echo reaped');
      await commands.execute('git.showOutput');
      await tester.pumpAndSettle();
      final output =
          tester.widget<GitOutputPanel>(find.byType(GitOutputPanel)).output;
      safe(output.exportDiagnostics());
      safe(output.rows.map((r) => r.text).join('\n'));
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        safe(t.data ?? '');
      }
      for (final item in center.items.toList()) {
        safe(item.message);
        center.dismissToast(item.id);
      }
      await tester.pumpAndSettle();
      mode('ui', 'beta');
      // After a failure the ordinary SCM refresh command is disabled.
      // Retry from the specific repository's failed status row instead.
      final row = output.rows
          .lastWhere((r) => r.command == 'status' && r.state == '失败');
      final retry = key('git-output-retry-${row.sequence}');
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await until(
          () => input.evaluate().isNotEmpty, 'waiting before window closes');
      await tester.enterText(input, 'fixture-unsent-688');
      await tester.pumpWidget(const SizedBox.shrink());
      await until(() => !active('ui'), 'window disposal');
      safe(report('ui'));
      for (final file in profile
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))) {
        safe(file.readAsStringSync());
      }
      expect(tester.takeException(), isNull);
    });
  }
}
