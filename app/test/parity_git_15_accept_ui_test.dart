import 'dart:convert';
import 'dart:io';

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

const _accept = 'merge-conflict.accept';
const _prefix = '开始 😀\n';
const _a = '<<<<<<< HEAD\n本地 🍀\n=======\n传入 🍋\n>>>>>>> topic\n';
const _gap = '两个冲突之间\n';
const _b =
    '<<<<<<< main\n甲 👩‍💻\n||||||| base\n祖先\n=======\n乙 🌱\n>>>>>>> topic';
const _source = '$_prefix$_a$_gap$_b';
const _ours = '本地 🍀\n', _theirs = '传入 🍋\n';
const _left = '甲 👩‍💻\n', _right = '乙 🌱\n';
const _remaining = '$_prefix$_ours$_gap$_b';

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
  final fields = find.byType(RustTextInputField);
  final editable =
      find.descendant(of: fields, matching: find.byType(EditableText));
  TextEditingController controller() =>
      tester.widget<EditableText>(editable).controller;
  RustTextInputFieldState input() => tester.state(fields);
  String git(List<String> args, {int exit = 0}) {
    final result = Process.runSync('git', args,
        workingDirectory: file.parent.path, stdoutEncoding: utf8);
    expect(result.exitCode, exit, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  Future<void> wait(bool Function() ready, String reason) async {
    for (var i = 0; !ready() && i < 350; i++) {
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

  Future<void> check(String text, int count, {int views = 1}) async {
    await wait(
        () =>
            fields.evaluate().length == views &&
            commands.context['mergeConflictsCount'] == count &&
            editable.evaluate().length == views &&
            tester
                .widgetList<EditableText>(editable)
                .every((w) => w.controller.text == text),
        '$views views with $count conflicts and text $text');
    expect(editable, findsNWidgets(views));
    for (final field in tester.widgetList<RustTextInputField>(fields)) {
      expect(field.inputWindow.document.resync().content, text);
    }
    expect(file.readAsBytesSync(), disk);
  }

  Future<void> open(WidgetTester owner,
      {bool merge = false,
      bool auto = false,
      String text = _source,
      int blocks = 2}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-accept-ui-');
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
    file = File(p.join(repo.path, 'merge.txt'));
    if (merge) {
      git(['init', '-q', '-b', 'main']);
      git(['config', 'user.name', 'Alice']);
      git(['config', 'user.email', 'alice@example.invalid']);
      git(['config', 'commit.gpgSign', 'false']);
      git(['config', 'core.autocrlf', 'false']);
      git(['config', 'merge.conflictStyle', 'merge']);
      void commit(String side) {
        file.writeAsStringSync('$_prefix$side');
        git(['add', '--', 'merge.txt']);
        git(['commit', '-qm', 'side']);
      }

      commit('base\n');
      git(['checkout', '-qb', 'topic']);
      commit(_theirs);
      git(['checkout', '-q', 'main']);
      commit(_ours);
      git(['merge', '--no-edit', 'topic'], exit: 1);
    } else {
      file.writeAsStringSync('\ufeff$text'.replaceAll('\n', '\r\n'));
    }
    disk = file.readAsBytesSync();
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'merge-conflict.autoNavigateNextConflict.enabled': auto,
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
              {'id': 10, 'path': file.path}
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
    await check(text, blocks);
    input().requestFocus();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a lens edits only the buffer and cannot replay after undo',
      (owner) async {
    const original = '$_prefix$_a';
    await open(owner, merge: true, text: original, blocks: 1);
    final stages = git(['ls-files', '--unmerged', '-z']);
    expect(stages.split('\x00').where((s) => s.isNotEmpty), hasLength(3));
    void unmerged() {
      expect(git(['ls-files', '--stage', '-z']), stages);
      expect(git(['status', '--porcelain', '-z']), 'UU merge.txt\x00');
    }

    unmerged();
    controller().selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    final lens = (await input().codeLensCommands(1))
        .singleWhere((item) => item.command?['command'] == '$_accept.both');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, lens.title!));
    await check('$_prefix$_ours$_theirs', 0);
    expect(
        tester.widget<RustTextInputField>(fields).inputWindow.document.isDirty,
        isTrue);
    unmerged();
    await run('editor.undo');
    await check(original, 1);
    await input().codeLensCommands(1);
    expect(await input().executeCodeLens(lens), isFalse);
    // A queued command can outlive its UI, even when undo restored the same text.
    expect(lens.json['marker'], isNotNull);
    await run('$_accept.both', arguments: lens.json['marker']);
    await check(original, 1);
    unmerged();
  });

  testWidgets(
      'accept.selection follows the active end and rejects the splitter and ancestor',
      (owner) async {
    await open(owner, auto: true);
    Future<void> accept(int extent, {int? anchor}) async {
      controller().selection =
          TextSelection(baseOffset: anchor ?? extent, extentOffset: extent);
      await tester.pump();
      await run('$_accept.selection');
    }

    final split = _source.indexOf('=======');
    for (final offset in [split, split + 7, _source.indexOf('祖先')]) {
      await accept(offset);
      await check(_source, 2);
      expect(
          tester
              .widget<RustTextInputField>(fields)
              .inputWindow
              .document
              .isDirty,
          isFalse);
    }
    final left = _source.indexOf('🍀') + '🍀'.length;
    final right = _source.indexOf('🍋') + '🍋'.length;
    await accept(left, anchor: right);
    await check(_remaining, 1);
    expect(
        controller().selection.extentOffset, lessThan(_remaining.indexOf(_b)));
    await run('editor.undo');
    await check(_source, 2);
    await accept(right, anchor: left);
    await check('$_prefix$_theirs$_gap$_b', 1);
  });

  testWidgets(
      'single accepts navigate and undo independently across split editors',
      (owner) async {
    await open(owner, auto: true);
    await run('workbench.action.splitEditorRight');
    await check(_source, 2, views: 2);
    await run('merge-conflict.next');
    await run('$_accept.current');
    await check(_remaining, 1, views: 2);
    await wait(
        () => tester.widgetList<EditableText>(editable).any((w) =>
            w.focusNode.hasFocus &&
            w.controller.selection ==
                TextSelection.collapsed(offset: _remaining.indexOf(_b))),
        'automatic navigation to the second block');
    const resolved = '$_prefix$_ours$_gap$_right';
    await run('$_accept.incoming');
    await check(resolved, 0, views: 2);
    await run('editor.undo');
    await check(_remaining, 1, views: 2);
    await run('editor.undo');
    await check(_source, 2, views: 2);
    await run('editor.redo');
    await check(_remaining, 1, views: 2);
    await run('editor.redo');
    await check(resolved, 0, views: 2);
  });

  testWidgets(
      'whole-file choices apply once, retaining blank lines only for both',
      (owner) async {
    const blank = '<<<<<<< HEAD\n\n=======\n>>>>>>> topic';
    const original = '$_source\n$blank';
    await open(owner, text: original, blocks: 3);
    await run('merge-conflict.next');
    await run('$_accept.current');
    await check('$_remaining\n$blank', 2);
    expect(
        controller().selection.extentOffset, lessThan(_remaining.indexOf(_b)));
    await run('editor.undo');
    await check(original, 3);
    for (final (side, result) in [
      ('current', '$_prefix$_ours$_gap$_left'),
      ('incoming', '$_prefix$_theirs$_gap$_right'),
      ('both', '$_prefix$_ours$_theirs$_gap$_left$_right\n'),
    ]) {
      await run('$_accept.all-$side');
      await check(result, 0);
      await run('editor.undo');
      await check(original, 3);
    }
  });
}
