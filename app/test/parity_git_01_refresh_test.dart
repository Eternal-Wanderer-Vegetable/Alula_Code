import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

Future<String> _git(String root, List<String> args) async {
  final result = await Process.run(
      'git',
      [
        '-c',
        'user.name=Fixture',
        '-c',
        'user.email=fixture@example.invalid',
        '-c',
        'commit.gpgsign=false',
        '-c',
        'core.autocrlf=false',
        ...args,
      ],
      workingDirectory: root,
      stdoutEncoding: utf8);
  expect(result.exitCode, 0, reason: result.stderr.toString());
  return (result.stdout as String).trimRight();
}

GitStatusData _data(String branch) => (
      branch: branch,
      head: null,
      entries: const [],
      tracking: const GitBranchStatus(),
      metadata: const [],
    );

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
      'latest read wins per root, bursts collapse and close retires work',
      (tester) async {
    final a = p.absolute('a'), b = p.absolute('b');
    final reads = <Completer<GitStatusData>>[];
    final cancellations = <int>[];
    final publications = <GitStatusSnapshot>[];
    final service = GitStatusStore(
      read: (root, bind) {
        final index = reads.length;
        bind(() => cancellations.add(index));
        final next = Completer<GitStatusData>();
        reads.add(next);
        return next.future;
      },
      onChanged: publications.add,
      onError: (root, error) => fail(error.toString()),
      onDiscover: () async => fail('unexpected discovery'),
    )
      ..configure(true, [a, b])
      ..reconcile([a, b]);
    addTearDown(service.clear);
    final slow = service.refresh(a);
    final fast = service.refresh(a);
    final other = service.refresh(b);
    reads[1].complete(_data('latest'));
    reads[2].complete(_data('other'));
    reads[0].complete(_data('old'));
    expect((await fast)!.version, 2);
    expect((await other)!.version, 1);
    expect(await slow, isNull);
    expect(service[a]!.branch, 'latest');
    expect(service[b]!.branch, 'other');
    expect(cancellations, [0]);
    const tick = Duration(milliseconds: 450);
    for (var i = 0; i < 500; i++) {
      service.invalidate(a);
    }
    expect(service.pendingCount, 1);
    await tester.pump(tick);
    expect(reads, hasLength(4));
    for (var i = 0; i < 500; i++) {
      service.invalidate(a);
    }
    await tester.pump(tick);
    expect(reads, hasLength(4));
    reads[3].complete(_data('in progress'));
    await tester.pump();
    await tester.pump(tick);
    reads[4].complete(_data('final'));
    await tester.pump();
    await tester.pump(tick);
    expect(reads, hasLength(5));
    expect(publications.map((r) => r.version), [3, 4]);
    expect(service[a]!.branch, 'final');
    service.invalidate(a);
    await tester.pump(tick);
    service.configure(false, [a, b]);
    reads[5].complete(_data('disabled'));
    service.invalidateAll();
    await tester.pump(tick);
    expect(service[a]!.branch, 'final');
    expect(reads, hasLength(6));
    final manual = service.refresh(a);
    reads[6].complete(_data('manual'));
    expect((await manual)!.branch, 'manual');
    final retired = service.refresh(b);
    service.reconcile([a]);
    service.reconcile([a, b]);
    reads[7].complete(_data('removed'));
    expect(await retired, isNull);
    expect(service[b], isNull);
    expect(cancellations, [0, 5, 7]);
    expect(service.watcherCount, 0);
    service.clear();
    expect(service.repositoryCount, 0);
  });

  testWidgets(
      'inactive worktree updates Explorer without changing the active repository',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-refresh-pair-');
    String path(String name) => p.join(temp.path, name);
    final left = path('left'), right = path('right');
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
    for (final root in [left, right]) {
      Directory(root).createSync();
      await tester
          .runAsync(() => _git(root, ['init', '-q', '-b', p.basename(root)]));
      File(p.join(root, 'file.txt')).writeAsStringSync('before');
    }
    File(path('settings.json')).writeAsStringSync(
        jsonEncode({'security.workspace.trust.enabled': false}));
    final workspace = File(path('pair.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ]
      }));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: workspace.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (s) => commands = s)));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.explorer');
    Future<void> badge(String expected) async {
      final key = find.byKey(
          ValueKey('explorer-scm-decoration:${p.join(right, 'file.txt')}'));
      for (var i = 0; i < 250; i++) {
        if (key.evaluate().isNotEmpty &&
            tester.widget<Text>(key).data == expected) {
          return;
        }
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('waiting for right decoration $expected');
    }

    await badge('U');
    expect(commands.context['scmActiveRepositoryBranchName'], 'left');
    final version = commands.context['git.statusVersion'];
    await tester.runAsync(() => _git(right, ['add', '--', 'file.txt']));
    await badge('A');
    expect(commands.context['scmActiveRepositoryBranchName'], 'left');
    expect(commands.context['git.statusVersion'], version);
  });

  test('linked worktrees refresh from external metadata and release watches',
      () async {
    final temp = await Directory.systemTemp.createTemp('alula-refresh-linked-');
    final base = temp.path;
    final root = p.join(base, 'linked');
    addTearDown(() async {
      await temp.delete(recursive: true);
    });
    await _git(base, ['init', '-q', '-b', 'primary']);
    await _git(base, ['commit', '--allow-empty', '-qm', 'initial']);
    await _git(base, ['worktree', 'add', '-q', '-b', 'linked', root]);
    final git = GitCli(root: root);
    final events = <GitStatusSnapshot>[];
    final service = GitStatusStore(
      read: (path, bind) => git.readStatus(),
      onChanged: events.add,
      onError: (root, error) => fail(error.toString()),
      onDiscover: () async {},
    )
      ..configure(true, [root])
      ..reconcile([root]);
    addTearDown(service.clear);
    final first = await service.refresh(root);
    expect(first!.branch, 'linked');
    expect(service.watcherCount, greaterThanOrEqualTo(2));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await _git(root, ['checkout', '-q', '-b', 'next']);
    for (var i = 0; i < 140 && events.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(events.last.branch, 'next');
    expect(events.last.head, first.head);
    service.reconcile([]);
    expect(service.watcherCount, 0);
    final count = events.length;
    await _git(root, ['checkout', '-q', 'linked']);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(events, hasLength(count));
    expect(service.pendingCount, 0);
  });

  testWidgets(
      'external index, first HEAD, rename, reset and manual refresh share one status',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-refresh-');
    String path(String name) => p.join(profile.path, name);
    final root = Directory(path('repo'))..createSync();
    const old = '-中文 👩‍💻 e\u0301.txt';
    const renamed = '新 名字 😀.txt';
    File file(String name) => File(p.join(root.path, name));
    final bytes = utf8.encode('\uFEFFe\u0301 👩‍💻\r\n');
    file(old).writeAsBytesSync(bytes);
    Future<String> git(List<String> args) async =>
        (await tester.runAsync(() => _git(root.path, args)))!;
    await git(['init', '-q', '-b', 'initial']);
    void settings(bool auto) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': auto,
        }));
    settings(true);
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
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    int version() => commands.context['git.statusVersion'] as int? ?? 0;
    String? branch() =>
        commands.context['scmActiveRepositoryBranchName'] as String?;
    final list = find.byType(GitChangesList);
    List<GitStatusEntry> entries() => list.evaluate().isEmpty
        ? []
        : tester.widget<GitChangesList>(list).entries;
    String xy() => entries().map((e) => '${e.x}${e.y}').join(',');
    Future<void> tick() async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 80));
    }

    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 240; i++) {
        if (done()) return;
        await tick();
      }
      fail('$reason version=${version()} branch=${branch()} xy=${xy()}');
    }

    await until(() => branch() == 'initial' && xy() == '??', 'unborn');
    expect(commands.context['git.head'], '');
    expect(entries().single.path, old);
    await git(['add', '--', old]);
    await until(() => xy() == 'A ', 'external add');
    await git(['commit', '-qm', 'first']);
    final first = await git(['rev-parse', 'HEAD']);
    await until(
        () => commands.context['git.head'] == first && entries().isEmpty,
        'first commit');
    await git(['mv', '--', old, renamed]);
    await until(() => xy() == 'R ', 'rename');
    expect(entries().single.origPath, old);
    expect(entries().single.path, renamed);
    await git(['reset', '--hard', '-q', 'HEAD']);
    await until(() => entries().isEmpty && version() > 0, 'reset');
    await git(['switch', '-q', '-c', 'next']);
    await until(() => branch() == 'next', 'branch changed at same HEAD');
    final before = version();
    for (var i = 0; i < 40; i++) {
      file(old).writeAsBytesSync([...bytes, i + 1]);
    }
    await until(() => xy() == ' M', 'working tree burst');
    expect(version() - before, inInclusiveRange(1, 2));
    await git(['add', '--', old]);
    file(old).writeAsBytesSync([...bytes, 65, 66]);
    await until(() => xy() == 'MM', 'both columns');
    settings(false);
    await until(() => commands.context['git.autorefresh'] == false, 'disabled');
    final frozen = version();
    await git(['reset', '-q', 'HEAD', '--', old]);
    await git(['switch', '-q', 'initial']);
    for (var i = 0; i < 36; i++) {
      await tick();
    }
    expect(version(), frozen);
    expect(branch(), 'next');
    expect(xy(), 'MM');
    CommandExecutionStatus? status;
    unawaited(commands.execute('git.refresh').then((result) {
      status = result;
    }));
    await until(() => status != null && branch() == 'initial' && xy() == ' M',
        'manual');
    expect(status, CommandExecutionStatus.executed);
    expect(version(), frozen + 1);
    await git(['checkout', '--detach', '-q', 'HEAD']);
    settings(true);
    await until(() => branch() == 'HEAD', 'resume and detach');
    expect(commands.context['git.head'], first);
    expect(file(old).readAsBytesSync(), [...bytes, 65, 66]);
  });
}
