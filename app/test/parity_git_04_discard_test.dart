import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_resource.dart';
import 'package:flutter/services.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

Finder key(String id) => find.byKey(ValueKey(id));

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
      'discard confirms exact files, keeps staged data and isolates repositories and partial failures',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-batch-');
    String path(String name) => p.join(profile.path, name);
    final left = Directory(path('left'))..createSync();
    final right = Directory(path('right'))..createSync();
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    File file(String name, {Directory? root}) =>
        File(p.join((root ?? left).path, '$name.txt'));
    String git(List<String> args, {Directory? root, int exit = 0}) {
      final r = Process.runSync('git', ['--literal-pathspecs', ...args],
          workingDirectory: (root ?? left).path, stdoutEncoding: utf8);
      expect(r.exitCode, exit, reason: r.stderr.toString());
      return r.stdout as String;
    }

    String work(String n) => '\ufeffwork $n 👩‍💻 e\u0301\r\n';
    for (final root in [left, right]) {
      void run(List<String> args) => git(args, root: root);
      run(['init', '-q', '-b', 'main']);
      run(['config', 'core.autocrlf', 'false']);
      run(['config', 'user.name', 'Test']);
      run(['config', 'user.email', 'fixture@example.invalid']);
      run(['config', 'commit.gpgsign', 'false']);
      for (final n in ['a', 'b', 'c', 'e', 'f']) {
        file(n, root: root).writeAsStringSync('base $n\r\n');
      }
      run(['add', '.']);
      run(['commit', '-qm', 'base']);
      for (final n in ['a', 'b']) {
        file(n, root: root).writeAsStringSync('index\r\n');
      }
      run(['add', '.']);
      for (final n in ['a', 'c', 'e', 'f']) {
        file(n, root: root).writeAsStringSync(work(n));
      }
      file('b', root: root).deleteSync();
      file('d', root: root).writeAsStringSync('keep');
    }
    final index = ['ls-files', '--stage', '-z'];
    final untouched = git(index, root: right);
    final head = git(['rev-parse', 'HEAD']);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
    }));
    final manifest = File(path('batch.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left.path},
          {'path': right.path}
        ]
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
    Future<void> until(bool Function() ready, String label) async {
      for (var i = 0; i < 360; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(label);
    }

    bool visible(String id) => key(id).evaluate().isNotEmpty;
    int version() => commands.context['git.statusVersion'] as int? ?? 0;
    Future<void> click(String row, {bool range = false}) async {
      final modifier =
          range ? LogicalKeyboardKey.shiftLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.tap(key('git-$row.txt'));
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    await until(() => visible('git-discard-a.txt'), 'initial');
    final list = tester.widget<GitChangesList>(find.byType(GitChangesList));
    expect(p.equals(list.repository, left.resolveSymbolicLinksSync()), isTrue);
    final foreign = (
      root: right.path,
      targets: [(entry: list.entries.first, group: GitChangeGroup.workingTree)],
      preserveFocus: true,
      selected: true
    );
    await list.onIndexAction!('git.clean', foreign);
    expect(key('git-discard-dialog'), findsNothing);
    final initial = git(index);
    void verify() {
      expect(git(index), initial);
      expect(git(index, root: right), untouched);
      expect(git(['rev-parse', 'HEAD']), head);
      expect(file('a', root: right).readAsBytesSync(), utf8.encode(work('a')));
      expect(file('d').readAsStringSync(), 'keep');
    }

    Future<void> show(String name) async {
      await tester.tap(key(name));
      await until(() => visible('git-discard-confirm'), 'confirmation $name');
      await tester.pumpAndSettle();
    }

    Future<void> confirm(
        {bool failure = false, bool trackedOnly = false}) async {
      final old = version();
      await tester.tap(
          key(trackedOnly ? 'git-discard-tracked' : 'git-discard-confirm'));
      await until(() => version() > old, 'refresh');
      if (failure) {
        await until(() => find.textContaining('项需核对').evaluate().isNotEmpty,
            'per-file failure');
        await tester.pumpAndSettle();
        expect(key('git-batch-retry-e.txt'), findsNothing);
        expect(find.text('e.txt'), findsWidgets);
        await tester.tap(find.text('关闭').last);
      }
      await tester.pumpAndSettle();
      verify();
    }

    await show('git-discard-a.txt');
    expect(find.text('确定要放弃“a.txt”的更改吗？'), findsOneWidget);
    await tester.tap(key('git-discard-cancel'));
    await tester.pumpAndSettle();
    verify();
    expect(file('a').readAsBytesSync(), utf8.encode(work('a')));
    await show('git-discard-a.txt');
    await confirm();
    expect(file('a').readAsStringSync(), 'index\r\n');
    expect(key('git-discard-a.txt'), findsNothing);
    await show('git-discard-b.txt');
    expect(find.text('还原文件'), findsOneWidget);
    await confirm();
    expect(file('b').readAsStringSync(), 'index\r\n');
    await click('w-c');
    await click('w-e');
    await tester.tap(key('git-w-e.txt'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await show('scm-context-discard');
    expect(find.text('放弃全部 2 个文件'), findsOneWidget);
    file('e').writeAsStringSync('external');
    await confirm(failure: true);
    expect(file('c').readAsStringSync(), 'base c\r\n');
    expect(file('e').readAsStringSync(), 'external');
    expect(file('f').readAsBytesSync(), utf8.encode(work('f')));
    await show('scm-inline-git.cleanAll');
    expect(find.text('仅放弃 2 个已跟踪文件的更改'), findsOneWidget);
    expect(find.textContaining('  d.txt'), findsOneWidget);
    await confirm(trackedOnly: true);
    expect(file('e').readAsStringSync(), 'base e\r\n');
    expect(file('f').readAsStringSync(), 'base f\r\n');
    expect(git(['status', '--porcelain', '-z']).replaceAll('\u0000', '|'),
        'M  a.txt|M  b.txt|?? d.txt|');
  });
}
