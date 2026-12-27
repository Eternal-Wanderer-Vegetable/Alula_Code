import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/git/git_output_panel.dart';
import 'package:alula_app/git/git_publish_provider.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

class _FixturePublisher implements GitPublishProvider {
  @override
  String get name => 'Fixture';

  @override
  Future<bool> publishRepository({
    required String root,
    required String branch,
    required String head,
    required bool Function() current,
  }) =>
      throw StateError('An unborn branch must never publish');
}

void main() {
  setUpAll(mockNativeDragDrop);
  test('action priority, smart commit scope and deferred operations', () {
    final output = GitOutput();
    addTearDown(output.dispose);
    final settings = <String, Object?>{};
    GitActions model(
        {String branch = 'main',
        String? head,
        GitBranchStatus tracking = const GitBranchStatus(),
        List<String> codes = const []}) {
      return GitActions(
          GitStatusSnapshot('a', 1, (
            branch: branch,
            head: head,
            tracking: tracking,
            metadata: const <String>[],
            entries: [
              for (final xy in codes)
                GitStatusEntry(x: xy[0], y: xy[1], path: xy)
            ]
          )),
          (key) => settings[key],
          output);
    }

    expect(model().primary, GitAction.publish);
    expect(model().canCommit, isFalse);
    expect(model(codes: ['??']).primary, GitAction.commit);
    expect(model(codes: ['??']).canCommit, isTrue);
    expect(model(codes: ['??']).canCommitAll, isTrue);
    settings['git.untrackedChanges'] = 'separate';
    expect(model(codes: ['??']).primary, GitAction.publish);
    expect(model(codes: ['??']).branchLabel, 'main*');
    settings['git.untrackedChanges'] = 'hidden';
    expect(model(codes: ['??']).branchLabel, 'main');
    settings['git.suggestSmartCommit'] = false;
    expect(model(codes: [' M']).primary, GitAction.publish);
    expect(model(codes: [' M']).canCommit, isFalse);
    expect(model(codes: [' M']).canCommitAll, isTrue);
    settings['git.enableSmartCommit'] = true;
    settings['git.smartCommitChanges'] = 'tracked';
    settings['git.untrackedChanges'] = 'mixed';
    expect(model(codes: ['??']).primary, GitAction.publish);
    expect(model(codes: [' M']).primary, GitAction.commit);
    expect(model(codes: ['??']).canCommitAll, isFalse);
    expect(model(codes: [' M']).canCommit, isTrue);
    expect(model(codes: ['MM']).branchLabel, 'main*+');
    expect(model(codes: ['MM']).canCommit, isTrue);
    expect(model(codes: ['UU', 'A ']).canCommit, isFalse);
    const merge = GitBranchStatus(merging: true);
    final merging = model(codes: ['UU'], tracking: merge);
    expect(merging.branchLabel, 'main!');
    expect(merging.title, '继续');
    expect(merging.menu, isFalse);
    expect(merging.canCommit, isFalse);
    final rebase =
        model(codes: ['A '], tracking: const GitBranchStatus(rebasing: true));
    expect(rebase.canCommit, isFalse);
    expect(rebase.branchLabel, contains('正在变基'));
    final detached = model(branch: 'HEAD', head: '0123456789abcdef');
    expect(detached.branchLabel, '01234567');
    expect(detached.menu, isFalse);
    expect(detached.primary, GitAction.commit);

    const t = GitBranchStatus(
        upstream: 'origin/main', ahead: 2, behind: 3, hasRemotes: true);
    expect(model(tracking: t).title, '同步更改 3↓ 2↑');
    expect(model(tracking: t).syncHint, contains('origin/main'));
    expect(model(tracking: t, codes: ['A ']).primary, GitAction.commit);
    settings['git.showActionButton'] = {'commit': false};
    expect(model(tracking: t, codes: ['A ']).primary, GitAction.sync);
    expect(model(codes: ['A ']).primary, GitAction.publish);
    settings['git.showActionButton'] = {'sync': false, 'publish': false};
    expect(model(tracking: t).primary, GitAction.commit);
    expect(model().primary, GitAction.commit);
    settings['scm.showActionButton'] = false;
    expect(model(codes: ['A ']).primary, isNull);
    settings.clear();
    settings['git.postCommitCommand'] = 'push';
    expect(model(codes: ['A ']).title, '提交并推送');
    expect(model(codes: ['A ']).hint, '提交并推送');
    settings.clear();
    for (final op in [
      'commit',
      'checkout',
      'push',
      'pull',
      'sync',
      'publish'
    ]) {
      final running = output.begin('a', [op])!;
      final current = model(codes: ['A ']);
      expect(current.busy, isTrue);
      expect(current.canCommit, isFalse);
      expect(current.hint, startsWith('正在'));
      running.complete(0);
      expect(model(codes: ['A ']).canCommit, isTrue);
    }
  });

  test('local tracking moves in both directions without changing HEAD or paths',
      () async {
    final dir = Directory.systemTemp.createTempSync('alula-actions-');
    addTearDown(() => deleteWatchedFixture(dir));
    final root = dir.path;
    Future<String> git(List<String> args) async {
      final result = await Process.run(
          'git',
          [
            '-c',
            'user.name=A',
            '-c',
            'user.email=a@example.invalid',
            '-c',
            'commit.gpgsign=false',
            ...args
          ],
          workingDirectory: root);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      return (result.stdout as String).trim();
    }

    final output = GitOutput()..configure(['status', 'remote']);
    addTearDown(output.dispose);
    final cli = GitCli(root: root, output: output);
    await git(['init', '-q', '-b', 'main']);
    final unborn = await cli.readStatus();
    expect(unborn.tracking.hasRemotes, isFalse);
    expect(unborn.head, isNull);
    await git(['commit', '--allow-empty', '-qm', 'first']);
    final base = await git(['rev-parse', 'HEAD']);
    await git(['commit', '--allow-empty', '-qm', 'peer']);
    final peer = await git(['rev-parse', 'HEAD']);
    await git(['switch', '-q', '-c', 'local', base]);
    await git(['remote', 'add', 'privateRemote', p.join(root, 'unused.git')]);
    await git(['update-ref', 'refs/remotes/privateRemote/peer', peer]);
    await git(['branch', '--set-upstream-to=privateRemote/peer']);
    final behind = await cli.readStatus();
    expect(behind.tracking.hasRemotes, isTrue);
    expect(behind.tracking.upstream, 'privateRemote/peer');
    expect(behind.tracking.behind, 1);
    await git(['commit', '--allow-empty', '-qm', 'independent']);
    const file = '## change 😀.txt';
    File(p.join(root, file)).writeAsBytesSync(utf8.encode('\uFEFFe\u0301\r\n'));
    final both = await cli.readStatus();
    expect(both.entries.single.path, file);
    expect((both.tracking.ahead, both.tracking.behind), (1, 1));
    await git(['update-ref', 'refs/remotes/privateRemote/peer', base]);
    final ahead = await cli.readStatus();
    expect(ahead.head, both.head);
    expect((ahead.tracking.ahead, ahead.tracking.behind), (1, 0));
    await git(['update-ref', 'refs/remotes/privateRemote/peer', ahead.head!]);
    final even = await cli.readStatus();
    expect((even.tracking.ahead, even.tracking.behind), (0, 0));
    expect(output.exportDiagnostics(), isNot(contains('privateRemote')));
    expect(output.rows.where((r) => r.command == 'status').last.stdout,
        '?? [path]');
  });

  testWidgets(
      'workbench switches targets, guards stale menus, and updates focus and progress',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-actions-ui-');
    final dir = temp.resolveSymbolicLinksSync();
    final profile = Directory(p.join(dir, 'profile'))..createSync();
    String path(String name) => p.join(profile.path, name);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    final left = p.join(dir, 'left', 'same'),
        right = p.join(dir, 'right', 'same');
    for (final root in [left, right]) {
      Directory(root).createSync(recursive: true);
      void git(List<String> args) {
        final result = Process.runSync('git', args, workingDirectory: root);
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }

      git(['init', '-q', '-b', p.basename(p.dirname(root))]);
      git(['config', 'user.name', 'fixture']);
      git(['config', 'user.email', 'fixture@example.invalid']);
      git(['config', 'commit.gpgsign', 'false']);
      File(p.join(root, 'sample.txt')).writeAsStringSync('sample');
      git(['add', 'sample.txt']);
    }
    final manifest = File(p.join(dir, 'roots.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ]
      }));
    void settings({bool commit = true, bool sync = true, bool show = true}) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          'scm.repositories.selectionMode': 'multiple',
          'git.enableStatusBarSync': sync,
          'scm.showActionButton': show,
          'git.showActionButton': {'commit': commit}
        }));
    settings();
    late CommandService commands;
    Finder key(String id) => find.byKey(ValueKey(id));
    bool has(String id) => key(id).evaluate().isNotEmpty;
    String hint(String id) => tester.widget<Tooltip>(key(id)).message!;
    Future<void> until(bool Function() ready, String label) async {
      for (var i = 0; i < 300; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 35)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(label);
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
      gitPublishProviders: [_FixturePublisher()],
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    unawaited(commands.execute('workbench.view.scm'));
    await until(() => has('commit-button') && has('git-status-branch'),
        'initial status');
    expect(hint('git-status-branch'), contains('left+'));
    expect(hint('git-status-sync'), contains('发布到 Fixture'));
    final button = key('commit-button');
    final stale = tester.widget<FilledButton>(button).onPressed!;
    final signed = tester
        .widget<PopupMenuButton<String>>(key('git-commit-menu'))
        .onSelected!;
    await tester.tap(key('git-commit-menu'));
    await tester.pumpAndSettle();
    for (final label in ['提交并推送', '提交并同步', '提交（修改上次提交）']) {
      expect(
          tester
              .widget<PopupMenuItem<String>>(find.ancestor(
                  of: find.text(label),
                  matching: find.byType(PopupMenuItem<String>)))
              .enabled,
          label != '提交（修改上次提交）');
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final output =
        tester.widget<GitProgress>(find.byType(GitProgress).first).output;
    final old = output.begin(left, ['commit'])!;
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(hint('git-status-sync'), contains('正在提交'));
    expect(find.textContaining('正在执行 git commit'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey(('git-repository', right))));
    await until(
        () =>
            has('commit-button') &&
            hint('git-status-branch').contains('right+'),
        'select right');
    await tester.pumpAndSettle();
    expect(find.textContaining('正在执行 git commit'), findsNothing);
    expect(hint('git-status-sync'), isNot(contains('正在提交')));
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    old.complete(0);
    await tester.enterText(key('commit-input'), 'right draft');
    stale();
    signed('commitSigned');
    signed('commitAllSigned');
    signed('commitStagedSigned');
    await tester.pump();
    expect(output.running.any((op) => op.command == 'commit'), isFalse);
    await commands.execute('workbench.action.focusStatusBar');
    await tester.pumpAndSettle();
    final focus = tester
        .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
        .keyboardFocus!;
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    if (focus.entry(StatusBarEntry.notification).hasFocus) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(focus.entry(StatusBarEntry.gitBranch).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(focus.entry(StatusBarEntry.gitSync).hasFocus, isTrue);
    settings(commit: false, sync: false);
    await until(() => !has('git-status-sync') && has('publish-button'),
        'per action visibility');
    await tester.pumpAndSettle();
    expect(focus.entry(StatusBarEntry.gitSync).context?.mounted, isNot(true));
    expect(focus.entry(StatusBarEntry.gitBranch).hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(focus.entry(StatusBarEntry.gitSync).hasFocus, isFalse);
    expect(focus.entry(StatusBarEntry.gitBranch).hasFocus, isFalse);
    expect(focus.root.hasFocus, isTrue);
    expect(
        tester.widget<FilledButton>(key('publish-button')).onPressed, isNull);
    expect(has('git-commit-menu'), isFalse);
    settings(show: false);
    await until(
        () =>
            has('git-status-sync') &&
            !has('publish-button') &&
            !has('commit-button'),
        'SCM hidden');
    expect(tester.widget<TextField>(key('commit-input')).controller!.text,
        'right draft');
    settings();
    await until(() => has('commit-button'), 'restore');
    await tester.pumpAndSettle();
    await tester.tap(button);
    await until(
        () => has('publish-button') && commands.context['git.head'] != '',
        'commit right');
    expect(tester.widget<FilledButton>(key('publish-button')).onPressed,
        isNotNull);
    expect(
        Process.runSync('git', ['rev-parse', '--verify', 'HEAD'],
                workingDirectory: left)
            .exitCode,
        isNot(0));
    expect(
        (Process.runSync('git', ['log', '-1', '--format=%s'],
                    workingDirectory: right)
                .stdout as String)
            .trim(),
        'right draft');
  });
}
