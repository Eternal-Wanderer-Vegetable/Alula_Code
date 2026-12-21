import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_decorations.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/workbench/activity_bar.dart';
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

GitStatusEntry entry(String code, String path) =>
    GitStatusEntry(x: code[0], y: code[1], path: path);

void main() {
  setUpAll(mockNativeDragDrop);
  test('badge sums group resources, ignores never enter the change list', () {
    final snapshot = GitStatusSnapshot('root', 1, (
      branch: 'initial',
      head: null,
      tracking: const GitBranchStatus(),
      metadata: const <String>[],
      entries: [
        entry('MM', 'same'),
        entry('MD', 'gone/drop'),
        entry('UU', 'merge'),
        entry('??', 'nested/child'),
        entry('!!', 'cache'),
        entry('!!', 'ignored')
      ]
    ));
    expect(snapshot.entries.map((e) => e.path),
        ['same', 'gone/drop', 'merge', 'nested/child']);
    final index = snapshot.decorations;
    for (final mode in GitUntrackedMode.values) {
      expect(index.count('all', mode), mode == GitUntrackedMode.hidden ? 5 : 6);
      expect(index.count('tracked', mode), 5);
      expect(index.count('off', mode), 0);
    }
    const palette = {
      'gitDecoration.stageModifiedResourceForeground': 0xff112233,
      'gitDecoration.modifiedResourceForeground': 0xff223344,
      'gitDecoration.ignoredResourceForeground': 0xff334455
    };
    final both = snapshot.entries.first;
    expect(both.themedMark(true, palette).color, const Color(0xff112233));
    expect(
        index
            .lookup('same',
                directory: false,
                mode: GitUntrackedMode.mixed,
                palette: palette)
            ?.color,
        const Color(0xff223344));
    String? code(String path,
            {bool dir = false,
            GitUntrackedMode mode = GitUntrackedMode.mixed}) =>
        index.lookup(path, directory: dir, mode: mode, palette: palette)?.code;
    expect(code('gone/drop'), 'D');
    expect(code('gone', dir: true), isNull);
    expect(code('merge'), '!');
    expect(code('cache/child'), '');
    expect(code('nested', dir: true), '●');
    expect(code('nested', dir: true, mode: GitUntrackedMode.hidden), isNull);
    expect(code('nested/child', mode: GitUntrackedMode.hidden), isNull);
    final paths =
        GitDecorationIndex([entry(' M', 'right.txt'), entry('??', 'new.txt')]);
    expect(
        paths
            .lookup('.',
                directory: true, mode: GitUntrackedMode.mixed, palette: palette)
            ?.color,
        const Color(0xff73c991));
    final output = GitOutput()..configure(['ls-files']);
    final op = output.begin('root', [
      'ls-files',
      '--others',
      '--ignored',
      '--exclude-standard',
      '--directory',
      '-z'
    ])!;
    expect(op.logStdout, isFalse);
    op.complete(0);
    output.dispose();
  });

  testWidgets(
      'two providers track activity, editor tabs and Explorer through settings, close and external clean',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-badges-');
    String path(String name) => p.join(temp.path, name);
    final left = path('left'), right = path('right');
    tester.view.physicalSize = const Size(1550, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, temp);
      await deleteWatchedFixture(temp, tester: tester);
    });
    void git(String root, List<String> args, {int exit = 0}) {
      final r = Process.runSync(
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
          workingDirectory: root);
      expect(r.exitCode, exit, reason: r.stderr.toString());
    }

    void write(String root, String name, String content) {
      File(p.join(root, name))
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
    }

    for (final root in [left, right]) {
      Directory(root).createSync();
      git(root, ['init', '-q', '-b', 'initial']);
      for (final name in root == left
          ? ['both.txt', 'conflict.txt', 'src/mod.txt', 'gone/drop.txt']
          : ['right.txt']) {
        write(root, name, 'base');
      }
      git(root, ['add', '--all']);
      git(root, ['commit', '-qm', 'base']);
      write(root, '.git/info/exclude', 'ignored.txt\ncache/\n');
      write(root, 'ignored.txt', 'ignored');
      write(root, 'cache/data.txt', 'ignored');
      if (root == left) {
        git(root, ['switch', '-qc', 'other']);
        write(root, 'conflict.txt', 'theirs');
        git(root, ['commit', '-qam', 'theirs']);
        git(root, ['switch', '-q', 'initial']);
        write(root, 'conflict.txt', 'ours');
        git(root, ['commit', '-qam', 'ours']);
        git(root, ['merge', '--no-edit', 'other'], exit: 1);
        write(root, 'both.txt', 'index');
        git(root, ['add', '--', 'both.txt']);
        write(root, 'both.txt', 'work');
        write(root, 'src/mod.txt', 'new');
        File(p.join(root, 'gone/drop.txt')).deleteSync();
      } else {
        write(root, 'right.txt', 'work');
      }
      write(root, 'new.txt', 'new');
    }
    void settings(
        {String count = 'all',
        String scope = 'all',
        bool colors = true,
        String untracked = 'mixed',
        bool automatic = false}) {
      File(path('settings.json')).writeAsStringSync(jsonEncode({
        'security.workspace.trust.enabled': false,
        'git.autorefresh': automatic,
        'git.countBadge': count,
        'scm.countBadge': scope,
        'git.decorations.enabled': colors,
        'git.untrackedChanges': untracked,
        'workbench.colorCustomizations': {
          'gitDecoration.modifiedResourceForeground': '#123456',
          'gitDecoration.stageModifiedResourceForeground': '#345678',
          'gitDecoration.ignoredResourceForeground': '#778899'
        },
      }));
    }

    final readOnly = p.join(left, 'ignored.txt');
    void setReadOnly(bool on) {
      final result = Platform.isWindows
          ? Process.runSync('attrib', [on ? '+R' : '-R', readOnly])
          : Process.runSync('chmod', [on ? '444' : '644', readOnly]);
      expect(result.exitCode, 0);
    }

    setReadOnly(true);
    addTearDown(() => setReadOnly(false));
    final lock = find.byKey(ValueKey('explorer-readonly-decoration:$readOnly'));
    settings();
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
    int count() =>
        tester
            .widget<ActivityBar>(find.byType(ActivityBar))
            .badges['git']
            ?.value ??
        0;
    Future<void> until(bool Function() done, String message) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('$message actual count ${count()}');
    }

    Finder row(String name) => find.byKey(ValueKey((left, p.join(left, name))));
    Finder scm(String name, {String? root}) => find.byKey(
        ValueKey('explorer-scm-decoration:${p.join(root ?? left, name)}'));
    String? code(String name, {String? root}) =>
        tester.widgetList<Text>(scm(name, root: root)).firstOrNull?.data;
    final tab = find.byWidgetPredicate((w) =>
        w is Text &&
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('tab-scm-decoration-'));
    await until(() => count() == 8, 'both roots');
    expect(code('both.txt'), 'M');
    expect(code('conflict.txt'), '!');
    expect(code('new.txt'), 'U');
    expect(code('ignored.txt'), isNull);
    expect(lock, findsOneWidget);
    expect(code('cache'), isNull);
    expect(code('gone'), isNull);
    expect(code('src'), '●');
    expect(code('right.txt', root: right), 'M');
    expect(tester.widget<Text>(scm('both.txt')).style!.color,
        const Color(0xff123456));
    expect(tester.widget<Text>(find.text('ignored.txt').first).style!.color,
        const Color(0xff778899));
    await tester.tap(row('both.txt'));
    await tester.pumpAndSettle();
    await until(() => tab.evaluate().isNotEmpty, 'tab');
    expect(tester.widget<Text>(tab).data, 'M');
    await tester.enterText(find.byType(RustTextInputField), 'unsaved edit');
    await tester.pump();
    final dirty = find.byKey(
        ValueKey('explorer-dirty-decoration:${p.join(left, 'both.txt')}'));
    expect(dirty, findsOneWidget);
    settings(count: 'tracked');
    await until(() => count() == 6, 'tracked');
    settings(count: 'off');
    await until(() => count() == 0, 'off');
    expect(code('both.txt'), 'M');
    settings(colors: false);
    await until(() => count() == 8 && code('both.txt') == null, 'disabled');
    expect(tab, findsNothing);
    expect(lock, findsOneWidget);
    expect(dirty, findsOneWidget);
    expect(tester.widget<Text>(find.text('ignored.txt').first).style!.color,
        const Color(0xff778899));
    settings(scope: 'focused');
    await until(() => count() == 6 && code('both.txt') == 'M', 'focused');
    expect(tab, findsOneWidget);
    settings(untracked: 'hidden');
    await until(() => count() == 6 && code('new.txt') == null, 'hidden');
    settings(untracked: 'separate');
    await until(() => count() == 8 && code('new.txt') == 'U', 'separate');
    var closed = false;
    unawaited(commands.execute('git.close', arguments: right).then((_) {
      closed = true;
    }));
    await until(() => closed, 'close command');
    await until(
        () => count() == 6 && code('right.txt', root: right) == null, 'closed');
    settings(automatic: true);
    await until(() => commands.context['git.autorefresh'] == true, 'automatic');
    git(left,
        ['restore', '--source=HEAD', '--staged', '--worktree', '--', '.']);
    git(left, ['merge', '--quit']);
    File(p.join(left, 'new.txt')).deleteSync();
    await until(
        () => count() == 0 && code('both.txt') == null, 'external clean');
    expect(tab, findsNothing);
    expect(dirty, findsOneWidget);
    expect(File(p.join(left, 'both.txt')).readAsStringSync(), 'base');
  });
}
