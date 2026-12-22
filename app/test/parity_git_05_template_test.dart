import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_repository_selection.dart';
import 'package:alula_app/git/git_input_history.dart';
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

  const name = 'commit 文本.txt';
  const leftTemplate = '\uFEFF  左仓😀\r\n  # 模板\r\n正文 # 保留\r\n';
  const rightTemplate = '# 头注\n右仓\n\n   # 注释\n第二行🙂\n';
  test(
      'input history includes the live draft, deduplicates and restores per root',
      () {
    final a = p.absolute('a', 'same'), b = p.absolute('b', 'same');
    final selection = GitRepositorySelection()..bind('pair', [a, b]);
    selection.reconcile([a, b], null, null);
    final history = selection.history(a);
    for (int i = 1; i <= 103; i++) {
      history.remember('message-$i');
    }
    history.remember('message-99');
    final repeated = GitInputHistory();
    for (int i = 1; i <= 102; i++) {
      repeated.remember('message-$i');
    }
    repeated.remember('message-103', replacement: 'message-99');
    expect(repeated.newestFirst, hasLength(99));
    expect(repeated.newestFirst.last, 'message-4');
    expect(repeated.newestFirst, isNot(contains('message-99')));
    selection.edit(a, const TextEditingValue(text: '返回草稿'));
    final draft = selection.drafts[a];
    // Navigate through all entries including the latest duplicated value.
    final older = [for (int i = 0; i < 99; i++) history.move(-1, draft)!.text];
    expect(older.take(3), ['message-99', 'message-103', 'message-102']);
    expect(older.toSet(), hasLength(99));
    expect(older.last, 'message-5');
    expect(history.move(-1, draft), isNull);
    expect(selection.history(b).move(-1, null), isNull);
    final restored = GitRepositorySelection()
      ..pendingRestore = selection.encode()
      ..bind('pair', [a, b]);
    expect(restored.drafts[a]!.text, '返回草稿');
    expect(restored.history(a).newestFirst, older);
    for (int i = 0; i < 98; i++) {
      history.move(1, draft);
    }
    expect(history.move(1, draft)!.text, '返回草稿');
    expect(history.move(1, draft), isNull);
    history.remember('x' * GitInputHistory.budget);
    expect(history.newestFirst.single.length, GitInputHistory.budget);
    selection.bind('other', [a]);
    expect(selection.history(a).newestFirst, isEmpty);
  });

  test(
      'template read is bounded, optional, UTF-8 and separate from merge precedence',
      () async {
    final dir = Directory.systemTemp.createTempSync('alula-template-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final git = GitCli(
        root: dir.path,
        runner: (exe, args, {workingDirectory}) async {
          expect(args, ['config', '--get', 'commit.template']);
          expect(workingDirectory, dir.path);
          return ProcessResult(1, 0, '$name\n', '');
        });
    final file = File(p.join(dir.path, name));
    expect(await git.commitTemplate(), isNull);
    file.writeAsStringSync(leftTemplate);
    expect(await git.commitTemplate(), '左仓😀\r\n\r\n正文 # 保留');
    file.writeAsStringSync(rightTemplate);
    expect(await git.commitTemplate(), '右仓\n第二行🙂');
    file.writeAsBytesSync([0x41, 0xe4, 0x42, 10, 0x43]);
    expect(await git.commitTemplate(), 'A�B\nC');
    final meta = Directory(p.join(dir.path, '.git'))..createSync();
    File(p.join(meta.path, 'SQUASH_MSG')).writeAsStringSync('squash');
    expect(await git.commitTemplate(automatic: true), 'squash');
    File(p.join(meta.path, 'MERGE_MSG')).writeAsStringSync('merge\n# paths');
    expect(await git.commitTemplate(automatic: true), 'merge');
    expect(await git.commitTemplate(), 'A�B\nC');
    file.writeAsStringSync('x' * 65537);
    expect(await git.commitTemplate(), isNull);
    file.writeAsStringSync('a\u0000b');
    expect(await git.commitTemplate(), isNull);
    file.deleteSync();
    Directory(file.path).createSync();
    expect(await git.commitTemplate(), isNull);
  });

  testWidgets(
      'templates, history boundaries, draft and failed restore stay with their repository',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-template-ui-');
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
      final file = File(p.join(root, name))
        ..writeAsStringSync(root == left ? leftTemplate : rightTemplate);
      git(['config', 'commit.template', root == left ? name : file.path]);
    }
    final manifest = File(p.join(dir, 'roots.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ]
      }));

    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'scm.repositories.selectionMode': 'multiple',
    }));
    const next = 'workbench.scm.action.focusNextInput',
        previous = 'workbench.scm.action.focusPreviousInput';
    late CommandService commands;
    final input = find.byKey(const ValueKey('commit-input'));
    TextField field() => tester.widget<TextField>(input);
    String text() => field().controller!.text;
    Future<void> until(bool Function() ready, String label) async {
      for (var i = 0; i < 360; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      fail(
          '$label branch=${commands.context["scmActiveRepositoryBranchName"]} focus=${commands.context["scmRepository"]}');
    }

    Future<void> focus(String branch, {String command = next}) async {
      var done = false;
      unawaited(commands.execute(command).then((_) => done = true));
      await until(
          () =>
              done &&
              input.evaluate().isNotEmpty &&
              field().focusNode!.hasFocus &&
              commands.context['scmActiveRepositoryBranchName'] == branch,
          command);
      await tester.pumpAndSettle();
      expect(commands.context['scmRepository'], true);
    }

    Future<void> run(String id) async {
      var done = false;
      unawaited(commands.execute(id).then((_) => done = true));
      await until(() => done, id);
      await tester.pumpAndSettle();
    }

    Future<void> arrow({bool older = true, bool force = false}) async {
      if (force) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(
          older ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowDown);
      if (force) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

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
    await until(
        () => commands.context['scmVisibleRepositoryCount'] == 2, 'two roots');
    await focus('left');
    const restore = 'git.restoreCommitTemplate';
    const leftMessage = '左仓😀\r\n\r\n正文 # 保留';
    await until(() => text() == leftMessage, 'left template');
    await focus('right');
    await until(() => text() == '右仓\n第二行🙂', 'right template');
    final template = File(p.join(right, name));
    template.writeAsStringSync('新模板\n# 注释\n行二 # 尾注\n');
    await run('git.refresh');
    await until(() => text() == '新模板\n行二 # 尾注', 'template update');
    await tester.enterText(input, '当前草稿😀');
    template.writeAsStringSync('第三版\n  # 不保留\n第二行\n');
    await run('git.refresh');
    expect(text(), '当前草稿😀');
    await run(restore);
    expect(text(), '第三版\n第二行');
    await tester.enterText(input, '浏览草稿');
    await tester.pump();
    expect(text(), '浏览草稿', reason: 'before up');
    expect(field().controller!.selection.extentOffset, 4);
    await arrow();
    expect(text(), '浏览草稿');
    await arrow(force: true);
    expect(text(), '当前草稿😀');
    expect(field().controller!.selection.extentOffset, 0);
    await arrow(older: false, force: true);
    expect(text(), '浏览草稿');
    field().controller!.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    await arrow();
    expect(text(), '当前草稿😀');
    field().controller!.selection =
        TextSelection.collapsed(offset: text().length);
    await tester.pump();
    await arrow(older: false);
    expect(text(), '浏览草稿');
    await focus('left', command: previous);
    await arrow(force: true);
    expect(text(), leftMessage);
    await focus('right');
    expect(text(), '浏览草稿');
    template.deleteSync();
    await run(restore);
    expect(text(), '浏览草稿');
    Directory(template.path).createSync();
    await run(restore);
    expect(text(), '浏览草稿');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
