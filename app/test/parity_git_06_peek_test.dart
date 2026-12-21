import 'dart:convert';
import 'dart:io';

import 'dart:async';
import 'package:alula_app/editor/editor_rendering.dart';
import 'package:alula_app/git/git_quick_diff_peek.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:flutter/services.dart';

import 'package:alula_app/git/git_quick_diff.dart';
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

class _Fixture {
  _Fixture(Directory profile)
      : root = Directory(p.join(profile.path, 'root'))..createSync() {
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
  }

  final Directory root;
  File file(String name) => File(p.join(root.path, name));

  List<int> git(List<String> args) {
    final r = Process.runSync('git', ['--literal-pathspecs', ...args],
        workingDirectory: root.path, stdoutEncoding: null);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    return r.stdout as List<int>;
  }

  void put(String text) => file(name).writeAsStringSync(encoded(text));
  void seed() {
    put(original.replaceFirst('索引', '基线'));
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    put(original);
    git(['add', name]);
    put(working);
  }
}

const original = '索引\n固定\n旧甲\n旧乙\n旧丙\n间隔\n旧尾\n锚点\n';
const working = '索引\n固定\n新甲\n中😀e\u0301\n新丙\n间隔\n新尾\n锚点\n';
const name = '中文 😀.txt';
String encoded(String value) => '\uFEFF${value.replaceAll('\n', '\r\n')}';
void main() {
  setUpAll(mockNativeDragDrop);
  test('source navigation, deletion anchors and wrap follow selected base', () {
    final view = computeGitQuickDiffView((
      base: (
        head: 'one\ntwo\nthree\nfour\nfive\nsix',
        index: 'first\ntwo\nthree\nfour\nfive\nsix'
      ),
      text: 'first\ntwo\n3\nfour\nsix',
      ignoreTrimWhitespace: false
    ));
    final blocks = view.blocks;
    expect(blocks.length, 3);
    final first = gitQuickDiffTarget(blocks, 1, forward: true);
    expect(first.before, ['one']);
    expect(first.secondary, isTrue);
    expect(gitQuickDiffTarget(blocks, 1, forward: true, opened: first),
        same(first));
    final middle = gitQuickDiffTarget(blocks, 3, forward: true);
    expect(middle.before, ['three']);
    expect(middle.after, ['3']);
    final last = gitQuickDiffTarget(blocks, 3, forward: true, opened: middle);
    expect(last.start, 4);
    expect(last.end, 4);
    expect(last.before, ['five']);
    expect(last.after, isEmpty);
    expect(gitQuickDiffTarget(blocks, 4, forward: true, opened: last),
        same(middle));
    expect(gitQuickDiffTarget(blocks, 3, forward: false, opened: middle),
        same(last));
    expect(
        gitQuickDiffTarget(blocks, 1, forward: false, jump: true), same(last));
    expect(
        gitQuickDiffTarget(blocks, 4, forward: true, jump: true), same(first));
    expect(
        computeGitQuickDiffView((
          base: (head: null, index: 'a\nb'),
          text: 'a\nb',
          ignoreTrimWhitespace: false
        )).blocks,
        isEmpty);
  });
  for (final cleanStart in [false, true]) {
    testWidgets(
        cleanStart
            ? 'save preserves a peek on a newly edited clean file until the buffer matches the index'
            : 'gutter and keyboard cycle inline changes, switch base, restore focus and clear stale peek',
        (tester) async {
      final profile = Directory.systemTemp.createTempSync('alula-lines-');
      String path(String name) => p.join(profile.path, name);
      final repo = _Fixture(profile)..seed();
      if (cleanStart) {
        repo.git(
            ['restore', '--source=HEAD', '--staged', '--worktree', '--', name]);
        repo.file('ready.txt').writeAsStringSync('ready');
      }
      final disk = repo.file(name).readAsBytesSync();
      final journal = SessionStore(path: path('session.json'))
        ..save({
          'v': 1,
          'focused': 'editor',
          'workspace': repo.root.path,
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 10,
              'docs': [
                {'id': 10, 'path': repo.file(name).path}
              ]
            }
          ]
        });
      tester.view.physicalSize = const Size(1600, 1150);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await flushLocalHistory(tester, profile);
        await deleteWatchedFixture(profile, tester: tester);
      });
      File(path('settings.json')).writeAsStringSync(jsonEncode({
        'security.workspace.trust.enabled': false,
        'git.autorefresh': false,
        'scm.diffDecorationsGutterWidth': 5,
      }));
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
              autoFolder: repo.root.path,
              autoLsp: false,
              layoutStore: LayoutStore(path: path('layout.json')),
              sessionStore: journal,
              keybindingsStore: KeybindingsStore(path: path('keys.json')),
              recentHistoryPath: path('recent.json'),
              onCommandServiceReady: (s) => commands = s)));
      await tester.pumpAndSettle();
      await commands.execute('workbench.view.scm');
      Future<void> until(bool Function() done, String label) async {
        for (var i = 0; i < 300; i++) {
          if (done()) return;
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 40)));
          await tester.pump(const Duration(milliseconds: 80));
        }
        fail('timeout $label');
      }

      final field = find.byKey(const ValueKey('rust-bounded-text-input'));
      await tester.tap(field);
      await tester.pumpAndSettle();
      final ctl = tester.widget<TextField>(field).controller!;
      const next = 'editor.action.dirtydiff.next';
      final peek = find.byType(GitQuickDiffPeek);
      GitQuickDiffPeek active() => tester.widget<GitQuickDiffPeek>(peek);
      Future<void> key(LogicalKeyboardKey key, {bool shift = false}) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
      }

      Future<void> toggle() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
      }

      if (cleanStart) {
        // Start from a clean tracked file with no SCM entry. A save clears the
        // dirty flag without updating Git status when autorefresh is disabled.
        Future<void> save() async {
          var finished = false;
          unawaited(commands
              .execute('workbench.action.files.save')
              .whenComplete(() => finished = true));
          await until(() => finished, 'save');
          await tester.pumpAndSettle();
        }

        final clean = original.replaceFirst('索引', '基线');
        await until(
            () =>
                tester
                    .widgetList<GitChangesList>(find.byType(GitChangesList))
                    .any((list) =>
                        list.entries.length == 1 &&
                        list.entries.single.path == 'ready.txt') &&
                ctl.text == clean,
            'initial clean document and Git status');
        expect(commands.isEnabled(next), isFalse);
        final changed = clean.replaceFirst('旧乙', '保存中');
        await tester.enterText(field, changed);
        await until(() => commands.isEnabled(next), 'unsaved');
        await key(LogicalKeyboardKey.f3);
        expect(active().block.after, ['保存中']);
        await save();
        expect(
            repo.file(name).readAsBytesSync(), utf8.encode(encoded(changed)));
        expect(active().block.after, ['保存中']);
        expect(commands.isEnabled(next), isTrue);
        await tester.enterText(field, clean);
        await until(
            () =>
                peek.evaluate().isEmpty &&
                !commands.isEnabled(next) &&
                !commands.isEnabled('closeQuickDiff'),
            'clear after save');
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        return;
      }
      await until(() => commands.isEnabled(next), 'quick diff');
      ctl.selection = TextSelection.collapsed(offset: working.indexOf('中'));
      await tester.pump();
      await key(LogicalKeyboardKey.f3);
      expect(peek, findsOneWidget);
      expect(active().block.before, ['旧甲', '旧乙', '旧丙']);
      expect(active().block.end, 5);
      expect(find.byKey(const ValueKey('rust-editor-inline-overlay')),
          findsOneWidget);
      await key(LogicalKeyboardKey.f3);
      expect(active().block.start, 7);
      await key(LogicalKeyboardKey.f3, shift: true);
      expect(active().block.start, 3);
      await toggle();
      expect(tester.state<GitQuickDiffPeekState>(peek).focus.hasFocus, isTrue);
      await toggle();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await tester.tap(find.byKey(const ValueKey('quickDiff.base.switch')));
      await tester.pumpAndSettle();
      expect(active().block.secondary, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(peek, findsNothing);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await key(LogicalKeyboardKey.f5);
      expect(peek, findsNothing);
      expect(ctl.selection.baseOffset, working.indexOf('新尾'));
      final gutter = find.byKey(const ValueKey('rust-editor-gutter'));
      final box = tester.getRect(gutter);
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<EditorGutterPainter>()
          .single;
      final tp = TextPainter(
          text: TextSpan(text: working, style: painter.style),
          textDirection: painter.textDirection,
          strutStyle: painter.strutStyle)
        ..layout(maxWidth: painter.textWidth);
      final y = tp
              .getOffsetForCaret(
                  TextPosition(offset: working.indexOf('新尾')), Rect.zero)
              .dy +
          painter.padding.top +
          5;
      tp.dispose();
      await tester.tapAt(Offset(box.right - 3, box.top + y));
      await tester.pumpAndSettle();
      expect(active().block.start, 7);
      await tester.enterText(field, working.replaceFirst('新尾', '编辑'));
      await until(
          () =>
              peek.evaluate().isNotEmpty && active().block.after.contains('编辑'),
          'edit');
      expect(repo.file(name).readAsBytesSync(), disk);
      await tester.enterText(field, original.replaceFirst('索引', '基线'));
      await tester.pump();
      repo.git(['reset', '-q', 'HEAD', '--', name]);
      unawaited(commands.execute('git.refresh'));
      await until(
          () => peek.evaluate().isEmpty && !commands.isEnabled(next), 'clear');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(commands.isEnabled(next), isFalse);
    });
  }
}
