import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_terminal.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
      'Explorer hands the shell a scoped Git environment and real helpers retire with their owners',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-terminal-');
    final profile = Directory(temp.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    final root = Directory(path('repo 文 件'))..createSync();
    final file = File(p.join(root.path, 'fixture.txt'));
    final message = File(p.join(root.path, '.git', 'COMMIT_EDITMSG'));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    final env = {
      'GIT_CONFIG_GLOBAL': (File(path('empty'))..writeAsStringSync('')).path,
      'GIT_CONFIG_NOSYSTEM': '1',
      'GIT_TERMINAL_PROMPT': '0',
      'LC_ALL': 'C',
    };

    String git(List<String> args) {
      final r = Process.runSync('git', args,
          workingDirectory: root.path, environment: env, stdoutEncoding: utf8);
      expect(r.exitCode, 0, reason: args.first);
      return r.stdout as String;
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    file.writeAsStringSync('one\n');
    git(['add', '.']);

    void configure([Map<String, bool> values = const {}]) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          ...values,
        }));
    configure();
    late CommandService commands;
    late Future<GitTerminalSession?> Function({bool strictEnv}) create;
    var invoked = false;
    Finder key(String name) => find.byKey(ValueKey(name));
    bool visible(String name) => key(name).evaluate().isNotEmpty;
    Future<void> until(bool Function() done, String why) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 45)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(why);
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root.path,
      notifications: NotificationCenter()..setDoNotDisturb(true),
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (service) => commands = service,
      openIntegratedTerminal: ({required cwd, required openGitSession}) async {
        expect(cwd, root.path);
        create = openGitSession;
        invoked = true;
      },
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    await until(() => visible('commit-input'), 'repository scan');
    await commands.execute('workbench.view.explorer');
    await tester.pumpAndSettle();
    await until(() => visible('explorer-node:${file.path}'), 'explorer');
    await tester.tap(key('explorer-node:${file.path}'),
        kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    for (final action in ['路径操作…', '在集成终端中打开']) {
      await tester.tap(find.text(action).last);
      await tester.pumpAndSettle();
    }
    expect(invoked, isTrue);
    expect(await tester.runAsync(() => create(strictEnv: true)), isNull);
    Future<GitTerminalSession?> open() =>
        tester.runAsync<GitTerminalSession?>(() => create());
    final first = (await open())!;
    expect(first.environment.containsKey('GIT_ASKPASS'), isTrue);
    expect(first.environment.containsKey('GIT_EDITOR'), isFalse);
    expect(first.environment.containsKey('SSH_ASKPASS'), isFalse);

    // Reload the actual window settings. Neither a watcher nor an active
    // editor change may retroactively mutate an existing shell's snapshot.
    Future<GitTerminalSession?> snapshot(bool auth, bool editor) async {
      for (var i = 0; i < 100; ++i) {
        final session = await open();
        if ((session?.environment.containsKey('GIT_ASKPASS') ?? false) ==
                auth &&
            (session?.environment.containsKey('GIT_EDITOR') ?? false) ==
                editor) {
          return session;
        }
        session?.close();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      fail('settings reload');
    }

    configure(
        {'git.terminalGitEditor': true, 'git.terminalAuthentication': false});
    final editor = (await snapshot(false, true))!;
    configure({
      'git.terminalGitEditor': true,
      'git.useIntegratedAskPass': false,
      'git.useEditorAsCommitInput': false
    });
    expect(await snapshot(false, false), isNull);
    expect(first.environment.containsKey('GIT_ASKPASS'), isTrue);
    expect(editor.environment.containsKey('GIT_EDITOR'), isTrue);

    int? exit;
    bool matched = false;
    const value = 'synthetic-terminal-reply';
    Future<void> launch(GitTerminalSession session,
        {bool credential = false}) async {
      exit = null;
      await tester.runAsync(() async {
        final process = await Process.start(
            'git', credential ? ['credential', 'fill'] : ['commit', '-q'],
            workingDirectory: root.path,
            environment: {...env, ...session.environment});
        final drained = process.stderr.drain<void>();
        final output = process.stdout.transform(utf8.decoder).join();
        if (credential) {
          process.stdin.write(
              'protocol=https\nhost=terminal.example.invalid\nusername=sample\n\n');
        }
        await process.stdin.close();
        unawaited(process.exitCode.then((code) async {
          final result = await output;
          await drained;
          matched = credential && result.contains('password=$value\n');
          exit = code;
        }));
      });
    }

    const input = 'git-askpass-input';
    const accept = 'git.commitMessageAccept';
    const discard = 'git.commitMessageDiscard';
    await launch(first, credential: true);
    await until(() => visible(input) || exit != null, 'credential callback');
    expect(exit, isNull);
    expect(find.textContaining('终端 Git 助手 PID'), findsOneWidget);
    expect(find.textContaining('terminal.example.invalid'), findsOneWidget);
    await tester.enterText(key(input), value);
    await tester.tap(key('git-askpass-submit'));
    await until(() => exit != null, 'credential exit');
    expect(exit, 0);
    expect(matched, isTrue);

    Future<void> edit() async {
      await launch(editor);
      await until(() => visible(accept) || exit != null, 'editor callback');
      expect(exit, isNull);
      await tester.pumpAndSettle();
    }

    await edit();
    await tester.enterText(find.byType(RustTextInputField), '提交 😀\n\n正文\n');
    await tester.pump();
    await commands.execute('workbench.action.files.save');
    await tester.pump();
    expect(exit, isNull);
    await commands.execute(accept);
    await until(() => exit != null, 'accept');
    expect(exit, 0);
    expect(git(['log', '-1', '--format=%B']).trim(), '提交 😀\n\n正文');
    final head = git(['rev-parse', 'HEAD']);
    file.writeAsStringSync('two\n');
    git(['add', '.']);
    await edit();
    await tester.tap(key(discard));
    await until(() => exit != null, 'discard');
    expect(exit, isNot(0));
    expect(message.lengthSync(), 0);
    await edit();
    final original = message.readAsBytesSync();
    editor.close();
    await until(() => exit != null && !visible(accept), 'terminal exit');
    expect(exit, isNot(0));
    expect(message.readAsBytesSync(), original);
    expect(editor.environment.isEmpty, isTrue);
    expect(git(['rev-parse', 'HEAD']), head);

    await launch(first, credential: true);
    await until(() => visible(input), 'prompt before root close');
    await tester.enterText(key(input), 'unsent-$value');
    unawaited(commands.execute('git.close'));
    await until(
        () => first.environment.isEmpty && !visible(input) && exit != null,
        'root close');
    expect(exit, isNot(0));
    expect(matched, isFalse);
    expect(await open(), isNull);
    await tester.pumpAndSettle();
    for (final file in profile
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))) {
      final content = file.readAsStringSync();
      expect(content.contains(value) || content.contains('ALULA_GIT_TERMINAL_'),
          isFalse);
    }
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
