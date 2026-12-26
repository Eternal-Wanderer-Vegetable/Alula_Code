import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const _name = '操作 😀.txt';
const _topic = '主题 🍋\n\n来自 topic 的正文';
const _resolved = '解决 🍊 🍋\n';
const _operations = {
  'merge': ('gitMergeInProgress', 'git.mergeAbort'),
  'rebase': ('gitRebaseInProgress', 'git.rebaseAbort'),
  'cherry-pick': ('gitCherryPickInProgress', 'git.cherryPickAbort'),
};

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late Future<void> Function() launch;
  late NotificationCenter notices;
  late String root, right, mainHead, topicHead, message;
  Finder key(String name) => find.byKey(ValueKey(name));
  final input = key('commit-input');
  final primary = key('commit-button');
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  String draft() => tester.widget<TextField>(input).controller!.text;
  FilledButton button() => tester.widget(primary);
  File file(String name) => File(p.join(root, name));

  String git(List<String> args, {int exit = 0, String? at}) {
    final process = Process.runSync('git', args,
        workingDirectory: at ?? root, stdoutEncoding: utf8);
    expect(process.exitCode, exit, reason: '$args\n${process.stderr}');
    return process.stdout as String;
  }

  String head([String? at]) => git(['rev-parse', 'HEAD'], at: at).trim();
  String index([String? at]) => git(['ls-files', '--stage', '-z'], at: at);

  void resolve() {
    file(_name).writeAsStringSync(_resolved);
    git(['add', '--', _name]);
    expect(git(['ls-files', '-u']), isEmpty);
    expect(git(['show', ':0:$_name']), _resolved);
  }

  void prepare(String operation, {required bool ready}) {
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Alice']);
    git(['config', 'user.email', 'alice@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    void commit(String subject) {
      file(_name).writeAsStringSync('$subject\n');
      git(['add', '--', _name]);
      git(['commit', '-qm', subject]);
    }

    commit('base');
    git(['checkout', '-qb', 'topic']);
    commit(_topic);
    topicHead = head();
    git(['checkout', '-q', 'main']);
    commit('main');
    mainHead = head();
    if (operation == 'rebase') git(['checkout', '-q', 'topic']);
    git(
        switch (operation) {
          'merge' => ['merge', '--no-edit', 'topic'],
          'rebase' => ['rebase', '--merge', 'main'],
          _ => ['cherry-pick', 'topic'],
        },
        exit: 1);
    expect(git(['status', '--porcelain', '-z']), 'UU $_name\x00');
    message = operation == 'rebase'
        ? _topic
        : file('.git/MERGE_MSG')
            .readAsLinesSync()
            .where((line) => !line.startsWith('#'))
            .join('\n')
            .trim();
    expect(message, isNotEmpty);
    if (ready) resolve();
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

  Future<void> run(String id) async {
    CommandExecutionStatus? status;
    final action = commands.execute(id).then((value) => status = value);
    await wait(() => status != null, id);
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump();
  }

  void expectOperation(String? active) {
    _operations.forEach((id, pair) {
      final (context, abort) = pair;
      expect(commands.context[context] == true, id == active, reason: context);
      expect(commands.isVisible(abort), id == active, reason: abort);
      expect(commands.isEnabled(abort), id == active, reason: abort);
    });
    final label = active == 'merge' || active == 'rebase' ? '继续' : '提交';
    expect(find.descendant(of: primary, matching: find.text(label)),
        findsOneWidget);
  }

  Future<void> open(WidgetTester owner, String operation,
      {bool ready = false, bool twoRoots = false}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-operation-ui-');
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

    prepare(operation, ready: ready);
    var workspace = root;
    if (twoRoots) {
      right = (Directory(path('right'))..createSync()).path;
      git(['clone', '-q', root, right]);
      git(['config', 'user.name', 'Bob'], at: right);
      git(['config', 'user.email', 'bob@example.invalid'], at: right);
      git(['config', 'commit.gpgSign', 'false'], at: right);
      File(p.join(right, 'right.txt')).writeAsStringSync('right\n');
      git(['add', '--', 'right.txt'], at: right);
      workspace = path('roots.code-workspace');
      File(workspace).writeAsStringSync(jsonEncode({
        'folders': [
          {'path': root},
          {'path': right}
        ]
      }));
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.showActionButton': {'publish': false},
      'git.useEditorAsCommitInput': true,
      if (twoRoots) 'scm.repositories.selectionMode': 'multiple',
    }));
    launch = () async {
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: workspace,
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
    final row = ready ? 'git-s-$_name' : 'git-m-$_name';
    await wait(
        () =>
            visible(row) &&
            visible('commit-input') &&
            visible('commit-button') &&
            draft().trim() == message,
        '$operation initial row and message');
    expectOperation(operation);
    expect(draft(), isNot(contains('#')));
    expect(button().onPressed != null, ready);
  }

  Future<void> ended(String operation) async {
    final context = _operations[operation]!.$1;
    await wait(
        () =>
            commands.context[context] != true &&
            visible('commit-button') &&
            !visible('git-s-$_name') &&
            !visible('git-m-$_name'),
        '$operation ended');
    expectOperation(null);
    expect(git(['status', '--porcelain']), isEmpty);
    for (final marker in ['MERGE_HEAD', 'CHERRY_PICK_HEAD']) {
      expect(file('.git/$marker').existsSync(), isFalse);
    }
    // Git may retain REBASE_HEAD after a successful --continue. It no
    // longer identifies an active replay without its state directory.
    final replay = file('.git/REBASE_HEAD');
    if (replay.existsSync()) {
      expect(operation, 'rebase');
      expect(replay.readAsStringSync().trim(), topicHead);
    }
    for (final dir in ['rebase-merge', 'rebase-apply']) {
      expect(Directory(p.join(root, '.git', dir)).existsSync(), isFalse);
    }
    expect(git(['branch', '--show-current']).trim(),
        operation == 'rebase' ? 'topic' : 'main');
  }

  for (final operation in _operations.keys) {
    testWidgets('$operation primary action follows an external resolution',
        (owner) async {
      await open(owner, operation);
      final oldIndex = index();
      if (commands.isEnabled('git.commit')) {
        await run('git.commit');
      }
      expect(head(), mainHead);
      expect(index(), oldIndex);
      expect(draft().trim(), message);
      resolve();
      await run('git.refresh');
      await wait(() => visible('git-s-$_name') && button().onPressed != null,
          '$operation ready to continue');
      expectOperation(operation);
      expect(draft().trim(), message);
      if (operation == 'rebase') {
        await tester.enterText(input, '请勿提交此编辑');
        await tester.pump();
        expect(find.textContaining('变基期间'), findsWidgets);
      }
      await tester.tap(primary);
      await tester.pump();
      await ended(operation);
      expect(git(['log', '-1', '--format=%P']).trim(),
          operation == 'merge' ? '$mainHead $topicHead' : mainHead);
      expect(git(['log', '-1', '--format=%B']).trim(), message);
      expect(git(['show', 'HEAD:$_name']), _resolved);
    });

    testWidgets('$operation abort is scoped to the live conflict',
        (owner) async {
      await open(owner, operation);
      await run(_operations[operation]!.$2);
      await ended(operation);
      expect(head(), operation == 'rebase' ? topicHead : mainHead);
      expect(file(_name).readAsStringSync(),
          operation == 'rebase' ? '$_topic\n' : 'main\n');
    });
  }

  testWidgets('discarding an empty merge message leaves the merge ready',
      (owner) async {
    await open(owner, 'merge', ready: true);
    final before = index();
    await tester.enterText(input, '');
    await tester.pump();
    CommandExecutionStatus? status;
    final commit =
        commands.execute('git.commit').then((value) => status = value);
    await wait(() => visible('git.commitMessageAccept'), 'open COMMIT_EDITMSG');
    final editor =
        tester.state<RustTextInputFieldState>(find.byType(RustTextInputField));
    expect(editor.editingValue.text, contains(message));
    await run('git.commitMessageDiscard');
    await wait(
        () =>
            status != null &&
            !visible('git.commitMessageAccept') &&
            button().onPressed != null,
        'discard message');
    expect(await commit, CommandExecutionStatus.executed);
    expectOperation('merge');
    expect(head(), mainHead);
    expect(file('.git/MERGE_HEAD').readAsStringSync().trim(), topicHead);
    expect(index(), before);
    expect(file('.git/index.lock').existsSync(), isFalse);
  });

  testWidgets(
      'a stale merge action cannot commit unrelated staged changes after abort',
      (owner) async {
    await open(owner, 'merge', ready: true);
    git(['merge', '--abort']);
    file('later.txt').writeAsStringSync('later\n');
    git(['add', '--', 'later.txt']);
    final before = index();
    expectOperation('merge');
    await run('git.commit');
    await run('git.refresh');
    await wait(() => visible('git-s-later.txt'), 'discover unrelated change');
    expectOperation(null);
    expect(head(), mainHead);
    expect(index(), before);
  });

  testWidgets('rebase failure retains its staged resolution and can be retried',
      (owner) async {
    await open(owner, 'rebase', ready: true);
    final before = index();
    final lock = file('.git/index.lock')..writeAsStringSync('busy');
    await run('git.commit');
    expect(head(), mainHead);
    expect(index(), before);
    expect(lock.readAsStringSync(), 'busy');
    expectOperation('rebase');
    expect(draft().trim(), message);
    lock.deleteSync();
    await run('git.refresh');
    await wait(() => button().onPressed != null, 'retry rebase');
    await run('git.commit');
    await ended('rebase');
    expect(git(['log', '-1', '--format=%B']).trim(), _topic);
    expect(git(['show', 'HEAD:$_name']), _resolved);
  });

  testWidgets(
      'reopening after an external rebase abort retires the old input and action',
      (owner) async {
    await open(owner, 'rebase', ready: true);
    final stale = button().onPressed!;
    await tester.enterText(input, '临时编辑');
    await run('git.refresh');
    expect(draft(), '临时编辑');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    git(['rebase', '--abort']);
    file('other.txt').writeAsStringSync('later\n');
    git(['add', '--', 'other.txt']);
    final before = index();
    notices = NotificationCenter()..setDoNotDisturb(true);
    await launch();
    await wait(() => visible('git-s-other.txt') && visible('commit-button'),
        'read the resumed workspace');
    expectOperation(null);
    expect(draft(), isEmpty);
    await tester.enterText(input, 'new draft');
    stale();
    await tester.pump();
    await run('git.refresh');
    expect(draft(), 'new draft');
    expect(head(), topicHead);
    expect(index(), before);
  });

  testWidgets('switching repositories retires the old continuation button',
      (owner) async {
    await open(owner, 'merge', ready: true, twoRoots: true);
    final leftIndex = index();
    final rightIndex = index(right);
    final stale = button().onPressed!;
    final row = find.byKey(ValueKey(('git-repository', right)));
    await wait(() => row.evaluate().isNotEmpty, 'second repository');
    await tester.tap(row);
    await wait(() => visible('git-s-right.txt') && draft().isEmpty,
        'ordinary staged change in second repository');
    expectOperation(null);
    await tester.enterText(input, 'right draft');
    stale();
    await tester.pump();
    await run('git.refresh');
    expect(draft(), 'right draft');
    expect(head(right), mainHead);
    expect(index(right), rightIndex);
    expect(head(), mainHead);
    expect(index(), leftIndex);
    expect(file('.git/MERGE_HEAD').readAsStringSync().trim(), topicHead);
  });
}
