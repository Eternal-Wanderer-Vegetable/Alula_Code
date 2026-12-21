import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_change_editor.dart';
import 'package:alula_app/git/git_change_preview.dart';
import 'package:alula_app/git/git_selected_lines.dart';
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
GitLineRange select(int line, [int? end]) => (start: line, end: end ?? line);

void main() {
  setUpAll(mockNativeDragDrop);
  test('pinned line intersections, insertions, deletions, EOF and fallback',
      () {
    String stage(List<GitLineRange> ranges, [String text = working]) =>
        gitSelectedLines(original, text, ranges);
    final first = original.replaceFirst('旧甲', '新甲');
    expect(stage([select(1), select(5)]), first.replaceFirst('旧尾', '新尾'));
    expect(stage([select(3), select(1)]), first);
    expect(
        stage([select(1), select(2)]), first.replaceFirst('旧乙', '中😀e\u0301'));
    expect(stage([select(1, 2), select(2, 3)]),
        original.replaceFirst('旧乙', '中😀e\u0301'));
    expect(stage([select(4)]), original);
    expect(stage([]), original);
    expect(stage([select(3)], original.replaceFirst('旧乙', '插A\n插B\n插C\n旧乙')),
        original.replaceFirst('旧乙', '插B\n旧乙'));
    expect(stage([select(2)], original.replaceFirst('旧乙\n旧丙\n', '')),
        original.replaceFirst('旧乙\n旧丙\n', ''));
    expect(stage([select(2)], original.replaceFirst('旧甲\n旧乙\n旧丙', '短A\n短B')),
        original.replaceFirst('旧甲\n旧乙\n旧丙', '短B'));
    expect(gitSelectedLines('a\nb', 'a\nB', [select(1)]), 'a\nB');
    expect(() => stage([select(2)], 'x\n' * 9000), throwsA(isA<GitError>()));
  });

  test(
      'real index verifies stale inputs before applying unsaved selected lines',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-lines-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile)..seed();
    final git = GitCli(root: repo.root.path);
    final disk = repo.file(name).readAsBytesSync();
    final initial = repo.git(['show', ':$name']);
    final draft = working.replaceFirst('中😀', '未保存😀');
    Future<bool> run(bool Function() current, {String? expected}) =>
        applyGitSelection(git, name, draft, [select(2), select(5)],
            current: current, expectedIndex: expected);
    var reads = 0;
    await expectLater(run(() => ++reads < 2), throwsA(isA<GitError>()));
    await expectLater(
        run(() => true, expected: 'obsolete'), throwsA(isA<GitError>()));
    expect(repo.git(['show', ':$name']), initial);
    expect(await run(() => true, expected: original), isTrue);
    expect(
        repo.git(['show', ':$name']),
        utf8.encode(encoded(original
            .replaceFirst('旧乙', '未保存😀e\u0301')
            .replaceFirst('旧尾', '新尾'))));
    expect(repo.file(name).readAsBytesSync(), disk);
  });

  testWidgets(
      'chord and comparison toolbar use their own live editor selection without saving',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-lines-');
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
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    await until(() => visible('git-w-$name'), 'status');
    await click('git-w-$name', '$name（工作区）');
    final deck = editor()!.deck;
    final field = key('rust-bounded-text-input');
    final draft = working.replaceFirst('中😀', '未保存😀');
    await tester.enterText(field, draft);
    await tester.pumpAndSettle();
    final control = tester.widget<TextField>(field).controller!;
    final offset = draft.indexOf('😀');
    final selection =
        TextSelection(baseOffset: offset + 2, extentOffset: offset);
    control.selection = selection;
    await tester.pump();
    await chord();
    final partial = original.replaceFirst('旧乙', '未保存😀e\u0301');
    String wire(String text) => text.replaceAll('\n', '\r\n');
    await until(
        () => deck.active?.left?.text == wire(partial), 'normal editor chord');
    expect(control.selection, selection);
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(partial)));
    expect(deck.active!.dirty, isTrue);
    await tester.tap(key('git-change-right'));
    await until(() => visible('git-change-stage-selection'), 'compare');
    await tester.pumpAndSettle();
    final right = find.descendant(
        of: key('git-change-modified-editor'),
        matching: find.byType(TextField));
    final modified = tester.widget<TextField>(right).controller!;
    modified.selection = TextSelection.collapsed(offset: draft.indexOf('新尾'));
    await tester.pump();
    await tester.tap(key('git-change-stage-selection'));
    final withTail = partial.replaceFirst('旧尾', '新尾');
    await until(
        () => deck.active?.left?.text == wire(withTail), 'toolbar caret');
    await tester.pumpAndSettle();
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(withTail)));
    await tester.showKeyboard(right);
    modified.selection = TextSelection(
        baseOffset: draft.indexOf('新甲') + 1,
        extentOffset: draft.indexOf('未保存'));
    await tester.pump();
    await chord();
    final end = withTail.replaceFirst('旧甲', '新甲');
    await until(() => deck.active?.left?.text == wire(end), 'compare chord');
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(end)));
    expect(modified.text, draft);
    expect(deck.active!.dirty, isTrue);
    expect(repo.file(name).readAsBytesSync(), disk);
    await tester.tap(key('git-change-close'));
    await tester.pumpAndSettle();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
