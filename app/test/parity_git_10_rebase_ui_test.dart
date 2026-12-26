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

const _paths = ['第一步 😀.txt', '第二步 🍋.txt'];
const _titles = ['重放第一步 😀', '重放第二步 🍋'];
const _dirty = '\uFEFF本地修改 🥝\r\n';

String _content(String side, int step) => '开头 👩‍💻\n$side $step\n末尾\n';
String _crlf(String text) => text.replaceAll('\n', '\r\n');

enum _Mode { conflict, clean, dirty }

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
  late Future<void> Function() launch;
  late List<String> original;
  final stepLabel = key('git-rebase-step');
  bool rebasing() => commands.context['gitRebaseInProgress'] == true;
  String draft() =>
      tester.widget<TextField>(key('commit-input')).controller!.text.trim();

  String git(List<String> args, {int exit = 0}) {
    final process = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(process.exitCode, exit, reason: '$args\n${process.stderr}');
    return process.stdout as String;
  }

  String index() => git(['ls-files', '--stage', '-z']);
  String head() => git(['rev-parse', 'HEAD']).trim();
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
    final scratch = Directory.systemTemp.createTempSync('alula-git-rebase-ui-');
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
    git(['config', 'rebase.autoStash', 'false']);
    git(['config', 'rebase.backend', 'merge']);
    void write(String side, int step) =>
        file(_paths[step - 1]).writeAsStringSync(_crlf(_content(side, step)));
    write('base', 1);
    write('base', 2);
    file('local.txt').writeAsStringSync('base\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    git(['checkout', '-qb', 'topic']);
    if (mode != _Mode.clean) {
      write('topic', 1);
      write('topic', 2);
    }
    file('topic.txt').writeAsStringSync('topic only\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'topic']);
    topicHead = head();
    git(['checkout', '-q', 'main']);
    original = [];
    for (var step = 1; step <= 2; step++) {
      write('main', step);
      git(['commit', '-qam', _titles[step - 1]]);
      original.add(head());
    }
    mainHead = original.last;
    initialIndex = index();
    if (mode == _Mode.clean) {
      git(['remote', 'add', 'origin', path('origin.git')]);
      git(['update-ref', 'refs/remotes/origin/main', topicHead]);
      git(['update-ref', 'refs/remotes/origin/other', topicHead]);
      git(['branch', '-u', 'origin/main', 'main']);
      git(['-c', 'tag.gpgSign=false', 'tag', 'v1', topicHead]);
    }
    if (mode == _Mode.dirty) file('local.txt').writeAsStringSync(_dirty);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.mergeEditor': true,
      'git.checkoutType': ['local'],
      'git.showActionButton': {'publish': false},
    }));
    launch = () async {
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
    };
    await launch();
    await wait(
        () =>
            visible('git-browse-references') &&
            commands.isEnabled('git.rebase') &&
            commands.context['git.head'] == mainHead,
        'ready to rebase');
    expect(commands.isVisible('git.rebaseAbort'), isFalse);
  }

  Future<void> rebase() async {
    final action = commands.execute('git.rebase');
    await tap(key('qi-topic'));
    await finish(action, 'rebase onto topic');
  }

  Future<void> checkStep(int step) async {
    final name = _paths[step - 1];
    final label = '正在变基 $step/2';
    await wait(
        () =>
            rebasing() &&
            visible('git-m-$name') &&
            visible('git-rebase-step') &&
            visible('commit-input') &&
            draft() == _titles[step - 1],
        'conflict $step');
    expect(tester.widget<Text>(stepLabel).data, label);
    expect(tester.widget<Tooltip>(key('git-status-branch')).message,
        contains(label));
    expect(commands.isEnabled('git.rebaseAbort'), isTrue);
    expect(tester.widget<FilledButton>(key('commit-button')).onPressed, isNull);
    expect(git(['rev-parse', '--abbrev-ref', 'HEAD']).trim(), 'HEAD');
    expect(git(['rev-parse', 'main']).trim(), mainHead);
    expect(git(['rev-parse', 'REBASE_HEAD']).trim(), original[step - 1]);
    expect(git(['show', ':2:$name']), _crlf(_content('topic', step)));
    expect(git(['show', ':3:$name']), _crlf(_content('main', step)));
    if (step == 1) {
      expect(head(), topicHead);
    } else {
      expect(git(['rev-parse', 'HEAD^']).trim(), topicHead);
      expect(git(['log', '-1', '--format=%s']).trim(), _titles.first);
    }
  }

  Future<void> resolveInEditor(int step) async {
    final name = _paths[step - 1];
    final merge = find.byType(MergeEditorSurface);
    await run('git.openMergeEditor', file(name).uri);
    await wait(
        () =>
            merge.evaluate().length == 1 &&
            commands.isEnabled('git.acceptMerge'),
        'open merge editor at $step');
    final shown = tester.widget<MergeEditorSurface>(merge);
    expect(shown.base, _content('base', step));
    expect((shown.input1Title, shown.input1),
        ('Current', _content('topic', step)));
    expect((shown.input2Title, shown.input2),
        ('Incoming', _content('main', step)));
    tester
        .state<RustTextInputFieldState>(find.byType(RustTextInputField))
        .requestFocus();
    await tester.pump();
    await run('merge.acceptAllInput2');
    expect(tester.widget<MergeEditorSurface>(merge).unresolvedConflictCount, 0);
    await run('git.acceptMerge');
    await wait(
        () =>
            visible('git-s-$name') &&
            !visible('git-m-$name') &&
            tester.widget<FilledButton>(key('commit-button')).onPressed != null,
        'ready to continue $step');
    expect(merge, findsNothing);
    expect(rebasing(), isTrue);
    expect(git(['ls-files', '-u']), isEmpty);
    expect(git(['show', ':0:$name']), _crlf(_content('main', step)));
    expect(draft(), _titles[step - 1]);
  }

  void expectAttached() {
    expect(rebasing(), isFalse);
    expect(stepLabel, findsNothing);
    expect(commands.isEnabled('git.rebaseAbort'), isFalse);
    expect(
        Directory(p.join(root, '.git', 'rebase-merge')).existsSync(), isFalse);
    expect(git(['branch', '--show-current']).trim(), 'main');
    expect(git(['rev-parse', 'topic']).trim(), topicHead);
  }

  void expectCompleted() {
    expectAttached();
    expect(head(), isNot(mainHead));
    expect(git(['rev-parse', 'HEAD~2']).trim(), topicHead);
    expect(git(['log', '--reverse', '--format=%s', '$topicHead..HEAD']).trim(),
        _titles.join('\n'));
    expect(git(['show', 'HEAD:topic.txt']), 'topic only\n');
    for (var step = 1; step <= 2; step++) {
      expect(git(['show', 'HEAD:${_paths[step - 1]}']),
          _crlf(_content('main', step)));
    }
    expect(git(['status', '--porcelain']), isEmpty);
  }

  testWidgets(
      'F1 pins upstream once and excludes tags; repository menu rebases both commits',
      (owner) async {
    await open(owner, _Mode.clean);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await wait(() => field.evaluate().isNotEmpty, 'command palette');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(field, '变基');
    await tester.pump();
    await tap(key('qi-Git: 变基…'));
    await wait(() => visible('qi-topic'), 'branch picker');
    expect(tester.widget<TextField>(field).decoration!.hintText, '选择变基目标分支');
    final upstream = key('qi-origin/main');
    expect(upstream, findsOneWidget);
    expect(
        find.descendant(
            of: upstream, matching: find.text('(上游)', findRichText: true)),
        findsOneWidget);
    expect(tester.getTopLeft(upstream).dy,
        lessThan(tester.getTopLeft(key('qi-topic')).dy));
    expect(key('qi-origin/other'), findsOneWidget);
    expect(key('qi-main'), findsNothing);
    expect(key('qi-v1'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait(() => !visible('quick-input'), 'cancel rebase picker');
    expect(head(), mainHead);
    expect(index(), initialIndex);

    await tap(key('git-browse-references'));
    await tap(key(('git-ref-menu', 'refs/heads/topic')));
    await tap(find.text('变基到此分支'));
    await wait(
        () =>
            commands.context['git.head'] != mainHead &&
            commands.context['git.head'] != '' &&
            visible('git-browse-references'),
        'rebase completed');
    expectCompleted();
  });

  testWidgets(
      'each conflict opens HEAD on the left and replays the right before continuing',
      (owner) async {
    await open(owner, _Mode.conflict);
    await rebase();
    for (var step = 1; step <= 2; step++) {
      await checkStep(step);
      final warning =
          notices.items.firstWhere((n) => n.message.contains('存在变基冲突'));
      notices.dismiss(warning.id);
      await resolveInEditor(step);
      await run('git.commit');
    }
    await wait(
        () => !rebasing() && !visible('git-rebase-step'), 'replay complete');
    expectCompleted();
  });

  testWidgets(
      'reopen at the first conflict, continue to the second and abort to the original main',
      (owner) async {
    await open(owner, _Mode.conflict);
    await rebase();
    await checkStep(1);
    final pending = index();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    notices = NotificationCenter()..setDoNotDisturb(true);
    await launch();
    await checkStep(1);
    expect(index(), pending);
    file(_paths.first).writeAsStringSync(_crlf(_content('main', 1)));
    git(['add', '--', _paths.first]);
    await run('git.refresh');
    await wait(() => visible('git-s-${_paths.first}'), 'external resolution');
    await run('git.commit');
    await checkStep(2);
    await run('git.rebaseAbort');
    await wait(
        () => !rebasing() && !visible('git-rebase-step'), 'rebase aborted');
    expectAttached();
    expect(head(), mainHead);
    expect(index(), initialIndex);
    expect(git(['status', '--porcelain']), isEmpty);
  });

  testWidgets(
      'a dirty worktree refuses rebase and never creates an ordinary commit',
      (owner) async {
    await open(owner, _Mode.dirty);
    await rebase();
    expect(notices.items.any((n) => n.message.contains('变基 失败')), isTrue);
    expectAttached();
    expect(head(), mainHead);
    expect(index(), initialIndex);
    expect(file('local.txt').readAsBytesSync(), utf8.encode(_dirty));
    expect(git(['status', '--porcelain', '-z']), ' M local.txt\x00');
  });
}
