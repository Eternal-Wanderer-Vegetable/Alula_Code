import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'helpers/temp_repo.dart';

void main() {
  setUp(mockNativeDragDrop);

  test('search observes process exit and distinguishes no hits from failure',
      () async {
    final repo = await createTempRepo(prefix: 'alula_search_exit');
    addTearDown(() => repo.delete(recursive: true));
    final service = SearchService(
      root: repo.path,
      defaultBackend: SearchBackend.gitGrep,
    );
    expect(
        await service.search('nothing-matches-this-query').toList(), isEmpty);
    expect(await service.search('[').toList(), isEmpty);
    await expectLater(
        service.search('[', isRegExp: true).toList(), throwsFormatException);
    await expectLater(
      service.search('(?=seed)', isRegExp: true).toList(),
      throwsA(isA<ProcessException>()),
    );
  });

  test('cancel waits for a process still being started and reaps it once',
      () async {
    final spawning = Completer<Process>();
    final process = _SearchProcess(19001);
    final released = <int>[];
    final service = SearchService(
      root: Directory.current.path,
      defaultBackend: SearchBackend.ripgrep,
      starter: (_, __, {workingDirectory}) => spawning.future,
      unregisterProcess: released.add,
    );
    final subscription = service.search('needle').listen(
          (_) => fail('a cancelled search emitted a result'),
        );
    final cancellation = subscription.cancel();
    spawning.complete(process);
    await cancellation;
    expect(process.kills, 1);
    expect(released, [process.pid]);
  });

  testWidgets('workspace search progress cancels, reports failure and retries',
      (tester) async {
    final (root, workspace, center, commands) =
        await _mount(tester, searchStarter: _searchStarter);
    expect(root.existsSync(), isTrue);
    expect(workspace.existsSync(), isTrue);
    await commands.execute('view.search');
    await tester.pump();
    final input = find.byKey(const ValueKey('search-input'));
    final status = find.byKey(const ValueKey('search-status'));
    await tester.enterText(input, 'needle');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 325));
    await tester.pump();

    final progress = center.items.singleWhere((notice) => notice.hasProgress);
    expect(progress.sourceId, 'alula.search');
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
    await tester
        .tap(find.byKey(ValueKey('notification-toast-cancel-${progress.id}')));
    await tester.pump();
    await tester.pump();
    expect(center.byId(progress.id), isNull);
    expect(_workers.single.kills, 1);
    expect(tester.widget<Text>(status).data, '搜索已取消');
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);

    center.setDoNotDisturb(true);
    await tester.enterText(input, 'needle');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 325));
    await tester.pump();
    expect(center.items.where((notice) => notice.hasProgress), hasLength(1));
    expect(center.toastIds, isEmpty);
    final fromSidebar = _workers.last;
    await tester.tap(find.byKey(const ValueKey('search-cancel')));
    await tester.pump();
    await tester.pump();
    expect(fromSidebar.kills, 1);
    expect(center.items, isEmpty);

    await tester.enterText(input, 'needle');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 325));
    _workers.last.finish(2, error: 'index unavailable');
    await tester.pump();
    await tester.pump();
    final error = center.items.single;
    expect(error.sourceId, 'alula.search');
    expect(error.severity, WorkbenchNotificationSeverity.error);
    expect(error.message, contains('index unavailable'));
    expect(tester.widget<Text>(status).data, contains('搜索失败'));
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);

    await tester
        .tap(find.byKey(ValueKey('notification-toast-action-${error.id}-0')));
    await tester.pump();
    _workers.last.emit('note.txt', 'needle found');
    _workers.last.finish(0);
    await tester.pump();
    await tester.pump();
    expect(center.items, isEmpty);
    expect(tester.widget<Text>(status).data, contains('1 个匹配'));
    expect(find.text('needle found'), findsOneWidget);

    await tester.enterText(input, 'another');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 325));
    final running = _workers.last;
    final next = Directory(p.join(root.path, 'next'))..createSync();
    await _openFolder(tester, commands, next.path);
    expect(running.kills, 1);
    expect(center.items.where((notice) => notice.hasProgress), isEmpty);
    await commands.execute('view.search');
    await tester.pump();
    expect(tester.widget<Text>(status).data, contains('0 个匹配'));
  });

  testWidgets(
      'SRC-05 streams a real child, isolates requery and reaps it on root close',
      (tester) async {
    final fixtureRoot =
        Directory('../tools/vscode-parity/fixtures/src-05').absolute;
    final fixture = jsonDecode(
      File(p.join(fixtureRoot.path, 'search-lifecycle.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final worker = p.join(fixtureRoot.path, 'search-worker.mjs');
    final slow = fixture['slowQuery'] as String;
    final fresh = fixture['freshQuery'] as String;
    final started = <Process>[];
    final exited = <int, int>{};
    final (tmp, first, center, commands) = await _mount(
      tester,
      searchStarter: (executable, args, {workingDirectory}) async {
        if (args.first == '--version') {
          return Process.start('node', ['--version']);
        }
        final query = args[args.indexOf('--regexp') + 1];
        final gate = query == slow
            ? p.join(p.dirname(workingDirectory!), 'gate-${started.length}')
            : '';
        final child = await Process.start(
          'node',
          [worker, query, gate],
          workingDirectory: workingDirectory,
        );
        started.add(child);
        unawaited(child.exitCode.then((code) => exited[child.pid] = code));
        return child;
      },
    );
    addTearDown(() async {
      for (final child in started) {
        if (!exited.containsKey(child.pid)) child.kill();
      }
      for (var i = 0; i < 100 && exited.length < started.length; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    });
    final second = Directory(p.join(tmp.path, 'second'))..createSync();
    for (final (id, dir) in [('first', first), ('second', second)]) {
      final files = fixture[id] as Map<String, Object?>;
      for (final MapEntry(key: name, :value) in files.entries) {
        File(p.join(dir.path, name)).writeAsStringSync(value as String);
      }
    }

    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 200 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(ready(), isTrue);
    }

    Finder row(String file) => find.text('$file · 行 1');
    final input = find.byKey(const ValueKey('search-input'));
    Future<void> submit(String query) async {
      await tester.enterText(input, query);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }

    await commands.execute('view.search');
    await tester.pump();
    await submit(slow);
    await waitFor(
        () => started.isNotEmpty && row('early.txt').evaluate().isNotEmpty);
    final firstPid = started.single.pid;
    expect(exited.containsKey(firstPid), isFalse);
    expect(row('tail.txt'), findsNothing);
    final cancel = find.byKey(const ValueKey('search-cancel'));
    await tester.tap(cancel);
    await tester.pump();
    await submit(fresh);
    await waitFor(
        () => exited.containsKey(firstPid) && row('fresh.txt').evaluate().isNotEmpty);
    expect(row('early.txt'), findsNothing);
    expect(row('middle.txt'), findsNothing);
    expect(row('tail.txt'), findsNothing);

    await submit(slow);
    await waitFor(
        () => started.length == 3 && row('early.txt').evaluate().isNotEmpty);
    final replacedPid = started.last.pid;
    expect(exited.containsKey(replacedPid), isFalse);
    await _openFolder(tester, commands, second.path);
    await waitFor(() => exited.containsKey(replacedPid));
    await commands.execute('view.search');
    await tester.pump();
    expect(row('early.txt'), findsNothing);
    expect(row('tail.txt'), findsNothing);
    expect(center.items.where((notice) => notice.hasProgress), isEmpty);
    await submit(fresh);
    await waitFor(
        () => exited.length == 4 && row('next-root.txt').evaluate().isNotEmpty);
    expect(row('fresh.txt'), findsNothing);
    expect(row('tail.txt'), findsNothing);
    expect(exited[firstPid], isNot(0));
    expect(exited[replacedPid], isNot(0));
  });

  testWidgets('invalid workspace banner retries its target and respects cancel',
      (tester) async {
    final (root, workspace, center, commands) = await _mount(tester);
    final target = Directory(p.join(root.path, 'missing'));
    await _openFolder(tester, commands, target.path, cancel: true);
    expect(center.banners, isEmpty);
    expect(find.text('seed.txt'), findsWidgets);

    await _openFolder(tester, commands, target.path);
    final banner = center.banners.single;
    expect(banner.sourceId, 'alula.workspace');
    expect(banner.message, contains(target.path));
    expect(center.toastIds, isEmpty);
    expect(find.text('seed.txt'), findsWidgets);
    final retry =
        find.byKey(ValueKey('notification-banner-action-${banner.id}-0'));
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(center.banners.single.id, banner.id);

    target.createSync();
    File(p.join(target.path, 'recovered.txt')).writeAsStringSync('recovered');
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(center.banners, isEmpty);
    expect(find.text('recovered.txt'), findsOneWidget);
    expect(find.text('seed.txt'), findsNothing);
    expect(workspace.existsSync(), isTrue);
  });

  testWidgets(
      'file open reports a real read failure without altering the editor',
      (tester) async {
    final (_, workspace, center, _) = await _mount(tester);
    final file = File(p.join(workspace.path, 'seed.txt'));
    final entry = find.text('seed.txt');
    final originalFocus =
        tester.widget<TextField>(find.byType(TextField).last).focusNode!;
    final originalText =
        tester.widget<TextField>(find.byType(TextField).last).controller!.text;
    originalFocus.requestFocus();
    await tester.pump();
    file.deleteSync();
    await tester.tap(entry.first);
    await tester.pump(const Duration(milliseconds: 25));
    final failed = center.items.single;
    expect(failed.sourceId, 'alula.files');
    expect(failed.message, contains('seed.txt'));
    expect(find.byKey(ValueKey('notification-toast-${failed.id}')),
        findsOneWidget);
    final input = tester.widget<TextField>(find.byType(TextField).last);
    expect(input.controller!.text, originalText);

    file.writeAsStringSync('restored file');
    await tester
        .tap(find.byKey(ValueKey('notification-toast-action-${failed.id}-0')));
    await tester.pump();
    await tester.pump();
    expect(center.byId(failed.id), isNull);
    expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        'restored file');
  });
  testWidgets('Git failure reports once and refresh does not repeat stage',
      (tester) async {
    await tester.runAsync(() async {
      final repo = await createTempRepo(
        prefix: 'alula_git_notification',
        extraFiles: {'seed.txt': 'seed'},
      );
      addTearDown(() => _deleteDirectory(repo));
      final (_, _, center, commands) =
          await _mount(tester, existingWorkspace: repo);
      expect(await commands.execute('workbench.view.scm'),
          CommandExecutionStatus.executed);
      final stage = find.byKey(const ValueKey('git-action-w-seed.txt'));
      await _waitUntil(tester, () => stage.evaluate().isNotEmpty);

      final indexLock = File(p.join(repo.path, '.git', 'index.lock'))
        ..createSync();
      await tester.tap(stage);
      await _waitUntil(tester, () => center.items.isNotEmpty);
      final failure = center.items.single;
      expect(failure.sourceId, 'alula.git');
      expect(failure.message, contains('seed.txt'));
      expect(failure.message, contains('index.lock'));

      final list = tester.widget<GitChangesList>(find.byType(GitChangesList));
      await list.onStage('seed.txt');
      expect(center.items.single.id, failure.id);
      indexLock.deleteSync();
      final refresh =
          find.byKey(ValueKey('notification-toast-action-${failure.id}-0'));
      await tester.tap(refresh);
      await _waitUntil(
          tester,
          () =>
              center.byId(failure.id) == null &&
              find.textContaining('index.lock').evaluate().isEmpty);
      expect(find.byKey(const ValueKey('git-w-seed.txt')), findsOneWidget);
      expect(find.byKey(const ValueKey('git-s-seed.txt')), findsNothing);
    });
  });

  testWidgets('language-service retry stays with the failed workspace',
      (tester) async {
    final (root, _, center, commands) =
        await _mount(tester, failLanguageStart: true);
    final start = commands.execute('lsp.start');
    for (var attempt = 0; attempt < 150 && center.items.isEmpty; attempt++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(center.items, hasLength(1));
    expect(await start, CommandExecutionStatus.executed);
    final notice = center.items.single;
    expect(notice.sourceId, 'alula.languageServer');
    expect(notice.message, contains('rust-analyzer'));
    final retry =
        find.byKey(ValueKey('notification-toast-action-${notice.id}-0'));
    await tester.tap(retry);
    await tester.pump();
    for (var attempt = 0; attempt < 150 && center.items.isEmpty; attempt++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(center.items.single.sourceId, 'alula.languageServer');
    final next = Directory(p.join(root.path, 'next'))..createSync();
    await _openFolder(tester, commands, next.path);
    expect(
        center.items.where((item) => item.sourceId == 'alula.languageServer'),
        isEmpty);
  });
}

final _workers = <_SearchProcess>[];

Future<Process> _searchStarter(
  String executable,
  List<String> args, {
  String? workingDirectory,
}) async {
  final probe = args.first == '--version';
  final process =
      _SearchProcess(2000000000 + _workers.length * 2 + (probe ? 0 : 1));
  if (probe) {
    process.finish(0);
  } else {
    _workers.add(process);
  }
  return process;
}

Future<(Directory, Directory, NotificationCenter, CommandService)> _mount(
  WidgetTester tester, {
  StreamProcessStarter searchStarter = Process.start,
  Directory? existingWorkspace,
  bool failLanguageStart = false,
}) async {
  _workers.clear();
  final root = Directory.systemTemp.createTempSync('alula_operation_notices');
  final workspace = existingWorkspace ??
      (Directory(p.join(root.path, 'workspace'))..createSync());
  if (existingWorkspace == null) {
    File(p.join(workspace.path, 'seed.txt')).writeAsStringSync('seed');
  }
  final trust = WorkspaceTrustStore(applicationDataDirectory: root.path);
  if (failLanguageStart) {
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
  }
  final center = NotificationCenter();
  late CommandService commands;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await _deleteDirectory(root);
  });
  await tester.pumpWidget(MaterialApp(
    home: WorkbenchPage(
      autoFolder: workspace.path,
      layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
      sessionStore: SessionStore(path: p.join(root.path, 'session.json')),
      keybindingsStore: KeybindingsStore(path: p.join(root.path, 'keys.json')),
      notifications: center,
      workspaceTrustStore: trust,
      languageServerCommand: failLanguageStart
          ? [p.join(root.path, 'missing-language-tool')]
          : const ['rust-analyzer'],
      searchProcessStarter: searchStarter,
      onCommandServiceReady: (value) => commands = value,
    ),
  ));
  await tester.pump();
  return (root, workspace, center, commands);
}

Future<void> _openFolder(
  WidgetTester tester,
  CommandService commands,
  String path, {
  bool cancel = false,
}) async {
  final open = commands.execute('file.openFolder');
  // Progress animates while the dialog opens, so only settle its transition.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.enterText(
    find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == '文件夹路径',
    ),
    path,
  );
  await tester.tap(cancel
      ? find.widgetWithText(TextButton, '取消').last
      : find.widgetWithText(FilledButton, '打开'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  expect(await open, CommandExecutionStatus.executed);
}

Future<void> _deleteDirectory(Directory root) async {
  for (var attempt = 0; attempt < 25; attempt++) {
    try {
      await root.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 24 || !root.existsSync()) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

Future<void> _waitUntil(WidgetTester tester, bool Function() ready) async {
  // A failed stage reconciles the index through several real Git processes
  // before publishing a notification. Poll the condition and exit early.
  for (var attempt = 0; attempt < 300 && !ready(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await tester.pump();
  }
  expect(ready(), isTrue);
}

class _SearchProcess implements Process {
  _SearchProcess(this.pid);

  @override
  final int pid;
  final _stdout = StreamController<List<int>>();
  final _stderr = StreamController<List<int>>();
  final _exit = Completer<int>();
  int kills = 0;

  @override
  Future<int> get exitCode => _exit.future;
  @override
  Stream<List<int>> get stdout => _stdout.stream;
  @override
  Stream<List<int>> get stderr => _stderr.stream;
  @override
  IOSink get stdin =>
      throw UnsupportedError('search processes do not read stdin');

  void emit(String path, String text) {
    final line = jsonEncode({
      'type': 'match',
      'data': {
        'path': {'text': path},
        'lines': {'text': '$text\n'},
        'line_number': 1,
        'submatches': [],
      },
    });
    _stdout.add(utf8.encode('$line\n'));
  }

  void finish(int code, {String? error}) {
    if (_exit.isCompleted) return;
    if (error != null) _stderr.add(utf8.encode(error));
    unawaited(_stdout.close());
    unawaited(_stderr.close());
    _exit.complete(code);
  }

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    if (_exit.isCompleted) return false;
    kills++;
    finish(-1);
    return true;
  }
}
