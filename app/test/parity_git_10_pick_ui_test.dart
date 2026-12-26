import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/merge_editor_surface.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const _name = '拣选 😀.txt';
const _protected = 'unrelated.txt';
const _local = '\uFEFF保留我的改动 🥝\r\n';
const _incoming = '开头 👩‍💻\n传入 🍋\n末尾\n';
const _current = '开头 👩‍💻\n当前 🍊\n末尾\n';
const _base = '开头 👩‍💻\n基础\n末尾\n';
const _message = '拣选源提交 🍋\n\n请保留这段正文。';
const _prompt = '请输入提交哈希';
const _pick = 'git.cherryPick';

String _crlf(String text) => text.replaceAll('\n', '\r\n');

enum _Mode { clean, conflict, empty, merge }

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, mainHead, topicHead, initialIndex;
  Finder key<T>(T id) => find.byKey(ValueKey<T>(id));
  final quick = key('quick-input');
  final field = find.descendant(of: quick, matching: find.byType(TextField));
  File file(String name) => File(p.join(root, name));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  bool picking() => commands.context['gitCherryPickInProgress'] == true;
  bool notified(String text) =>
      notices.items.any((n) => n.message.contains(text));

  String git(List<String> args, {int exit = 0}) {
    final process = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(process.exitCode, exit, reason: '$args\n${process.stderr}');
    return process.stdout as String;
  }

  String index() => git(['ls-files', '--stage', '-z']);
  String head() => git(['rev-parse', 'HEAD']).trim();
  void checkLocal() {
    expect(git(['branch', '--show-current']).trim(), 'main');
    expect(git(['rev-parse', 'topic']).trim(), topicHead);
    expect(file(_protected).readAsBytesSync(), utf8.encode(_local));
    expect(git(['show', ':0:$_protected']), 'committed\n');
  }

  void expectIdle() {
    expect(picking(), isFalse);
    expect(commands.isEnabled('git.cherryPickAbort'), isFalse);
    expect(file('.git/CHERRY_PICK_HEAD').existsSync(), isFalse);
    expect(git(['status', '--porcelain', '-z']), ' M $_protected\x00');
    checkLocal();
  }

  void expectUnchanged() {
    expectIdle();
    expect(head(), mainHead);
    expect(index(), initialIndex);
  }

  void expectPicked() {
    expectIdle();
    expect(head(), isNot(anyOf(mainHead, topicHead)));
    expect(git(['log', '-1', '--format=%P']).trim(), mainHead);
    String source(String ref) =>
        git(['log', '-1', '--format=%an%x00%ae%x00%aI%x00%B', ref]);
    expect(source('HEAD'), source('topic'));
    expect(git(['log', '-1', '--format=%B']).trim(), _message);
    expect(git(['log', '-1', '--format=%cn <%ce>']).trim(),
        'Alice <alice@example.invalid>');
    expect(git(['show', 'HEAD:$_name']), _crlf(_incoming));
    expect(git(['show', 'HEAD:main.txt']), 'main only\n');
    expect(file(_name).readAsStringSync(), _crlf(_incoming));
  }

  Future<void> wait(bool Function() ready, String reason) async {
    for (var i = 0; i < 450; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail('$reason ${notices.items.map((n) => n.message)}');
  }

  Future<void> finish(Future<CommandExecutionStatus> action, String id) async {
    CommandExecutionStatus? status;
    final done = action.then((value) => status = value);
    await wait(() => status != null, id);
    expect(await done, CommandExecutionStatus.executed);
    await tester.pump();
  }

  Future<void> run(String id, [Uri? uri]) =>
      finish(commands.execute(id, arguments: uri), id);

  Future<void> tap(Finder target, {int buttons = kPrimaryButton}) async {
    await wait(() => target.evaluate().isNotEmpty,
        target.describeMatch(Plurality.one));
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(target, buttons: buttons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> open(WidgetTester owner, _Mode mode) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-git-pick-');
    final profile = Directory(scratch.resolveSymbolicLinksSync());
    String path(String leaf) => p.join(profile.path, leaf);
    root = (Directory(path('repo'))..createSync()).path;
    notices = NotificationCenter()..setDoNotDisturb(true);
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

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    git(['config', 'merge.conflictStyle', 'merge']);
    file(_name).writeAsStringSync(_crlf(_base));
    file(_protected).writeAsStringSync('committed\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    git(['checkout', '-qb', 'topic']);
    if (mode == _Mode.merge) git(['checkout', '-q', '--detach', 'HEAD']);
    file(_name).writeAsStringSync(_crlf(_incoming));
    git(['add', '--', _name]);
    if (mode == _Mode.merge) {
      git(['commit', '-qm', 'side']);
      final side = head();
      git(['checkout', '-q', 'topic']);
      git(['merge', '--no-ff', '--no-commit', side]);
    }
    git([
      'commit',
      '-q',
      '--author=源作者 🍋 <source@example.invalid>',
      '--date=2024-08-09T10:11:12+08:00',
      '-m',
      _message
    ]);
    topicHead = head();
    git(['checkout', '-q', 'main']);
    if (mode == _Mode.conflict) {
      file(_name).writeAsStringSync(_crlf(_current));
    }
    if (mode == _Mode.empty) {
      file(_name).writeAsStringSync(_crlf(_incoming));
    }
    file('main.txt').writeAsStringSync('main only\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'main']);
    git(['branch', '-u', 'topic', 'main']);
    mainHead = head();
    initialIndex = index();
    file(_protected).writeAsStringSync(_local);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.mergeEditor': true,
      'git.showActionButton': {'publish': false},
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root,
      autoLsp: false,
      notifications: notices,
      sessionStore: SessionStore(path: path('session.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (value) => commands = value,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await run('workbench.view.scm');
    await wait(
        () =>
            visible('git-w-$_protected') &&
            commands.isEnabled(_pick) &&
            commands.context['git.head'] == mainHead,
        'ready to cherry-pick');
    expect(commands.isVisible('git.cherryPickAbort'), isFalse);
  }

  Future<void> prompt() async {
    await wait(
        () =>
            field.evaluate().length == 1 &&
            tester.widget<TextField>(field).decoration?.hintText == _prompt,
        'show commit hash prompt');
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> submit(String text) async {
    final action = commands.execute(_pick);
    await prompt();
    await tester.enterText(field, text);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await finish(action, _pick);
    await wait(() => !visible('quick-input'), 'close commit hash prompt');
  }

  Future<void> graphPick() async {
    await wait(
        () =>
            visible('git-graph-header') &&
            commands.context['git.head'] == mainHead &&
            commands.context['git.statusPending'] != true,
        'graph ready');
    await run('workbench.scm.action.graph.refresh');
    final row = key('git-graph-$topicHead');
    final retry = find.descendant(
        of: key('git-graph-more'), matching: find.text('加载失败，重试'));
    await wait(() => row.evaluate().isNotEmpty || retry.evaluate().isNotEmpty,
        'load topic history');
    if (retry.evaluate().isNotEmpty) await tap(retry);
    await tap(row, buttons: kSecondaryMouseButton);
    await tap(find.text('拣选提交'));
  }

  Future<void> checkConflict() async {
    await wait(
        () =>
            picking() &&
            commands.isEnabled('git.cherryPickAbort') &&
            visible('git-m-$_name') &&
            notified('存在拣选冲突'),
        'show pick conflict');
    expect(head(), mainHead);
    expect(file('.git/CHERRY_PICK_HEAD').readAsStringSync().trim(), topicHead);
    expect(git(['show', ':1:$_name']), _crlf(_base));
    expect(git(['show', ':2:$_name']), _crlf(_current));
    expect(git(['show', ':3:$_name']), _crlf(_incoming));
    checkLocal();
  }

  testWidgets(
      'F1 pick validates the hash and preserves the repo on Escape, empty or missing input',
      (owner) async {
    await open(owner, _Mode.clean);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await wait(() => field.evaluate().isNotEmpty, 'command palette');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(field, '拣选');
    await tester.pump();
    await tap(key('qi-Git: 拣选提交…'));
    await prompt();
    await tester.enterText(field, 'topic');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    const error = '请输入 4 到 64 位十六进制提交 ID。';
    await wait(
        () => find.text(error).evaluate().isNotEmpty, 'invalid commit hash');
    await tester.tapAt(const Offset(30, 900));
    await tester.pump(const Duration(milliseconds: 350));
    expect(quick, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, 'topic');
    await tester.tap(field);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait(() => !visible('quick-input'), 'cancel cherry-pick');
    expectUnchanged();
    await submit('');
    expectUnchanged();
    await submit('0' * 40);
    expect(notified('提交不存在或缩写不唯一'), isTrue);
    expectUnchanged();
  });

  testWidgets('short hash picks the source author, date and message onto main',
      (owner) async {
    await open(owner, _Mode.clean);
    await submit(topicHead.substring(0, 12));
    expectPicked();
  });

  testWidgets(
      'graph pick opens conflicts, stages incoming and commits with the source identity',
      (owner) async {
    await open(owner, _Mode.conflict);
    await graphPick();
    await checkConflict();
    final notice =
        notices.items.singleWhere((item) => item.message.contains('存在拣选冲突'));
    final show = notice.actions.singleWhere((action) => action.label == '显示更改');
    await run('workbench.view.explorer');
    await wait(() => !visible('git-m-$_name'), 'hide SCM');
    await notices.runPrimaryAction(notice, show);
    await wait(() => visible('git-m-$_name'), 'reveal pick conflict');
    await run('git.openMergeEditor', file(_name).uri);
    final merge = find.byType(MergeEditorSurface);
    await wait(
        () =>
            merge.evaluate().length == 1 &&
            commands.isEnabled('git.acceptMerge'),
        'open merge editor');
    expect(tester.widget<MergeEditorSurface>(merge).input1, _incoming);
    tester
        .state<RustTextInputFieldState>(find.byType(RustTextInputField))
        .requestFocus();
    await tester.pump();
    await run('merge.acceptAllInput1');
    expect(tester.widget<MergeEditorSurface>(merge).unresolvedConflictCount, 0);
    await run('git.acceptMerge');
    await wait(
        () =>
            visible('git-s-$_name') &&
            !visible('git-m-$_name') &&
            tester
                .widget<TextField>(key('commit-input'))
                .controller!
                .text
                .trim()
                .isNotEmpty,
        'staged merge result and message');
    expect(merge, findsNothing);
    expect(picking(), isTrue);
    expect(
        tester.widget<TextField>(key('commit-input')).controller!.text.trim(),
        _message);
    expect(git(['ls-files', '-u']), isEmpty);
    expect(git(['show', ':0:$_name']), _crlf(_incoming));
    expect(head(), mainHead);
    await run('git.commit');
    await wait(() => !picking() && !visible('git-s-$_name'), 'finish pick');
    expectPicked();
  });

  testWidgets(
      'abort restores the original branch, index and unrelated worktree bytes',
      (owner) async {
    await open(owner, _Mode.conflict);
    await submit(topicHead);
    await checkConflict();
    await run('git.cherryPickAbort');
    await wait(() => !picking() && !visible('git-m-$_name'), 'abort pick');
    expectUnchanged();
    expect(file(_name).readAsStringSync(), _crlf(_current));
  });

  testWidgets(
      'already applied change aborts the empty pick and explains the outcome',
      (owner) async {
    await open(owner, _Mode.empty);
    await submit(topicHead);
    expect(notified('当前分支已包含这些更改。'), isTrue);
    expectUnchanged();
    expect(file(_name).readAsStringSync(), _crlf(_incoming));
  });

  testWidgets('two-parent source without a mainline leaves the worktree intact',
      (owner) async {
    await open(owner, _Mode.merge);
    expect(git(['log', '-1', '--format=%P', 'topic']).trim().split(' '),
        hasLength(2));
    await submit(topicHead);
    expect(notified('拣选合并提交需要指定主线'), isTrue);
    expectUnchanged();
    expect(file(_name).readAsStringSync(), _crlf(_base));
  });
}
