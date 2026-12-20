import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_repository_selection.dart';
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

  test('active editor, pin, selection and closed paths have distinct lifetimes',
      () {
    final a = p.absolute('left', 'same');
    final b = p.absolute('right', 'same');
    final c = p.absolute('extra', 'same');
    final state = GitRepositorySelection()..bind('pair', [a, b]);
    void observe(String path) =>
        state.reconcile([a, b, c], p.join(path, 'shared.txt'), path);
    observe(b);
    expect(state.active, b);
    expect(state.visible, {a, b, c});
    state.select(a);
    observe(b);
    expect(state.active, a);
    expect(state.visible, {a});
    state.select(c, range: true);
    expect(state.visible, {a, b, c});
    state.select(c, toggle: true);
    expect(state.visible, {a, b});
    state.select(b, pin: true);
    observe(a);
    expect(state.active, b);
    state.close([b]);
    expect(state.active, a);
    expect(state.pinned, isNull);
    expect(state.focused, a);
    state.edit(a, const TextEditingValue(text: 'draft 😀\r\n'));
    final saved = state.encode();
    final restored = GitRepositorySelection()
      ..pendingRestore = saved
      ..bind('pair', [a, b]);
    restored.reconcile([a, b, c], null, null);
    expect(restored.closed, {b});
    expect(restored.visible, {a});
    expect(restored.drafts[a]!.text, 'draft 😀\r\n');
    expect(restored.manual, isEmpty);
    restored.bind('pair', [a]);
    expect(restored.closed, isEmpty);
    restored.bind('different', [a, b]);
    expect(restored.drafts, isEmpty);
    expect(restored.active, isNull);
    restored.configure(
        singleMode: true, sort: 'path', visibleRows: 1000, show: false);
    restored.reconcile([a, c, b], null, null);
    expect(restored.open, [c, a, b]);
    expect(restored.rows, 64);
    expect(restored.visible, {c});
    restored.select(a, toggle: true);
    expect(restored.visible, {a});
  });

  testWidgets('same-name repositories keep input and retire old callbacks',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-repositories-');
    final dir = temp.resolveSymbolicLinksSync();
    final profile = Directory(p.join(dir, 'profile'))..createSync();
    String path(String name) => p.join(profile.path, name);
    final left = p.join(dir, 'left', 'same');
    final right = p.join(dir, 'right', 'same');
    final extra = p.join(dir, 'extra', 'same');
    const sample = 'shared.txt';
    final bytes = utf8.encode('\uFEFFe\u0301 👩‍💻\r\n');
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    await tester.runAsync(() async {
      for (final root in [left, right, extra]) {
        Directory(root).createSync(recursive: true);
        final git = await Process.run(
            'git', ['init', '-q', '-b', p.basename(p.dirname(root))],
            workingDirectory: root);
        expect(git.exitCode, 0, reason: git.stderr.toString());
        File(p.join(root, sample)).writeAsBytesSync(bytes);
      }
    });
    final manifest = File(p.join(dir, 'roots.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ]
      }));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'scm.repositories.selectionMode': 'multiple',
    }));
    late CommandService commands;
    final input = find.byKey(const ValueKey('commit-input'));
    Finder row(String path) => find.byKey(ValueKey(('git-repository', path)));
    Future<void> until(bool Function() check, String reason) async {
      for (var i = 0; i < 300; i++) {
        if (check()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 35)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(
          '$reason open=${commands.context["gitOpenRepositoryCount"]} closed=${commands.context["git.closedRepositoryCount"]} branch=${commands.context["scmActiveRepositoryBranchName"]}');
    }

    Future<void> active(String branch) async {
      await until(
          () =>
              commands.context['scmActiveRepositoryBranchName'] == branch &&
              input.evaluate().isNotEmpty,
          branch);
      await tester.pumpAndSettle();
    }

    Future<void> run(String id, [Object? target]) async {
      var done = false;
      unawaited(commands.execute(id, arguments: target).then((_) {
        done = true;
      }));
      await until(() => done, id);
      await tester.pumpAndSettle();
    }

    Future<void> mount() async {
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
      await run('workbench.scm.repositories.focus');
    }

    String message() => tester.widget<TextField>(input).controller!.text;
    await mount();
    await active('left');
    expect(commands.context['gitOpenRepositoryCount'], 2);
    expect(commands.context['scmVisibleRepositoryCount'], 2);
    expect(commands.isEnabled('git.closeOtherRepositories'), isTrue);
    expect(row(left), findsOneWidget);
    expect(row(right), findsOneWidget);
    final stale = tester.widget<GitChangesList>(find.byType(GitChangesList));
    await tester.enterText(input, 'left draft 😀');
    await tester.tap(row(right));
    await active('right');
    expect(message(), isEmpty);
    expect(commands.context['scmVisibleRepositoryCount'], 1);
    await tester.enterText(input, 'right draft');
    await run('workbench.scm.repositories.focus');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await active('left');
    expect(message(), 'left draft 😀');
    await run('workbench.view.explorer');
    final rightFile = find.byKey(ValueKey((right, p.join(right, sample))));
    await until(() => rightFile.evaluate().isNotEmpty, 'right editor');
    await tester.tap(rightFile);
    await tester.pumpAndSettle();
    await run('workbench.view.scm');
    await active('right');
    expect(message(), 'right draft');
    expect(commands.context['scmVisibleRepositoryCount'], 2);
    // Editor changes the active branch, not the last focused list row.
    await run('workbench.scm.repositories.focus');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await active('left');
    expect(message(), 'left draft 😀');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row(right));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await active('right');
    await tester.tap(find.byKey(ValueKey(('git-visible', left))));
    await active('left');
    expect(commands.context['scmVisibleRepositoryCount'], 2);
    await run('scm.setActiveProvider', right);
    await active('right');
    await run('scm.setActiveProvider', 'auto');
    await active('right');
    await stale.onStage(sample);
    for (final path in [left, right]) {
      expect(File(p.join(path, '.git', 'index')).existsSync(), isFalse);
    }
    await run('git.close', right);
    await active('left');
    expect(commands.isEnabled('git.closeOtherRepositories'), isFalse);
    expect(commands.isEnabled('git.reopenClosedRepositories'), isTrue);
    expect(row(right), findsNothing);
    await run('git.close', right);
    expect(commands.context['gitOpenRepositoryCount'], 1);
    await run('git.reopenClosedRepositories', right);
    await active('right');
    expect(message(), 'right draft');
    await run('workbench.scm.action.repositories.setSelectionMode.single');
    await until(
        () => commands.context['scmRepositorySelectionMode'] == 'single',
        'single');
    expect(commands.context['scmVisibleRepositoryCount'], 1);
    await run('workbench.scm.action.repositories.setSelectionMode.multiple');
    await until(
        () => commands.context['scmVisibleRepositoryCount'] == 2, 'multiple');
    await run('git.openRepository', extra);
    await active('extra');
    expect(commands.context['gitOpenRepositoryCount'], 3);
    await run('git.closeOtherRepositories', left);
    await active('left');
    expect(commands.context['git.closedRepositoryCount'], 2);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount();
    await active('left');
    expect(message(), 'left draft 😀');
    expect(commands.context['git.closedRepositoryCount'], 2);
    await run('git.close');
    await until(
        () => find.byKey(const ValueKey('git-reopen')).evaluate().isNotEmpty,
        'empty state');
    expect(commands.isEnabled('git.close'), isFalse);
    expect(input, findsNothing);
    await tester.tap(find.byKey(const ValueKey('git-reopen')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(right));
    await active('right');
    expect(message(), 'right draft');
    await run('git.reopenClosedRepositories', left);
    await active('left');
    await run('removeRootFolder', right);
    await until(
        () => commands.context['gitOpenRepositoryCount'] == 1, 'removed right');
    await run('git.close', right);
    expect(commands.context['scmActiveRepositoryBranchName'], 'left');
    for (final root in [left, right, extra]) {
      expect(File(p.join(root, sample)).readAsBytesSync(), bytes);
      expect(File(p.join(root, '.git', 'index')).existsSync(), isFalse);
    }
  });
}
