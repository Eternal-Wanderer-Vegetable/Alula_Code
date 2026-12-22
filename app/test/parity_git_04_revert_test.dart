import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_change_editor.dart';
import 'package:alula_app/git/git_change_preview.dart';
import 'package:alula_app/git/git_selected_lines.dart';
import 'package:alula_app/git/git_revert.dart';
import 'package:alula_app/editor/diff_revert_plan.dart';
import 'package:alula_app/editor/diff_view_model.dart';
import 'package:flutter/services.dart';
import 'package:alula_app/git/git_cli.dart';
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

const original = '索引\n旧甲\n旧乙\n旧丙\n间隔\n旧尾\n锚点\n';
const working = '索引\n新甲\n中😀e\u0301\n新丙\n间隔\n新尾\n锚点\n';
const name = '中文 😀.txt';
String encoded(String value) => '\uFEFF${value.replaceAll('\n', '\r\n')}';

void main() {
  setUpAll(mockNativeDragDrop);
  test(
      'Git selects whole intersecting changes, clamps UTF-16 columns and keeps direction',
      () {
    final diff = computeDiffViewModel(original, working);
    final emoji = working.indexOf('😀');
    final reverse = TextSelection(baseOffset: emoji + 2, extentOffset: emoji);
    final last = TextSelection.collapsed(offset: working.indexOf('尾'));
    expect(gitRevertHunks(diff, [reverse]), [0]);
    expect(gitRevertHunks(diff, [last, reverse, reverse]), [0, 1]);
    expect(
        gitRevertHunks(
            diff, [TextSelection.collapsed(offset: working.indexOf('间隔'))]),
        isEmpty);
    expect(gitRevertSelections(diff, original, [reverse, last]), [
      TextSelection(
          baseOffset: original.indexOf('乙') + 1,
          extentOffset: original.indexOf('乙')),
      TextSelection.collapsed(offset: original.indexOf('尾'))
    ]);
    expect(
        gitRevertSelections(computeDiffViewModel('😀', 'ab'), '😀',
            [const TextSelection.collapsed(offset: 1)]).single.extentOffset,
        0);
    expect(
        KeybindingSet.defaultsFor(
            TargetPlatform.macOS)['git.revertSelectedRanges'],
        'cmd+k cmd+r');
  });
  test('deletion touches the gap, EOF includes only its own separator', () {
    final diff = computeDiffViewModel('ab\nb\nc', 'ab\nc');
    for (final offset in [0, 1, 2, 3, 4]) {
      expect(gitRevertHunks(diff, [TextSelection.collapsed(offset: offset)]),
          offset == 2 || offset == 3 ? [0] : <int>[],
          reason: 'offset $offset');
    }
    for (final a in ['a\n', 'a\nb', 'a\nb\n', 'a\n😀\nc']) {
      for (final (left, right) in [(a, 'a'), ('a', a)]) {
        final d = computeDiffViewModel(left, right);
        final h = diffRevertRanges(d, [0]).single;
        expect(
            right.replaceRange(h.modifiedStartUtf16, h.modifiedEndUtf16,
                left.substring(h.originalStartUtf16, h.originalEndUtf16)),
            left);
      }
    }
  });
  test('index changes and cancelled reads never stage or save', () async {
    final profile = Directory.systemTemp.createTempSync('alula-revert-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile)..seed();
    final git = GitCli(root: repo.root.path);
    var count = 0;
    await expectLater(gitRevertBase(git, name, current: () => ++count < 2),
        throwsA(isA<GitError>()));
    await expectLater(
        gitRevertBase(git, name, current: () => true, expected: 'stale'),
        throwsA(isA<GitError>()));
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(original)));
    expect(repo.file(name).readAsBytesSync(), utf8.encode(encoded(working)));
  });
  testWidgets(
      'workspace chord, peek and comparison share one undo per revert and reject stale inputs',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-revert-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Fixture(profile)..seed();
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
    Finder key(String id) => find.byKey(ValueKey(id));
    bool visible(String id) => key(id).evaluate().isNotEmpty;
    GitChangeEditor? editor() => tester
        .widgetList<GitChangeEditor>(find.byType(GitChangeEditor))
        .firstOrNull;
    GitChangePreview? active() => editor()?.preview;
    Future<void> until(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('timeout $label');
    }

    Future<GitChangePreview> click(String id, String title) async {
      await tester.tap(key(id));
      await until(() => active()?.title == title, title);
      await tester.pumpAndSettle();
      return active()!;
    }

    Future<void> chord() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    await until(() => visible('git-w-$name'), 'status');
    await click('git-w-$name', '$name（工作区）');
    final field = key('rust-bounded-text-input');
    TextEditingController ctl() =>
        tester.widget<TextField>(field.last).controller!;
    final first = original.replaceFirst('旧尾', '新尾');
    await tester.showKeyboard(field);
    final pos = working.indexOf('😀');
    final selection = TextSelection(baseOffset: pos + 2, extentOffset: pos);
    await until(
        () => commands.isEnabled('editor.action.dirtydiff.next'), 'gutter');
    ctl().selection = selection;
    await tester.pump();
    await commands.execute('editor.action.dirtydiff.next');
    await tester.pumpAndSettle();
    if (!visible('git.revertChange')) {
      await tester.tap(key('quickDiff.base.switch'));
      await tester.pumpAndSettle();
    }
    await tester.tap(key('git.revertChange'));
    await tester.pumpAndSettle();
    await tester.tap(key('git-gutter-confirm'));
    await until(() => ctl().text == first, 'peek');
    await commands.execute('closeQuickDiff');
    await tester.pumpAndSettle();
    await commands.execute('editor.undo');
    await tester.pumpAndSettle();
    expect(ctl().text, working);
    await tester.showKeyboard(field);
    ctl().selection = selection;
    await tester.pump();
    await chord();
    await until(() => ctl().text == first, 'chord');
    expect(ctl().selection.extentOffset, original.indexOf('乙'));
    await commands.execute('editor.undo');
    await tester.pumpAndSettle();
    expect(ctl().text, working);
    expect(ctl().selection, selection);
    await commands.execute('editor.redo');
    await tester.pumpAndSettle();
    expect(ctl().text, first);
    await commands.execute('editor.undo');
    await tester.pumpAndSettle();
    await tester.tap(key('git-change-right'));
    await until(() => visible('git-change-revert-block-0'), 'compare');
    await tester.pumpAndSettle();
    await tester.tap(key('git-change-revert-block-0'));
    await until(() => ctl().text == first, 'block');
    await commands.execute('editor.undo');
    await tester.pumpAndSettle();
    expect(ctl().text, working);
    await until(() => visible('git-change-revert-selection'), 'selection');
    ctl().selection = TextSelection.collapsed(offset: working.indexOf('新尾'));
    await tester.pump();
    await tester.tap(key('git-change-revert-selection'));
    await until(() => ctl().text == working.replaceFirst('新尾', '旧尾'), 'caret');
    await commands.execute('editor.undo');
    await tester.pumpAndSettle();
    await until(() => visible('git-change-revert-block-0'), 'stale');
    final pending = commands.execute('git.revertSelectedRanges');
    final newer = working.replaceFirst('新尾', '未保存');
    ctl().value = TextEditingValue(
        text: newer,
        selection: TextSelection.collapsed(offset: newer.indexOf('未保存')));
    var done = false;
    pending.whenComplete(() => done = true);
    await until(() => done, 'cancelled');
    await tester.pumpAndSettle();
    expect(ctl().text, newer);
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(original)));
    expect(repo.file(name).readAsBytesSync(), disk);
    await tester.tap(key('git-change-close'));
    await tester.pumpAndSettle();
    expect(ctl().text, newer);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
