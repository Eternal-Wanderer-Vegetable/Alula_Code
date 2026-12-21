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
    put(working);
    git(['add', name]);
    put(working.replaceFirst('间隔', '后续编辑'));
  }
}

const original = '索引\n旧甲\n旧乙\n旧丙\n间隔\n旧尾\n锚点\n';
const working = '索引\n新甲\n中😀e\u0301\n新丙\n间隔\n新尾\n锚点\n';
const name = '中文 😀.txt';
String encoded(String value) => '\uFEFF${value.replaceAll('\n', '\r\n')}';
GitLineRange select(int line, [int? end]) => (start: line, end: end ?? line);

void main() {
  setUpAll(mockNativeDragDrop);
  test('selected index intervals invert only intersecting changes', () {
    String undo(String head, String index, List<GitLineRange> ranges) =>
        gitSelectedLines(head, index, ranges, reverse: true);
    expect(
        undo(original, working, [select(2, 5)]),
        working
            .replaceFirst('中😀e\u0301\n新丙', '旧乙\n旧丙')
            .replaceFirst('新尾', '旧尾'));
    expect(undo(original, working, [select(3), select(1)]),
        working.replaceFirst('新甲', '旧甲'));
    expect(undo('首\n中\n末', '新\n中\n尾', [select(0), select(2)]), '首\n中\n末');
    expect(undo('首\n中\n末', '首\n末', [select(1)]), '首\n中\n末');
    expect(undo('首\n中\n末', '中\n末', [select(0)]), '首\n中\n末');
    expect(undo('首\n中\n末', '首\n中', [select(1)]), '首\n中\n末');
    expect(undo('a\nz', 'a\nb\nc\nz', [select(2)]), 'a\nb\nz');
    expect(undo('a\n', 'a\nb\n', [select(1)]), 'a\n');
    expect(undo('a\nb\nc', 'x\ny', [select(1)]), 'x\na\nb\nc');
    expect(undo(original, working, [select(4)]), working);
  });

  test(
      'real cached reverse patch preserves HEAD and new edits, rejects outdated and binary views',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-unlines-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Fixture(profile)..seed();
    final git = GitCli(root: repo.root.path);
    final head = (await git.readStatus()).head!;
    Future<GitChangePreview> preview({bool staged = true}) async {
      final entry = (await git.readStatus()).entries.single;
      return GitChangePreview.open(git, entry,
          staged: staged, head: head, similarityThreshold: 50);
    }

    Future<String?> run(GitChangePreview view,
            {String? revision, bool live = true}) =>
        applyGitUnstageSelection(git, view, [select(2), select(5)],
            head: revision ?? head,
            similarityThreshold: 50,
            current: () => live);
    final index = await preview();
    final start = repo.git(['show', ':$name']);
    final disk = repo.file(name).readAsBytesSync();
    final committed = repo.git(['show', 'HEAD:$name']);
    await expectLater(
        run(await preview(staged: false)), throwsA(isA<GitError>()));
    await expectLater(run(index, live: false), throwsA(isA<GitError>()));
    await expectLater(run(index, revision: '0' * 40), throwsA(isA<GitError>()));
    expect(repo.git(['show', ':$name']), start);
    final expected =
        working.replaceFirst('中😀e\u0301', '旧乙').replaceFirst('新尾', '旧尾');
    expect(await run(index), expected);
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(expected)));
    expect(repo.git(['show', 'HEAD:$name']), committed);
    expect(repo.file(name).readAsBytesSync(), disk);
    final old = await preview();
    repo.git(['add', name]);
    await expectLater(run(old), throwsA(isA<GitError>()));
    expect(repo.git(['show', ':$name']), disk);
    repo.file(name).writeAsBytesSync([0, 1, 2]);
    repo.git(['add', name]);
    final binary = await preview();
    expect(binary.binary, isTrue);
    await expectLater(run(binary), throwsA(isA<GitError>()));
    expect(repo.git(['show', ':$name']), [0, 1, 2]);
  });

  testWidgets(
      'only the staged right editor owns unstage selection and keeps focus',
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

    const command = 'git.unstageSelectedRanges';
    await until(() => visible('git-s-$name'), 'status');
    final start = repo.git(['show', ':$name']);
    await click('git-s-$name', '$name（暂存区）');
    final deck = editor()!.deck;
    await tester.tap(key('git-change-left'));
    await tester.pumpAndSettle();
    expect(commands.isEnabled(command), isFalse);
    await commands.execute(command);
    expect(repo.git(['show', ':$name']), start);
    await tester.tap(find.text('关闭').last);
    await tester.pumpAndSettle();
    await tester.tap(key('git-change-right'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(key('git-index-selection'));
    expect(field.readOnly, isTrue);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(commands.isEnabled(command), isTrue);
    final control = field.controller!;
    expect(control.text, working);
    final offset = working.indexOf('😀');
    final sel = TextSelection(baseOffset: offset + 2, extentOffset: offset);
    control.selection = sel;
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final partial = working.replaceFirst('中😀e\u0301', '旧乙');
    await until(() => control.text == partial, 'index shortcut');
    expect(control.selection, sel);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(deck.active!.right.text, partial.replaceAll('\n', '\r\n'));
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(partial)));
    control.selection = TextSelection.collapsed(offset: partial.indexOf('新尾'));
    await tester.pump();
    await tester.tap(key('git-unstage-selection'));
    final after = partial.replaceFirst('新尾', '旧尾');
    await until(() => control.text == after, 'index action');
    expect(repo.git(['show', ':$name']), utf8.encode(encoded(after)));
    expect(repo.file(name).readAsBytesSync(), disk);
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.tap(find.text('关闭').last);
    await tester.pumpAndSettle();
    expect(commands.isEnabled(command), isFalse);
  });
}
