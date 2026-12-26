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
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const _name = '合并 😀.txt';
const _protected = 'unrelated.txt';
const _local = '\uFEFF保留我的改动 🥝\r\n';
const _incoming = '开头 👩‍💻\n传入 🍋\n末尾\n';
const _current = '开头 👩‍💻\n当前 🍊\n末尾\n';
const _base = '开头 👩‍💻\n基础\n末尾\n';

enum _Mode { fastForward, clean, conflict }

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
  bool merging() => commands.context['gitMergeInProgress'] == true;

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

  void checkFinished(String content) {
    expect(merging(), isFalse);
    expect(commands.isEnabled('git.mergeAbort'), isFalse);
    expect(file('.git/MERGE_HEAD').existsSync(), isFalse);
    expect(git(['ls-files', '-u']), isEmpty);
    expect(git(['status', '--porcelain', '-z']), ' M $_protected\x00');
    expect(git(['show', 'HEAD:$_name']), content);
    expect(file(_name).readAsStringSync(), content);
    checkLocal();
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

  Future<void> tap(Finder target) async {
    await wait(() => target.evaluate().isNotEmpty,
        target.describeMatch(Plurality.one));
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> open(WidgetTester owner, _Mode mode) async {
    tester = owner;
    final scratch =
        Directory.systemTemp.createTempSync('alula-git-merge-branch-');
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
    file(_name).writeAsStringSync(_base);
    file(_protected).writeAsStringSync('committed\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    git(['checkout', '-qb', 'topic']);
    file(_name).writeAsStringSync(_incoming);
    git(['commit', '-qam', 'topic']);
    topicHead = head();
    git(['checkout', '-q', 'main']);
    if (mode == _Mode.conflict) {
      file(_name).writeAsStringSync(_current);
      git(['commit', '-qam', 'main']);
    } else if (mode == _Mode.clean) {
      file('main.txt').writeAsStringSync('main only\n');
      git(['add', '--', 'main.txt']);
      git(['commit', '-qm', 'main']);
    } else {
      git(['remote', 'add', 'origin', path('local.git')]);
      git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);
      git(['update-ref', 'refs/remotes/origin/remote', topicHead]);
      git(['branch', '-u', 'origin/main', 'main']);
      git(['-c', 'tag.gpgSign=false', 'tag', 'v1', topicHead]);
    }
    mainHead = head();
    initialIndex = index();
    file(_protected).writeAsStringSync(_local);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.mergeEditor': true,
      'git.checkoutType': ['local'],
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
            commands.isEnabled('git.merge') &&
            commands.context['git.head'] == mainHead,
        'ready for merge');
    expect(commands.isVisible('git.mergeAbort'), isFalse);
  }

  Future<void> pickTopic() async {
    final pending = commands.execute('git.merge');
    await tap(key('qi-topic'));
    await finish(pending, 'merge topic');
  }

  Future<void> conflict() async {
    await pickTopic();
    await wait(() => merging() && commands.isEnabled('git.mergeAbort'),
        'pending merge');
    expect(head(), mainHead);
    expect(file('.git/MERGE_HEAD').readAsStringSync().trim(), topicHead);
    expect(git(['show', ':1:$_name']), _base);
    expect(git(['show', ':2:$_name']), _current);
    expect(git(['show', ':3:$_name']), _incoming);
    expect(file(_name).readAsStringSync(), contains('<<<<<<< HEAD'));
    checkLocal();
  }

  testWidgets(
      'F1 merge excludes current and upstream refs; cancel then fast-forward',
      (owner) async {
    await open(owner, _Mode.fastForward);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await wait(() => field.evaluate().isNotEmpty, 'command palette');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(field, '合并');
    await tester.pump();
    await tap(key('qi-Git: 合并…'));
    await wait(() => visible('qi-topic'), 'merge picker');
    expect(tester.widget<TextField>(field).decoration!.hintText, '选择要合并的分支或标签');
    expect(key('qi-main'), findsNothing);
    expect(key('qi-origin/main'), findsNothing);
    expect(key('qi-origin/remote'), findsOneWidget);
    expect(key('qi-v1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait(() => !visible('quick-input'), 'cancel picker');
    expect(head(), mainHead);
    expect(index(), initialIndex);
    checkFinished(_base);

    await pickTopic();
    expect(head(), topicHead);
    expect(commands.context['git.head'], topicHead);
    expect(git(['log', '-1', '--format=%P']).trim(), mainHead);
    checkFinished(_incoming);
  });

  testWidgets('repository branch menu creates an ordered two-parent merge',
      (owner) async {
    await open(owner, _Mode.clean);
    await tap(key('git-browse-references'));
    await tap(key(('git-ref-menu', 'refs/heads/topic')));
    await tap(find.text('合并分支'));
    await wait(
        () =>
            commands.context['git.head'] != mainHead &&
            commands.context['git.head'] != '' &&
            visible('git-w-$_protected'),
        'merged topic');
    expect(commands.context['git.head'], head());
    expect(git(['log', '-1', '--format=%P']).trim(), '$mainHead $topicHead');
    expect(git(['show', 'HEAD:main.txt']), 'main only\n');
    checkFinished(_incoming);
  });

  testWidgets('show conflicts, accept incoming, stage, then continue the merge',
      (owner) async {
    await open(owner, _Mode.conflict);
    await run('workbench.view.explorer');
    await wait(() => !visible('git-w-$_protected'), 'hide SCM');
    await conflict();
    final notice =
        notices.items.singleWhere((item) => item.message.contains('存在合并冲突'));
    final show = notice.actions.singleWhere((action) => action.label == '显示更改');
    await notices.runPrimaryAction(notice, show);
    await wait(() => visible('git-m-$_name'), 'show merge changes');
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
    expect(merging(), isTrue);
    expect(git(['ls-files', '-u']), isEmpty);
    expect(git(['show', ':0:$_name']), _incoming);
    expect(head(), mainHead);
    await run('git.commit');
    await wait(() => !merging() && !visible('git-s-$_name'), 'finish merge');
    expect(git(['log', '-1', '--format=%P']).trim(), '$mainHead $topicHead');
    checkFinished(_incoming);
  });

  testWidgets('failed abort preserves all stages and offers another abort',
      (owner) async {
    await open(owner, _Mode.conflict);
    await conflict();
    final before = index();
    final markers = file(_name).readAsBytesSync();
    final lock = file('.git/index.lock')..writeAsStringSync('busy');
    await run('git.mergeAbort');
    expect(notices.items.any((item) => item.message.contains('中止 Git 操作')),
        isTrue);
    expect(commands.isEnabled('git.mergeAbort'), isTrue);
    expect(key('git-m-$_name'), findsOneWidget);
    expect(file('.git/MERGE_HEAD').readAsStringSync().trim(), topicHead);
    expect(lock.readAsStringSync(), 'busy');
    expect(index(), before);
    expect(file(_name).readAsBytesSync(), markers);
    checkLocal();
    lock.deleteSync();
    await run('git.mergeAbort');
    await wait(() => !merging() && !visible('git-m-$_name'), 'retry abort');
    expect(head(), mainHead);
    expect(index(), initialIndex);
    checkFinished(_current);
  });
}
