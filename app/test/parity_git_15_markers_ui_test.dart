import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/editor_code_lens.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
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

const _next = 'merge-conflict.next';
const _previous = 'merge-conflict.previous';
const _first = '<<<<<<< HEAD\n本地 🍀\n=======\n传入 🍋\n>>>>>>> topic\n';
const _second =
    '<<<<<<< main\n本地 👩‍💻\n||||||| base\n祖先\n=======\n传入\n>>>>>>> topic';
const _source = '开始 😀\n$_first— 分隔 —\n$_second';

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
  late File plain, conflict, settings;
  final input = find.byType(RustTextInputField);
  final editable =
      find.descendant(of: input, matching: find.byType(EditableText));
  RustTextInputField field() => tester.widget(input);
  RustTextInputFieldState state() => tester.state(input);
  TextEditingController controller() =>
      tester.widget<EditableText>(editable).controller;
  Object? count() => commands.context['mergeConflictsCount'];
  bool decorated() => field().rangeDecorations.any((range) => range.wholeLine);
  Finder key(String name) => find.byKey(ValueKey(name));
  String git(List<String> args, {int exit = 0}) {
    final result = Process.runSync('git', args,
        workingDirectory: plain.parent.path, stdoutEncoding: utf8);
    expect(result.exitCode, exit, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  Future<void> wait(bool Function() done, String reason) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue, reason: reason);
  }

  Future<void> at(int offset) async {
    await tester.pump();
    await wait(
        () =>
            controller().selection.isCollapsed &&
            controller().selection.extentOffset == offset,
        'caret at UTF-16 offset $offset');
  }

  Future<void> navigate(String command, int offset) async {
    final action = commands.execute(command);
    await at(offset);
    expect(await action, CommandExecutionStatus.executed);
  }

  void configure([Map<String, bool> overrides = const {}]) {
    settings.writeAsStringSync(
        jsonEncode({
          'security.workspace.trust.enabled': false,
          'files.autoSave': 'off',
          'git.autorefresh': false,
          ...overrides,
        }),
        flush: true);
  }

  Future<void> open(WidgetTester owner, {bool merge = false}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-marker-ui-');
    final profile = Directory(scratch.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    final repo = Directory(path('workspace'))..createSync();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(scratch, tester: tester);
    });
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    plain = File(p.join(repo.path, '导航 😀.txt'))
      ..writeAsStringSync('\ufeff$_source'.replaceAll('\n', '\r\n'));
    if (merge) {
      git(['init', '-q', '-b', 'main']);
      git(['config', 'user.name', 'Alice']);
      git(['config', 'user.email', 'alice@example.invalid']);
      git(['config', 'commit.gpgSign', 'false']);
      git(['config', 'core.autocrlf', 'false']);
      git(['config', 'merge.conflictStyle', 'merge']);
      conflict = File(p.join(repo.path, 'merge.txt'));
      void commit(String text) {
        conflict.writeAsStringSync('Git 😀\n$text\nend\n');
        git(['add', '.']);
        git(['commit', '-qm', text]);
      }

      commit('base');
      git(['checkout', '-qb', 'topic']);
      commit('theirs');
      git(['checkout', '-q', 'main']);
      commit('ours');
      git(['merge', '--no-edit', 'topic'], exit: 1);
    }
    settings = File(path('settings.json'));
    configure();
    File(path('keys.json')).writeAsStringSync(jsonEncode([
      {'key': 'f9', 'command': _next, 'when': 'editorTextFocus'},
    ]));
    final session = SessionStore(path: path('session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': repo.path,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': plain.path},
              if (merge) {'id': 11, 'path': conflict.path},
            ],
          },
        ],
      });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: repo.path,
            autoLsp: false,
            sessionStore: session,
            layoutStore: LayoutStore(path: path('layout.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (value) => commands = value)));
    await wait(() => input.evaluate().isNotEmpty && count() == 2,
        'two marker blocks in an ordinary file');
    state().requestFocus();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller().text, _source);
  }

  testWidgets(
      'navigation wraps, skips the current block and leaves Git unmerged',
      (owner) async {
    await open(owner, merge: true);
    final bytes = plain.readAsBytesSync(), merged = conflict.readAsBytesSync();
    final index = git(['ls-files', '--stage', '-z']);
    final stages = git(['ls-files', '--unmerged', '-z']);
    expect(stages.split('\x00').where((s) => s.isNotEmpty), hasLength(3));
    expect(git(['status', '--porcelain', '-z']), 'UU merge.txt\x00');
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    ]) {
      final defaults = KeybindingSet.load(platform: platform);
      expect(defaults.shortcutFor(_next), isNull);
      expect(defaults.shortcutFor(_previous), isNull);
    }
    final first = _source.indexOf(_first), second = _source.indexOf(_second);
    expect(key(_next), findsOneWidget);
    expect(key(_previous), findsOneWidget);
    controller().selection =
        const TextSelection(baseOffset: 0, extentOffset: 1);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await at(first);
    await tester.tap(key(_previous));
    await at(second);
    await tester.tap(key(_next));
    await at(first);
    await navigate(_next, second);
    controller().selection =
        TextSelection.collapsed(offset: _source.indexOf('祖先'));
    await tester.pump();
    await navigate(_previous, first);
    expect(field().inputWindow.document.isDirty, isFalse);

    await tester.tap(key('editor-tab-label-editor-11'));
    await wait(() => count() == 1 && controller().text.contains('theirs'),
        'switch to Git unmerged document');
    await navigate(_next, controller().text.indexOf('<<<<<<< HEAD'));
    expect(field().inputWindow.document.isDirty, isFalse);
    await tester.tap(key('editor-tab-label-editor-10'));
    await wait(() => count() == 2 && controller().text == _source,
        'restore ordinary marker document');
    expect(plain.readAsBytesSync(), bytes);
    expect(conflict.readAsBytesSync(), merged);
    expect(git(['ls-files', '--stage', '-z']), index);
    expect(git(['ls-files', '--unmerged', '-z']), stages);
    expect(git(['status', '--porcelain', '-z']), 'UU merge.txt\x00');
  });

  testWidgets(
      'display settings are independent and edits invalidate old lenses',
      (owner) async {
    await open(owner);
    final disk = plain.readAsBytesSync();
    const commandsOnBlock = [
      'merge-conflict.accept.current',
      'merge-conflict.accept.incoming',
      'merge-conflict.accept.both',
      'merge-conflict.compare',
    ];
    Future<List<EditorCodeLens>> lenses(int line) async {
      final items = await state().codeLensCommands(line);
      expect(items.map((item) => item.command?['command']), commandsOnBlock);
      return items;
    }

    await wait(() => decorated() && field().codeLensProvider != null,
        'default marker presentation');
    await lenses(1);
    await lenses(7);
    await tester.pump();
    final render = tester.state<EditableTextState>(editable).renderEditable;
    expect(render.plainText, _source);
    Rect caret(int offset) {
      final rect = render.getLocalRectForCaret(TextPosition(offset: offset));
      return rect.shift(render.localToGlobal(Offset.zero));
    }

    // A visible lens must have its own lane even after a non-empty line.
    for (final (line, block) in [(1, _first), (7, _second)]) {
      final lane = tester.getRect(key('editor-code-lens-line-$line'));
      final start = _source.indexOf(block);
      final before = caret(_source.lastIndexOf('\n', start - 2) + 1);
      final header = caret(start);
      expect(lane.top, greaterThanOrEqualTo(before.bottom - 1));
      expect(lane.bottom, lessThanOrEqualTo(header.top + 1));
    }
    configure({'merge-conflict.codeLens.enabled': false});
    await wait(() => field().codeLensProvider == null, 'hide marker lenses');
    expect(await state().codeLensCommands(1), isEmpty);
    expect(decorated(), isTrue);
    configure({'merge-conflict.decorators.enabled': false});
    await wait(() => !decorated() && field().codeLensProvider != null,
        'hide marker decorations only');
    await lenses(1);
    configure({'editor.codeLens': false});
    await wait(() => decorated() && field().codeLensProvider == null,
        'global lens switch');
    expect(count(), 2);
    await navigate(_next, _source.indexOf(_first));
    configure();
    await wait(() => field().codeLensProvider != null, 'restore marker lenses');
    final stale = (await lenses(1)).first;
    const draft = '未保存 😀\n$_second';
    await tester.showKeyboard(editable);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: draft, selection: TextSelection.collapsed(offset: 0)));
    await wait(() => count() == 1 && controller().text == draft,
        'reparse dirty document');
    await lenses(1);
    expect(await state().executeCodeLens(stale), isFalse);
    await navigate(_next, draft.indexOf(_second));
    expect(field().inputWindow.document.resync().content, draft);
    expect(field().inputWindow.document.isDirty, isTrue);
    expect(plain.readAsBytesSync(), disk);
  });
}
