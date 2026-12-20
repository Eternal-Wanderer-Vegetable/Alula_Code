import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_resource.dart';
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

GitStatusEntry entry(String code, String path) =>
    GitStatusEntry(x: code[0], y: code[1], path: path);

Finder key(String name) => find.byKey(ValueKey(name));

void main() {
  setUpAll(mockNativeDragDrop);

  test('all unmerged states map once, with the proper deletion marker', () {
    final reasons = <String>{};
    for (final xy in ['DD', 'AU', 'UD', 'UA', 'DU', 'AA', 'UU']) {
      final e = entry(xy, 'same');
      expect(e.hasStagedChanges, isFalse);
      expect(e.hasUnstagedChanges, isFalse);
      for (final mode in GitUntrackedMode.values) {
        expect(e.groups(mode), [GitChangeGroup.merge]);
      }
      final mark = e.mark(staged: false);
      expect(mark.letter, '!');
      expect(mark.deleted, ['DD', 'UD', 'DU'].contains(xy));
      reasons.add(mark.label);
    }
    expect(reasons, hasLength(7));
    for (final xy in ['MM', 'MD', 'AD', 'AM', 'RM', 'RD', 'CM']) {
      final e = entry(xy, 'both');
      expect(e.groups(GitUntrackedMode.hidden),
          [GitChangeGroup.staged, GitChangeGroup.workingTree]);
      expect(e.mark(staged: true).letter, xy[0]);
      expect(e.mark(staged: false).letter, xy[1]);
    }
    expect(entry(' T', 'type').mark(staged: false).letter, 'T');
    expect(entry('!!', 'ignored').mark(staged: false).letter, 'I');
    expect(entry('??', 'new').mark(staged: false).letter, 'U');
    expect(GitUntrackedMode.fromSetting('invalid'), GitUntrackedMode.mixed);
  });

  testWidgets(
      'group and root changes prune stale targets and preserve independent anchors',
      (tester) async {
    final calls = <String>[];
    final entries = [
      entry('UU', 'conflict'),
      entry('MM', 'both'),
      entry(' M', 'next'),
      entry('??', 'new')
    ];
    Future<void> show(GitUntrackedMode mode,
        {String root = 'one', List<GitStatusEntry>? rows}) async {
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark().copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
              body: GitChangesList(
            repository: root,
            entries: rows ?? entries,
            untracked: mode,
            onOpen: (e, {required preserveFocus, required staged}) async {
              calls.add('open $staged ${e.path}');
            },
            onStage: (path) async {
              calls.add('stage $path');
            },
            onUnstage: (path) async {
              calls.add('unstage $path');
            },
          ))));
      await tester.pump();
    }

    bool selected(String id) =>
        tester.widget<ListTile>(key('git-$id')).selected;
    bool focused(String id) =>
        tester.widget<Semantics>(key('git-focus-$id')).properties.focused!;
    Future<void> click(String id, LogicalKeyboardKey modifier) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.tap(key('git-$id'));
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    await show(GitUntrackedMode.mixed);
    await click('s-both', LogicalKeyboardKey.controlLeft);
    await click('w-new', LogicalKeyboardKey.controlLeft);
    await show(GitUntrackedMode.separate);
    expect(selected('s-both'), isTrue);
    expect(selected('w-both'), isFalse);
    expect(selected('u-new') && focused('u-new'), isTrue);
    await click('w-next', LogicalKeyboardKey.shiftLeft);
    expect(
        selected('w-next') && selected('u-new') && selected('s-both'), isTrue);
    await show(GitUntrackedMode.hidden);
    expect(key('git-u-new'), findsNothing);
    expect(focused('w-next'), isTrue);
    await show(GitUntrackedMode.separate);
    expect(selected('u-new'), isFalse);
    await click('w-both', LogicalKeyboardKey.shiftLeft);
    expect(selected('w-both') && selected('w-next'), isTrue);
    expect(selected('u-new'), isFalse);
    await tester.tap(key('git-action-s-both'));
    await tester.tap(key('git-action-w-both'));
    await tester.tap(key('git-action-u-new'));
    expect(calls, ['unstage both', 'stage both', 'stage new']);
    await tester.tap(key('git-group-merge'));
    await tester.pump();
    expect(key('git-m-conflict'), findsNothing);
    expect(focused('w-both'), isTrue);
    await show(GitUntrackedMode.separate, root: 'two');
    expect(
        focused('w-both') || selected('w-both') || selected('s-both'), isFalse);
    await tester.tap(key('git-m-conflict'));
    await tester.pump();
    expect(calls.last, 'open false conflict');
    await show(GitUntrackedMode.separate,
        root: 'two', rows: [entry('M ', 'conflict')]);
    expect(focused('s-conflict') || selected('s-conflict'), isFalse);
    await show(GitUntrackedMode.mixed, rows: []);
    expect(find.text('工作区干净'), findsOneWidget);
    await show(GitUntrackedMode.separate);
    expect(selected('s-both'), isFalse);
  });

  testWidgets('each workspace folder owns its group policy and actions',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-groups-roots-');
    final dir = temp.resolveSymbolicLinksSync();
    String path(String name) => p.join(dir, name);
    final left = path('one'), right = path('two');
    tester.view.physicalSize = const Size(1440, 950);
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
      Directory(p.join(root, '.vscode')).createSync(recursive: true);
      final result = Process.runSync('git', ['init', '-b', p.basename(root)],
          workingDirectory: root);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      File(p.join(root, '.git', 'info', 'exclude'))
          .writeAsStringSync('.vscode/\n', mode: FileMode.append);
      File(p.join(root, '.vscode', 'settings.json'))
          .writeAsStringSync(jsonEncode({
        'git.untrackedChanges': root == left ? 'separate' : 'hidden',
        'git.alwaysShowStagedChangesResourceGroup': root == right,
      }));
      File(p.join(root, 'shared.txt')).writeAsStringSync(p.basename(root));
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'scm.alwaysShowRepositories': true,
    }));
    final manifest = File(path('groups.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ],
      }));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    GitChangesList? list() => tester
        .widgetList<GitChangesList>(find.byType(GitChangesList))
        .firstOrNull;
    Future<void> active(String root) async {
      for (var i = 0; i < 260; i++) {
        if (list()?.repository == root) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('not selected: $root');
    }

    await active(left);
    final stale = list()!;
    expect(key('git-u-shared.txt'), findsOneWidget);
    expect(key('git-group-true'), findsNothing);
    await tester.tap(find.byKey(ValueKey(('git-repository', right))));
    await active(right);
    expect(list()!.untracked, GitUntrackedMode.hidden);
    expect(list()!.entries, isEmpty);
    expect(find.text('暂存的更改（0）'), findsOneWidget);
    expect(find.text('没有可见更改（已隐藏未跟踪文件）'), findsOneWidget);
    await stale.onStage('shared.txt');
    for (final root in [left, right]) {
      final staged =
          Process.runSync('git', ['ls-files'], workingDirectory: root);
      expect(staged.exitCode, 0);
      expect(staged.stdout, isEmpty);
    }
    await tester.tap(find.byKey(ValueKey(('git-repository', left))));
    await active(left);
    expect(key('git-u-shared.txt'), findsOneWidget);
    expect(key('git-group-true'), findsNothing);
  });

  testWidgets('stale untracked context action is retired on regrouping',
      (tester) async {
    final calls = <String>[];
    Future<void> show(GitUntrackedMode mode) => tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: GitChangesList(
          entries: [entry('??', 'new')],
          untracked: mode,
          onOpen: (e, {required preserveFocus, required staged}) async {},
          onStage: (path) async {
            calls.add(path);
          },
          onUnstage: (_) async {},
        ))));
    await show(GitUntrackedMode.mixed);
    await tester.tap(key('git-w-new'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(key('scm-context-stage'), findsOneWidget);
    await show(GitUntrackedMode.separate);
    await tester.tap(key('scm-context-stage'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(key('git-u-new'), findsOneWidget);
  });

  testWidgets(
      'actual Git index, worktree, merge and resource settings stay independent',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-groups-');
    String path(String name) => p.join(profile.path, name);
    final root = Directory(path('repo'))..createSync();
    File file(String name) => File(p.join(root.path, name));
    const old = '-中文 👩‍💻 e\u0301.txt', renamed = '新 名字 😀.txt';
    tester.view.physicalSize = const Size(1550, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    String git(List<String> args, {int exit = 0}) {
      final result = Process.runSync(
          'git',
          [
            '-c',
            'commit.gpgsign=false',
            '-c',
            'user.name=Fixture',
            '-c',
            'user.email=fixture@example.invalid',
            ...args
          ],
          workingDirectory: root.path,
          stdoutEncoding: utf8);
      expect(result.exitCode, exit, reason: result.stderr.toString());
      return result.stdout as String;
    }

    git(['init', '-q', '-b', 'initial']);
    git(['config', 'core.autocrlf', 'false']);
    final bytes = utf8.encode('\uFEFFe\u0301 👩‍💻\r\n');
    file(old).writeAsBytesSync(bytes);
    file('mm.txt').writeAsStringSync('base\n');
    file('md.txt').writeAsStringSync('partial\n');
    file('uu.txt').writeAsStringSync('base\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    git(['switch', '-qc', 'other']);
    file('uu.txt').writeAsStringSync('theirs\n');
    git(['commit', '-qam', 'theirs']);
    git(['switch', '-q', 'initial']);
    file('uu.txt').writeAsStringSync('ours\n');
    git(['commit', '-qam', 'ours']);
    git(['merge', '--no-edit', 'other'], exit: 1);
    file('mm.txt').writeAsStringSync('index\n');
    file('md.txt').writeAsStringSync('changed\n');
    git(['add', '--', 'mm.txt', 'md.txt']);
    git(['mv', '--', old, renamed]);
    file('md.txt').deleteSync();
    file('mm.txt').writeAsStringSync('working\n');
    final fresh = file('dir/new.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('fresh\n');
    final head = git(['rev-parse', 'HEAD']);
    final initial = git(['ls-files', '-s']);
    void settings(String mode, {bool always = false}) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          'git.untrackedChanges': mode,
          'git.alwaysShowStagedChangesResourceGroup': always,
        }));
    settings('mixed');
    late CommandService commands;
    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 260; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('$reason version=${commands.context['git.statusVersion']}');
    }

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
    bool visible(String id) => key('git-$id').evaluate().isNotEmpty;
    await until(() => visible('w-dir/new.txt'), 'nested file');
    GitChangesList list() =>
        tester.widget<GitChangesList>(find.byType(GitChangesList));
    int version() => commands.context['git.statusVersion'] as int;
    expect(
        p.equals(list().repository, root.resolveSymbolicLinksSync()), isTrue);
    expect(find.text('合并更改（1）'), findsOneWidget);
    expect(find.text('暂存的更改（3）'), findsOneWidget);
    expect(find.text('更改（3）'), findsOneWidget);
    expect(find.text('$old → $renamed'), findsOneWidget);
    expect(tester.widget<FilledButton>(key('commit-button')).onPressed, isNull);
    final markers = {
      'm-uu.txt': '!',
      's-mm.txt': 'M',
      's-md.txt': 'M',
      's-$renamed': 'R',
      'w-mm.txt': 'M',
      'w-md.txt': 'D',
      'w-dir/new.txt': 'U'
    };
    for (final row in markers.entries) {
      final tile = tester.widget<ListTile>(key('git-${row.key}'));
      final icon = tile.leading! as Tooltip;
      expect(icon.message, contains(list().repository));
      expect((icon.child! as Text).data, row.value);
      expect(tester.widget<IconButton>(key('git-action-${row.key}')).tooltip,
          row.key.startsWith('s-') ? '取消暂存' : '暂存');
    }
    expect(visible('s-uu.txt') || visible('w-uu.txt'), isFalse);
    expect(
        tester
            .widget<Text>(find.descendant(
                of: key('git-w-md.txt'), matching: find.text('md.txt')))
            .style!
            .decoration,
        TextDecoration.lineThrough);
    await tester.tap(key('git-action-m-uu.txt'));
    await tester.pumpAndSettle();
    expect(key('git-confirm-stage-conflict'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('取消')));
    await tester.pumpAndSettle();
    settings('separate');
    await until(() => visible('u-dir/new.txt'), 'separate');
    expect(visible('w-dir/new.txt'), isFalse);
    final first = version();
    settings('hidden', always: true);
    await until(
        () =>
            version() > first &&
            !visible('u-dir/new.txt') &&
            !list().entries.any((e) => e.isUntracked),
        'hidden');
    expect(git(['ls-files', '-s']), initial);
    final second = version();
    settings('separate', always: true);
    await until(
        () => version() > second && visible('u-dir/new.txt'), 'restore');
    expect(file(renamed).readAsBytesSync(), bytes);
    expect(file('md.txt').existsSync(), isFalse);
    await tester.tap(key('git-action-s-mm.txt'));
    await until(
        () => !visible('s-mm.txt') && visible('w-mm.txt'), 'unstage MM');
    expect(git(['show', ':mm.txt']), 'base\n');
    expect(file('mm.txt').readAsStringSync(), 'working\n');
    await tester.tap(key('git-action-w-mm.txt'));
    await until(
        () => visible('s-mm.txt') && !visible('w-mm.txt'), 'stage work');
    expect(git(['show', ':mm.txt']), 'working\n');
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['ls-files', '-u']), contains('uu.txt'));
    git(['restore', '--source=HEAD', '--staged', '--worktree', '--', '.']);
    git(['merge', '--quit']);
    fresh.deleteSync();
    unawaited(commands.execute('git.refresh'));
    await until(() => list().entries.isEmpty, 'clean');
    expect(find.text('工作区干净'), findsOneWidget);
    expect(find.text('更改（0）'), findsOneWidget);
    expect(find.text('暂存的更改（0）'), findsOneWidget);
    expect(visible('group-merge') || visible('group-untracked'), isFalse);
    settings('mixed');
    await until(() => !visible('group-true'), 'default empty');
    expect(visible('group-false'), isTrue);
    expect(file(old).readAsBytesSync(), bytes);
  });
}
