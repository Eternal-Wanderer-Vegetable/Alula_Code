import 'dart:convert';
import 'dart:io';

import 'dart:async';
import 'package:alula_app/editor/editor_rendering.dart';
import 'package:alula_app/editor/editor_quick_diff.dart';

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

const original = '索引\n旧甲\n旧乙\n旧丙\n间隔\n旧尾\n锚点\n';
const working = '索引\n新甲\n中😀e\u0301\n新丙\n间隔\n新尾\n锚点\n';
const name = '中文 😀.txt';
String encoded(String value) => '\uFEFF${value.replaceAll('\n', '\r\n')}';
void main() {
  setUpAll(mockNativeDragDrop);
  test(
      'one-based markers, touching secondary sources, whitespace, budgets and empty boundaries',
      () {
    Map<int, QuickDiffLine> diff(String index, String text,
            {String? head, bool trim = false}) =>
        computeGitQuickDiff((
          base: (index: index, head: head),
          text: text,
          ignoreTrimWhitespace: trim
        ));
    const added = (kind: QuickDiffKind.added, secondary: false);
    const deleted = (kind: QuickDiffKind.deleted, secondary: false);
    const modified = (kind: QuickDiffKind.modified, secondary: false);
    const staged = (kind: QuickDiffKind.modified, secondary: true);
    expect(diff('a\nb\nc', 'a\nx\nb\nc'), {2: added});
    expect(diff('a\nb\nc', 'b\nc'), {1: deleted});
    expect(diff('a\nb\nc', 'a\nb'), {2: deleted});
    expect(diff('a', ''), {1: modified});
    expect(diff('', 'b'), {1: modified});
    expect(diff('', ''), isEmpty);
    expect(diff('a\nb', 'a\n b '), {2: modified});
    expect(diff('a\nb', 'a\n b ', trim: true), isEmpty);
    expect(diff('a\nB\nc\nd', 'a\nB\nc\nD', head: 'a\nb\nc\nd'),
        {2: staged, 4: modified});
    expect(diff('a\nB\nc\nd', 'a\nB\nC\nd', head: 'a\nb\nc\nd'), {3: modified});
    expect(diff('a\nB\nc\nd', 'a\nB\nC\nd', head: 'a\nB\nc\nd'), {3: modified});
    expect(diff('x\n' * 9000, 'y'), isEmpty);
  });

  testWidgets('source switches retire old reads and edits coalesce on one base',
      (tester) async {
    final slow = Completer<GitQuickDiffBase?>();
    var calls = 0, cancels = 0;
    Future<void> build(String? root, int version, String text) async {
      await tester.pumpWidget(GitQuickDiffHost(
        source: root == null
            ? null
            : (root: root, path: 'main.txt', snapshot: root, head: null),
        version: version,
        readText: () => text,
        readBase: (key, bind) async {
          calls++;
          bind(() => cancels++);
          if (key.root == 'first') return slow.future;
          return (index: 'a\nb', head: null);
        },
        ignoreTrimWhitespace: false,
        style: (
          width: 3,
          hover: false,
          modifiedPattern: true,
          addedPattern: false,
          color: (_) => Colors.green
        ),
        child: const SizedBox(),
      ));
    }

    EditorQuickDiff? current() =>
        tester.widget<QuickDiffScope>(find.byType(QuickDiffScope)).value;
    Future<void> tick() => tester.pump(const Duration(milliseconds: 250));
    Future<void> until(int line) async {
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
        if (current()?.lines.keys.singleOrNull == line) return;
      }
      fail('missing line $line');
    }

    await build('first', 1, 'x\nb');
    await tick();
    expect(calls, 1);
    await build('second', 1, 'a\nc');
    await tick();
    expect(cancels, 1);
    slow.complete((index: 'a\nb', head: null));
    await tester.pump();
    expect(current(), isNull);
    await until(2);
    await build('second', 2, 'a\nd');
    await build('second', 3, 'x\nb');
    await tick();
    await until(1);
    expect(calls, 2);
    await build(null, 4, 'x');
    expect(current(), isNull);
    await tick();
    expect(calls, 2);
  });
  testWidgets(
      'split views refresh their shared Git markers after input undo and staging',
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

    List<EditorGutterPainter> gutters() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<EditorGutterPainter>()
        .toList();
    List<Map<int, QuickDiffLine>> maps() => gutters()
        .map((p) => p.quickDiff?.lines ?? <int, QuickDiffLine>{})
        .toList();
    await until(
        () => maps().length == 1 && maps().first.containsKey(6), 'initial');
    expect(maps().single[1], isNull); // adjacent to the primary hunk
    expect(maps().single[6]?.secondary, isFalse);
    expect(gutters().single.quickDiff!.style.width, 5);
    await commands.execute('workbench.action.splitEditorRight');
    await until(
        () => maps().length == 2 && maps().every((e) => e.containsKey(6)),
        'split');
    final field = find.byKey(const ValueKey('rust-bounded-text-input')).last;
    await tester.enterText(field, working.replaceFirst('间隔', '未保存'));
    await until(() => maps().every((e) => e.containsKey(5)), 'shared input');
    await commands.execute('editor.undo');
    await until(
        () => maps().every((e) => e.containsKey(6) && !e.containsKey(5)),
        'shared undo');
    expect(repo.file(name).readAsBytesSync(), disk);
    repo.git(['add', name]);
    unawaited(commands.execute('git.refresh'));
    await until(() => maps().every((e) => e[6]?.secondary == true), 'stage');
    expect(maps().every((e) => e.values.every((m) => m.secondary)), isTrue);
  });
}
