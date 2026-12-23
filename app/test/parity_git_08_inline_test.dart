import 'dart:io';

import 'dart:convert';
import 'package:alula_app/git/git_blame.dart';
import 'package:alula_app/git/git_blame_inline.dart';
import 'package:alula_app/editor/editor_line_ends.dart';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

String text(String version) => '👩‍💻 e\u0301\r\n$version\r\n';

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

  void put(String fileName, String version) =>
      file(fileName).writeAsStringSync('\uFEFF${text(version)}');

  void seed() {
    put('same.txt', 'HEAD');

    put('clean.txt', 'base');
    put('neighbor.txt', 'base');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    git(['checkout', '-qb', 'topic']);
    put('same.txt', 'topic');
    git(['commit', '-qam', 'topic']);
    git(['checkout', '-q', 'main']);
    put('same.txt', 'index');
    git(['add', 'same.txt']);
    put('same.txt', 'disk');
    put('neighbor.txt', 'changed');
  }
}

String normalized(String value) => text(value).replaceAll('\r\n', '\n');

void main() {
  setUpAll(mockNativeDragDrop);
  test(
      'inline templates substitute seven tokens, leave unknowns and respect subject boundaries',
      () {
    final id = 'b' * 40;
    GitBlameLine line(String summary) => parseGitBlame((
          head: 'a',
          index: 'a',
          incremental:
              '$id 1 1 1\nauthor Alice\nauthor-mail <a@b>\nauthor-time 1767323045\nsummary $summary\nfilename a\n'
        )).lines.single;
    final date = DateTime.fromMillisecondsSinceEpoch(1767323045000);
    final label = formatGitBlame(
        line('fix :sparkles:'),
        r'${hash} ${hashShort} ${authorName} ${authorEmail} ${authorDate} ${authorDateAgo} ${subject} ${other}',
        10,
        now: date.add(const Duration(days: 61)));
    expect(label,
        '$id ${id.substring(0, 10)} Alice a@b ${date.toString().split('.').first} 2 个月前 fix ✨ \${other}');
    expect(formatGitBlame(line('a' * 49 + '👩‍💻xyz'), r'${subject}', 7),
        'a' * 49 + '…');
    expect(formatGitBlame(line('first'), defaultBlameTemplate, 7, now: date),
        'first, Alice (刚刚)');
    expect(formatGitBlame(GitBlameLine.working, 'x', 7), '尚未提交');
    expect(formatGitBlame(GitBlameLine.index, 'x', 7), '尚未提交（已暂存）');
    expect(formatGitBlame(line('first'), r'${hash}' * 1000, 7).length,
        lessThanOrEqualTo(2049));
  });

  testWidgets(
      'inline blame belongs only to the active view and never changes text or undo',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-inline-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Fixture(profile)..seed();
    repo.put('new.txt', 'untracked');
    final sameFile = repo.file('same.txt');
    final initialBytes = sameFile.readAsBytesSync();
    final index = repo.git(['ls-files', '--stage', '-z']);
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
              {'id': 11, 'path': repo.file('clean.txt').path},
              {'id': 12, 'path': repo.file('neighbor.txt').path},
              {'id': 10, 'path': sameFile.path}
            ]
          }
        ]
      });
    tester.view.physicalSize = const Size(2100, 1250);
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
      'git.untrackedChanges': 'separate',
      'git.autorefresh': false,
      'git.blame.editorDecoration.template': r'${authorName} | ${subject}',
      'workbench.colorCustomizations': {
        'git.blame.editorDecorationForeground': '#ff66aa'
      },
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
    Future<void> until(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('timeout $label');
    }

    await until(() => visible('git-s-same.txt'), 'SCM');
    final fields = key('rust-bounded-text-input');
    final doc = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;

    TextField field(Finder f) => tester.widget<TextField>(f);
    final controller = field(fields.first).controller!;
    final version = doc.version;
    field(fields.first).focusNode!.requestFocus();
    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pumpAndSettle();
    controller.selection =
        TextSelection.collapsed(offset: controller.text.indexOf('\n'));
    await tester.pumpAndSettle();
    final before = controller.value;
    const toggle = 'git.blame.toggleEditorDecoration';
    final marks = find.byType(EditorLineEnds);
    expect(marks, findsNothing);
    await commands.execute(toggle);
    await until(() => visible('editor-line-end-1'), 'first');
    expect(controller.value, before);
    expect(doc.version, version);
    final label = key('editor-line-end-1');
    expect(tester.widget<Text>(label).style!.color, const Color(0xffff66aa));
    expect(tester.widget<Text>(label).data, 'Fixture | base');
    final editable = tester.state<EditableTextState>(
        find.descendant(of: fields.first, matching: find.byType(EditableText)));
    final render = editable.renderEditable;
    final pos = render.localToGlobal(
        render.getLocalRectForCaret(controller.selection.extent).topLeft);
    expect(tester.getTopLeft(label).dx - pos.dx, closeTo(50, 1.5));
    await tester.tapAt(tester.getCenter(label));
    await tester.pumpAndSettle();
    expect(controller.selection.extentOffset, before.selection.extentOffset);
    expect(doc.version, version);
    await commands.execute('editor.addCursorBelow');
    await tester.pumpAndSettle();
    expect(tester.widget<EditorLineEnds>(marks).marks.map((m) => m.line),
        unorderedEquals([1, 2]));
    expect(tester.widget<Text>(key('editor-line-end-2')).data, '尚未提交');
    await commands.execute('editor.cursorUndo');
    await tester.pumpAndSettle();
    controller.selection = const TextSelection.collapsed(offset: 1);
    await tester.pumpAndSettle();
    await commands.execute('workbench.action.splitEditorRight');
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(2));
    field(fields.last).controller!.selection =
        const TextSelection.collapsed(offset: 1);
    await until(() => marks.evaluate().length == 1, 'one active split');
    expect(tester.getTopLeft(marks).dx,
        greaterThan(tester.getTopLeft(fields.last).dx - 2));
    await commands.execute('workbench.action.focusFirstEditorGroup');
    await tester.pumpAndSettle();
    await until(
        () =>
            marks.evaluate().length == 1 &&
            tester.getTopLeft(marks).dx < tester.getTopLeft(fields.last).dx,
        'left');
    expect(doc.version, version);
    expect(doc.isDirty, isFalse);
    await tester.enterText(fields.first, 'inserted\n${normalized('disk')}');
    await tester.pump(const Duration(milliseconds: 200));
    field(fields.first).controller!.selection =
        const TextSelection.collapsed(offset: 2);
    await until(() => find.text('尚未提交').evaluate().isNotEmpty, 'working');
    final edited = field(fields.first).controller!.value;
    await commands.execute(toggle);
    await tester.pumpAndSettle();
    expect(marks, findsNothing);
    expect(field(fields.first).controller!.value, edited);
    await commands.execute('editor.undo');
    await tester.pumpAndSettle();
    expect(doc.resync().content, normalized('disk'));
    expect(doc.isDirty, isFalse);
    expect(sameFile.readAsBytesSync(), initialBytes);
    expect(repo.git(['ls-files', '--stage', '-z']), index);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
