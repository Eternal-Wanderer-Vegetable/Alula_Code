import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/editor_code_lens.dart';
import 'package:alula_app/editor/merge_conflict_diff_view.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const _compare = 'merge-conflict.compare';
const _prefix = '开头 😀\n', _suffix = '末尾 🧩\n';
const _ours1 = '本地 1\n本地 2\n', _theirs1 = '传入 1\n';
const _ours2 = '当前侧 👩‍💻\n', _theirs2 = '传入侧 🍀\n下一行\n';
const _first = '<<<<<<< HEAD\n$_ours1=======\n$_theirs1>>>>>>> topic\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    mockNativeDragDrop();
    final font = FontLoader('AlulaEditorLineGap')
      ..addFont(rootBundle.load('assets/editor/line_gap.ttf'));
    await font.load();
  });
  late WidgetTester tester;
  late CommandService commands;
  late File file;
  late List<int> disk;
  late String source, current, incoming;
  late int headerLine, incomingLine;
  final fields = find.byType(RustTextInputField);
  final editable =
      find.descendant(of: fields, matching: find.byType(EditableText));
  EditableText editor() => tester.widget(editable);
  RustTextInputFieldState input() => tester.state(fields);
  Finder key(String id) => find.byKey(ValueKey(id));

  String git(List<String> args, {int exit = 0}) {
    final result = Process.runSync('git', args,
        workingDirectory: file.parent.path, stdoutEncoding: utf8);
    expect(result.exitCode, exit, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  Future<void> wait(bool Function() ready, String reason) async {
    for (var i = 0; !ready() && i < 400; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue, reason: reason);
  }

  Future<void> run(String id, {Object? arguments}) async {
    CommandExecutionStatus? status;
    final action = commands
        .execute(id, arguments: arguments)
        .then((value) => status = value);
    await wait(() => status != null, id);
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump();
  }

  Future<void> open(WidgetTester owner,
      {String? position, bool merge = false}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-conflict-diff-');
    final profile = Directory(scratch.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    final repo = Directory(path('repo'))..createSync();
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(scratch, tester: tester);
    });

    final gap = List.generate(merge ? 90 : 2, (i) => '间隔 $i\n').join();
    final tail = List.generate(merge ? 50 : 0, (i) => '正文 $i\n').join();
    final ancestor = merge ? '' : '||||||| base\n共同祖先\n';
    final second =
        '<<<<<<< HEAD\n$_ours2$ancestor=======\n$_theirs2>>>>>>> topic\n';
    source = '$_prefix$_first$gap$second$tail$_suffix';
    current = '$_prefix$_ours1$gap$_ours2$tail$_suffix';
    incoming = '$_prefix$_theirs1$gap$_theirs2$tail$_suffix';
    // The first conflict has two current lines but only one incoming line.
    headerLine = '\n'.allMatches('$_prefix$_first$gap').length;
    incomingLine = '\n'.allMatches('$_prefix$_theirs1$gap').length;

    file = File(p.join(repo.path, merge ? 'merge.txt' : '导航 😀.txt'));
    final other = File(p.join(repo.path, 'other.txt'));
    if (merge) {
      git(['init', '-q', '-b', 'main']);
      git(['config', 'user.name', 'Alice']);
      git(['config', 'user.email', 'alice@example.invalid']);
      git(['config', 'commit.gpgSign', 'false']);
      git(['config', 'core.autocrlf', 'false']);
      git(['config', 'merge.conflictStyle', 'merge']);
      void commit(String text) {
        file.writeAsStringSync(text);
        git(['add', '--', 'merge.txt']);
        git(['commit', '-qm', 'fixture']);
      }

      commit([_prefix, 'base 1\n', gap, 'base 2\n', tail, _suffix].join());
      git(['checkout', '-qb', 'topic']);
      commit(incoming);
      git(['checkout', '-q', 'main']);
      commit(current);
      git(['merge', '--no-edit', 'topic'], exit: 1);
      expect(file.readAsStringSync(), source);
    } else {
      file.writeAsStringSync('\ufeff$source'.replaceAll('\n', '\r\n'));
      other.writeAsStringSync(source.replaceFirst(_prefix, '另一个文件\n'));
    }
    disk = file.readAsBytesSync();
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      if (position != null) 'merge-conflict.diffViewPosition': position,
    }));
    final session = SessionStore(path: path('session.json'))
      ..save({
        'v': 1,
        'workspace': repo.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': file.path},
              if (!merge) {'id': 11, 'path': other.path},
            ]
          },
        ],
      });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: repo.path,
      autoLsp: false,
      notifications: NotificationCenter()..setDoNotDisturb(true),
      sessionStore: session,
      layoutStore: LayoutStore(path: path('layout.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (value) => commands = value,
    )));
    await wait(
        () =>
            fields.evaluate().length == 1 &&
            commands.context['mergeConflictsCount'] == 2,
        'two source conflicts');
    input().requestFocus();
    await tester.pump(const Duration(milliseconds: 300));
    expect(editor().controller.text, source);
  }

  Future<EditorCodeLens> compareLens() async {
    final lens = (await input().codeLensCommands(headerLine))
        .singleWhere((item) => item.command?['command'] == _compare);
    expect(lens.json['marker'], isNotNull);
    await tester.pump();
    return lens;
  }

  Future<void> tapLens(EditorCodeLens lens) async {
    final second = find.descendant(
        of: key('editor-code-lens-line-$headerLine'),
        matching: find.widgetWithText(TextButton, lens.title!));
    await wait(() => second.hitTestable().evaluate().isNotEmpty,
        'second compare lens');
    await tester.tap(second);
    await tester.pump();
  }

  final view = find.byType(MergeConflictDiffView);
  MergeConflictDiffView preview() => tester.widget(view);

  Future<void> snapshot(String position,
      {bool stale = false, String? left}) async {
    await wait(
        () =>
            view.evaluate().length == 1 &&
            preview().isStale == stale &&
            (stale || commands.context['editorReadonly'] == true),
        'comparison in $position, stale=$stale');
    if (!stale) {
      expect(commands.context['editorReadonly'], isTrue);
      expect(commands.context['editorInputActive'], isTrue);
      expect(commands.isEnabled('merge-conflict.accept.current'), isFalse);
    }
    final shown = preview();
    expect(shown.title,
        '${p.basename(file.path)}: Current Changes ↔ Incoming Changes');
    expect(shown.diff.originalText, left ?? current);
    expect(shown.diff.modifiedText, incoming);
    expect(shown.selectedLine, incomingLine);
    expect(key('merge-conflict.diff.stale'),
        stale ? findsOneWidget : findsNothing);
    final inputs =
        find.descendant(of: view, matching: find.byType(EditableText));
    expect(
        tester.widgetList<EditableText>(inputs).where((item) => !item.readOnly),
        isEmpty);
    if (position == 'Current') {
      expect(shown.region, 'editor');
    } else {
      expect(shown.region, isNot('editor'));
      final original = tester.getRect(fields);
      final compare = tester.getRect(view);
      if (position == 'Beside') {
        expect(compare.left, greaterThanOrEqualTo(original.right - 1));
      } else {
        expect(compare.top, greaterThanOrEqualTo(original.bottom - 1));
      }
    }
    expect(file.readAsBytesSync(), disk);
  }

  Future<void> close(String expected,
      {bool escape = false, bool command = false}) async {
    if (escape) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    } else if (command) {
      await run('workbench.action.closeActiveEditor');
    } else {
      await tester.tap(key('merge-conflict.diff.close'));
    }
    await tester.pump();
    await wait(
        () =>
            view.evaluate().isEmpty &&
            editable.evaluate().length == 1 &&
            editor().focusNode.hasFocus,
        'focus returns to the source editor');
    expect(editor().controller.text, expected);
    expect(commands.context['editorReadonly'], isFalse);
    expect(
        tester
            .widget<RustTextInputField>(fields)
            .inputWindow
            .document
            .resync()
            .content,
        expected);
    expect(file.readAsBytesSync(), disk);
  }

  testWidgets(
      'Current reveals the second Git conflict without writing either side',
      (owner) async {
    await open(owner, merge: true);
    final stages = git(['ls-files', '--unmerged', '-z']);
    expect(stages.split('\x00').where((s) => s.isNotEmpty), hasLength(3));
    final document =
        tester.widget<RustTextInputField>(fields).inputWindow.document;
    await run('merge-conflict.previous');
    final origin = editor().controller.selection;
    expect(origin.extentOffset, source.lastIndexOf('<<<<<<< HEAD'));
    await run(_compare);
    await snapshot('Current');
    final rows = key('merge-conflict.diff.rows');
    final selected = key('merge-conflict.diff.selected');
    await wait(
        () =>
            selected.evaluate().length == 1 &&
            (tester.getCenter(selected).dy - tester.getCenter(rows).dy).abs() <
                tester.getSize(selected).height,
        'comparison centers the selected change');
    expect(
        find.descendant(
            of: selected,
            matching: find.textContaining('传入侧', findRichText: true)),
        findsOneWidget);
    await close(source, escape: true);
    expect(editor().controller.selection, origin);
    expect(tester.widget<RustTextInputField>(fields).inputWindow.document,
        same(document));
    expect(document.isDirty, isFalse);
    expect(git(['ls-files', '--stage', '-z']), stages);
    expect(git(['status', '--porcelain', '-z']), 'UU merge.txt\x00');
  });

  testWidgets('Beside pins the second lens snapshot while the source changes',
      (owner) async {
    await open(owner, position: 'Beside');
    editor().controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    final lens = await compareLens();
    await tapLens(lens);
    await snapshot('Beside');
    const replacement = '未保存 📝\n';
    final draft = source.replaceFirst(_ours2, replacement);
    input().requestFocus();
    await tester.pump();
    await tester.showKeyboard(editable);
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.indexOf('未保存'))));
    await tester.pump();
    await snapshot('Beside', stale: true);
    await close(draft);
    expect(
        tester.widget<RustTextInputField>(fields).inputWindow.document.isDirty,
        isTrue);
    await run(_compare, arguments: lens.json['marker']);
    expect(view, findsNothing);
    editor().controller.selection =
        TextSelection.collapsed(offset: draft.indexOf('未保存'));
    await tester.pump();
    await run(_compare);
    await snapshot('Beside', left: current.replaceFirst(_ours2, replacement));
    await close(draft, command: true);
  });

  testWidgets(
      'Below retains the original comparison after accepting the source block',
      (owner) async {
    await open(owner, position: 'Below');
    await tapLens(await compareLens());
    await snapshot('Below');
    input().requestFocus();
    await tester.pump();
    editor().controller.selection =
        TextSelection.collapsed(offset: source.indexOf(_ours2));
    await tester.pump();
    await run('merge-conflict.accept.incoming');
    final resolved = source.replaceRange(
        source.lastIndexOf('<<<<<<< HEAD'), source.indexOf(_suffix), _theirs2);
    await snapshot('Below', stale: true);
    await close(resolved);
    expect(commands.context['mergeConflictsCount'], 1);
  });

  testWidgets(
      'a queued lens cannot compare a different document at the same cursor',
      (owner) async {
    await open(owner);
    final lens = await compareLens();
    await tester.tap(key('editor-tab-label-editor-11'));
    await wait(
        () =>
            editable.evaluate().length == 1 &&
            editor().controller.text.startsWith('另一个文件'),
        'switch source');
    input().requestFocus();
    await tester.pump();
    final other = editor().controller.text;
    editor().controller.selection =
        TextSelection.collapsed(offset: other.indexOf(_ours2));
    await tester.pump();
    expect(await input().executeCodeLens(lens), isFalse);
    await run(_compare, arguments: lens.json['marker']);
    expect(view, findsNothing);
    expect(editor().controller.text, other);
    expect(
        File(p.join(file.parent.path, 'other.txt')).readAsStringSync(), other);
    expect(file.readAsBytesSync(), disk);
  });
}
