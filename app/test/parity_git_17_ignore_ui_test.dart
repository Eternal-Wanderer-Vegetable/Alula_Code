import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_output_panel.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_search_results.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const _ignore = '.gitignore';
const _folder = '子 目录';
const _target = '$_folder/中文[1] 😀.txt';
const _control = '$_folder/中文1 😀.txt';
const _rule = r'子 目录/中文\[1] 😀.txt';
const _initial = '# 已有规则\n*.log';
const _special = ['!感叹 文件.txt', '#注释 文件.txt', '带 空格.txt'];

List<int> _bytes(String text) =>
    utf8.encode('\uFEFF${text.replaceAll('\n', '\r\n')}');

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, initialIndex;
  Finder key<T>(T id) => find.byKey(ValueKey<T>(id));
  final quick = key('quick-input');
  final field = find.descendant(of: quick, matching: find.byType(TextField));
  File file(String name) => File(p.joinAll([root, ...name.split('/')]));
  bool visible(String id) => key(id).evaluate().isNotEmpty;
  Finder node(String name) => key('explorer-node:${file(name).path}');
  final input = find.byType(RustTextInputField);
  RustTextInputField editor() => tester.widget(input);
  String buffer() => editor().inputWindow.document.resync().content;
  bool dirty() => editor().inputWindow.document.isDirty;

  String git(List<String> args, {int exit = 0}) {
    final process = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(process.exitCode, exit, reason: '$args\n${process.stderr}');
    return process.stdout as String;
  }

  String index() => git(['ls-files', '--stage', '-z']);
  Future<void> wait(bool Function() ready, String reason,
      {String Function()? diagnostics}) async {
    for (var i = 0; i < 450; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail(
        '$reason ${notices.items.map((n) => n.message)} ${diagnostics?.call() ?? ''}');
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

  Future<void> open(WidgetTester owner,
      {bool existing = true,
      bool special = false,
      bool readOnly = false,
      bool excludeIgnored = true,
      Future<void> Function(String)? beforeDocumentWrite}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-git-ignore-');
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
    git(['config', 'core.quotePath', 'false']);
    file('anchor.txt').writeAsStringSync('anchor\n');
    if (existing) file(_ignore).writeAsBytesSync(_bytes(_initial));
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    initialIndex = index();
    file(_target).parent.createSync(recursive: true);
    file(_target).writeAsStringSync('needle682 target\n');
    file(_control).writeAsStringSync('needle682 control\n');
    if (special) {
      for (final path in _special) {
        file(path).writeAsStringSync('special\n');
      }
    }
    if (readOnly) {
      void setReadOnly(bool value) {
        final path = file(_ignore).path;
        final result = Platform.isWindows
            ? Process.runSync('attrib', [value ? '+R' : '-R', path])
            : Process.runSync('chmod', [value ? 'a-w' : 'u+w', path]);
        expect(result.exitCode, 0, reason: result.stderr as String);
      }

      setReadOnly(true);
      addTearDown(() => setReadOnly(false));
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.untrackedChanges': 'mixed',
      'explorer.excludeGitIgnore': excludeIgnored,
      'explorer.compactFolders': false,
      'search.useIgnoreFiles': true,
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root,
      autoLsp: false,
      beforeDocumentWrite: beforeDocumentWrite,
      searchProcessStarter: Process.start,
      notifications: notices,
      sessionStore: SessionStore(path: path('session.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (value) => commands = value,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await run('workbench.view.scm');
    await wait(() => visible('git-w-$_target') && visible('git-w-$_control'),
        'discover untracked files');
  }

  Future<void> ignoreSelection(List<String> names) async {
    final list = tester.widget<GitChangesList>(find.byType(GitChangesList));
    final GitFileSelection selection = (
      root: list.repository,
      targets: [
        for (final name in names)
          (
            entry: list.entries.singleWhere((e) => e.path == name),
            group: GitChangeGroup.workingTree
          ),
      ],
      preserveFocus: true,
      selected: true,
    );
    var done = false;
    final action = list.onIndexAction!('git.ignore', selection)
        .whenComplete(() => done = true);
    await wait(() => done, 'ignore selection');
    await action;
    await tester.pump();
  }

  void checkIgnored() {
    expect(index(), initialIndex);
    expect(git(['check-ignore', '-v', '--', _target]), contains(_rule));
    git(['check-ignore', '-q', '--', _control], exit: 1);
    expect(file(_target).readAsStringSync(), 'needle682 target\n');
    expect(file(_control).readAsStringSync(), 'needle682 control\n');
    expect(key('git-w-$_target'), findsNothing);
    expect(key('git-w-$_control'), findsOneWidget);
    expect(key('git-w-$_ignore'), findsOneWidget);
    expect(dirty(), isFalse);
  }

  Future<void> focus() async {
    tester.state<RustTextInputFieldState>(input).requestFocus();
    await tester.pump();
  }

  Future<void> showFolder() async {
    await run('workbench.view.explorer');
    await wait(() => node(_folder).evaluate().isNotEmpty, 'explorer folder');
    if (node(_control).evaluate().isEmpty) await tap(node(_folder));
    await wait(() => node(_control).evaluate().isNotEmpty, 'visible control');
  }

  testWidgets('SCM ignore refreshes status, Explorer and the previous search',
      (owner) async {
    await open(owner);
    await showFolder();
    expect(node(_target), findsOneWidget);
    await run('view.search');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(key('search-input'), 'needle682');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    Future<void> matches(int count) => wait(() {
          final result = tester.widget<WorkspaceSearchResults>(
              find.byType(WorkspaceSearchResults));
          return !result.searching &&
              !result.refreshing &&
              find
                  .textContaining('$count 个匹配，$count 个文件')
                  .evaluate()
                  .isNotEmpty;
        }, 'completed search matches $count');
    await matches(2);
    await run('workbench.view.scm');
    await wait(
        () =>
            commands.context['git.statusPending'] != true &&
            commands.context['gitRepositoryAvailable'] == true &&
            visible('git-w-$_target') &&
            visible('git-w-$_control'),
        'SCM ready after returning from search');
    final output =
        tester.widget<GitProgress>(find.byType(GitProgress).first).output;
    int version() => commands.context['git.statusVersion'] as int? ?? 0;
    String ignoreStatus() {
      final entries = tester
          .widgetList<GitChangesList>(
              find.byType(GitChangesList, skipOffstage: false))
          .map((list) => list.entries.map((e) => '${e.x}${e.y} ${e.path}'));
      final status = git([
        '--no-optional-locks',
        'status',
        '--porcelain',
        '--untracked-files=all'
      ]);
      final context = commands.context;
      return 'pending=${context['git.statusPending']} ready=${context['gitRepositoryAvailable']} '
          'version=${context['git.statusVersion']} '
          'scm=${visible('git-changes-list')} target=${visible('git-w-$_target')} '
          'control=${visible('git-w-$_control')} ignore=${visible('git-w-$_ignore')} '
          'entries=$entries\nstatus=$status\n'
          'errors=${tester.widgetList<Text>(find.byType(Text)).where((t) => t.style?.color == Colors.redAccent && t.style?.fontSize == 11).map((t) => t.data)}\n'
          'active=${output.running.map((op) => op.command)}\n'
          '${output.rows.reversed.take(28).map((row) => row.text).join('\n')}';
    }

    // Wait for initial reads to settle before recording the SCM version.
    await wait(() => output.running.isEmpty && version() > 0,
        'SCM reads before opening the menu',
        diagnostics: ignoreStatus);
    final before = version();
    var dispatched = false;
    final previous = commands.onWillExecute;
    commands.onWillExecute = (id) {
      previous?.call(id);
      if (id == 'git.ignore') dispatched = true;
    };
    await tap(key('git-w-$_target'), buttons: kSecondaryMouseButton);
    expect(find.text('添加到 .gitignore'), findsOneWidget);
    await tap(key('scm-context-ignore'));
    await wait(() => dispatched, 'dispatch git.ignore from the file menu');
    commands.onWillExecute = previous;
    const expected = '$_initial\n$_rule\n';
    await wait(
        () =>
            file(_ignore).readAsStringSync().replaceAll('\r\n', '\n') ==
            expected,
        'save the ignore rule');
    // Keep automatic refresh disabled. Neither the status check nor the
    // row assertions should depend on a watcher or a manual refresh.
    await wait(() {
      if (version() <= before ||
          commands.context['git.statusPending'] == true) {
        return false;
      }
      final lists =
          tester.widgetList<GitChangesList>(find.byType(GitChangesList));
      if (lists.length != 1) return false;
      final paths = lists.single.entries.map((e) => e.path).toSet();
      return !paths.contains(_target) &&
          paths.containsAll([_control, _ignore]) &&
          !visible('git-w-$_target') &&
          visible('git-w-$_ignore') &&
          visible('git-w-$_control');
    }, 'refresh after ignoring the target (previous version $before)',
        diagnostics: ignoreStatus);
    checkIgnored();
    expect(file(_ignore).readAsBytesSync(), _bytes(expected));
    expect(buffer(), expected);
    await showFolder();
    expect(node(_target), findsNothing);
    await run('view.search');
    await matches(1);
    expect(find.textContaining('中文1 😀.txt · 行 1'), findsOneWidget);
    expect(find.textContaining('中文[1] 😀.txt · 行 1'), findsNothing);
  });

  testWidgets('F1 adds the active file to a new root ignore document',
      (owner) async {
    await open(owner, existing: false);
    await run('git.openFile', file(_target).uri);
    await wait(() => input.evaluate().isNotEmpty, 'open untracked file');
    expect(buffer(), 'needle682 target\n');
    await focus();
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await wait(() => field.evaluate().isNotEmpty, 'command palette');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(field, '.gitignore');
    await tester.pump();
    await tap(key('qi-Git: 添加到 .gitignore'));
    await wait(() => !visible('git-w-$_target') && visible('git-w-$_ignore'),
        'create root ignore file');
    checkIgnored();
    expect(
        file(_ignore).readAsStringSync().replaceAll('\r\n', '\n'), '$_rule\n');
    expect(buffer(), '$_rule\n');
  });

  testWidgets('multi-selection keeps order and Git semantics for ! and #',
      (owner) async {
    await open(owner, special: true);
    await ignoreSelection([..._special, _target]);
    checkIgnored();
    expect(file(_ignore).readAsBytesSync(),
        _bytes([_initial, ..._special, _rule, ''].join('\n')));
    for (final name in _special.take(2)) {
      git(['check-ignore', '-q', '--', name], exit: 1);
      expect(key('git-w-$name'), findsOneWidget);
    }
    git(['check-ignore', '-q', '--', _special.last]);
    expect(key('git-w-${_special.last}'), findsNothing);
  });

  testWidgets('saving draft with rule leaves only the append to undo',
      (owner) async {
    await open(owner, excludeIgnored: false);
    await run('workbench.view.explorer');
    await tap(node(_ignore));
    await wait(() => input.evaluate().isNotEmpty, 'open .gitignore');
    await focus();
    const draft = '$_initial\n# 未保存的备注 🥝';
    await tester.enterText(key('rust-bounded-text-input'), draft);
    await tester.pump();
    expect(dirty(), isTrue);
    expect(buffer(), draft);
    expect(file(_ignore).readAsBytesSync(), _bytes(_initial));
    await run('workbench.view.scm');
    await wait(() => visible('git-w-$_target'), 'untracked file');
    await ignoreSelection([_target]);
    checkIgnored();
    const saved = '$draft\n$_rule\n';
    expect(buffer(), saved);
    expect(file(_ignore).readAsBytesSync(), _bytes(saved));

    await focus();
    final modifier = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(modifier);
    await tester.pump();
    expect(buffer(), draft);
    expect(dirty(), isTrue);
    expect(file(_ignore).readAsBytesSync(), _bytes(saved));
    await run('workbench.action.files.save');
    expect(file(_ignore).readAsBytesSync(), _bytes(draft));
    expect(dirty(), isFalse);
    git(['check-ignore', '-q', '--', _target], exit: 1);
    expect(index(), initialIndex);
  });

  testWidgets('read-only ignore file cannot be modified', (owner) async {
    await open(owner, readOnly: true);
    await ignoreSelection([_target]);
    expect(notices.items.any((n) => n.message.contains('只读')), isTrue);
    expect(file(_ignore).readAsBytesSync(), _bytes(_initial));
    expect(key('git-w-$_target'), findsOneWidget);
    expect(index(), initialIndex);
  });

  testWidgets('a last-minute external edit survives the attempted save',
      (owner) async {
    const external = '# 磁盘修改\n*.external\n';
    await open(owner, beforeDocumentWrite: (path) async {
      if (p.equals(path, file(_ignore).path)) {
        file(_ignore).writeAsStringSync(external);
      }
    });
    await ignoreSelection([_target]);
    expect(file(_ignore).readAsStringSync(), external);
    expect(buffer(), '$_initial\n$_rule\n');
    expect(dirty(), isTrue);
    expect(key('git-w-$_target'), findsOneWidget);
    expect(index(), initialIndex);
  });
}
