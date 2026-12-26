import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/merge_editor_surface.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_change_editor.dart';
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

const _modified = 'merge 😀.txt',
    _added = 'added.txt',
    _deleted = 'deleted.txt';
const _removedOnTopic = 'removed-on-topic.txt';
const _base = '开头 👩‍💻\n共同祖先\n末尾\n';
const _current = '开头 👩‍💻\n当前 🍊\n末尾\n';
const _incoming = '开头 👩‍💻\n传入 🍋\n末尾\n';
const _addedHere = '当前分支新增\n', _addedThere = '传入分支新增\n';
const _open = 'git.openMergeEditor';
const _save = 'workbench.action.files.save';

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root;
  late String initialIndex;
  final merge = find.byType(MergeEditorSurface);
  final input = find.byType(RustTextInputField);
  Finder key(String name) => find.byKey(ValueKey(name));
  File file(String name) => File(p.join(root, name));
  RustTextInputField result() => tester.widget(input);
  String text() => result().inputWindow.document.resync().content;

  String git(List<String> args, {int exit = 0}) {
    final process = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(process.exitCode, exit, reason: '$args\n${process.stderr}');
    return process.stdout as String;
  }

  String index() => git(['ls-files', '--stage', '-z']);
  String disk(String name) =>
      file(name).readAsStringSync().replaceAll('\r\n', '\n');

  Future<void> wait(bool Function() ready, String reason) async {
    for (var i = 0; i < 450; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail('$reason ${notices.items.map((n) => n.message)}');
  }

  Future<void> run(String id, [String? name]) async {
    CommandExecutionStatus? status;
    final action = commands
        .execute(id, arguments: name == null ? null : file(name).uri)
        .then((value) => status = value);
    await wait(() => status != null, id);
    expect(await action, CommandExecutionStatus.executed);
    await tester.pump();
  }

  Future<void> tap(String name) async {
    await wait(() => key(name).evaluate().isNotEmpty, name);
    await tester.ensureVisible(key(name));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(key(name));
    await tester.pump();
  }

  Future<void> open(WidgetTester owner,
      {bool enabled = true,
      bool diffOnClick = true,
      bool rebase = false}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-git-merge-ui-');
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
    void commit(String version, String message) {
      file(_modified).writeAsStringSync(version.replaceAll('\n', '\r\n'));
      git(['add', '--all']);
      git(['commit', '-qm', message]);
    }

    file(_deleted).writeAsStringSync('will be removed on main\n');
    file(_removedOnTopic).writeAsStringSync('will be removed on topic\n');
    commit(_base, 'base');
    git(['checkout', '-qb', 'topic']);
    file(_added).writeAsStringSync(_addedThere);
    file(_deleted).writeAsStringSync('kept on topic\n');
    file(_removedOnTopic).deleteSync();
    commit(_incoming, 'topic change');
    git(['checkout', '-q', 'main']);
    file(_added).writeAsStringSync(_addedHere);
    file(_deleted).deleteSync();
    file(_removedOnTopic).writeAsStringSync('kept on main\n');
    commit(_current, 'main change');
    if (rebase) {
      git(['checkout', '-q', 'topic']);
      git(['rebase', '--merge', 'main'], exit: 1);
    } else {
      git(['merge', '--no-edit', 'topic'], exit: 1);
    }
    initialIndex = index();
    expect(
        git(['status', '--porcelain', '-z']).split('\x00'),
        containsAll([
          'UU $_modified',
          'AA $_added',
          'DU $_deleted',
          'UD $_removedOnTopic'
        ]));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      if (enabled) 'git.mergeEditor': true,
      'git.openDiffOnClick': diffOnClick,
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
            key('git-m-$_modified').evaluate().isNotEmpty &&
            commands.context['gitRepositoryAvailable'] == true,
        'discover merge rows');
  }

  Future<void> plain() async {
    await wait(() => input.evaluate().length == 1 && text() == disk(_modified),
        'open conflict as ordinary text');
    expect(merge, findsNothing);
    expect(result().inputWindow.document.isDirty, isFalse);
  }

  Future<void> checkSurface({bool added = false, bool rebase = false}) async {
    await wait(
        () =>
            merge.evaluate().length == 1 &&
            commands.context['mergeEditorActive'] == true,
        'merge editor');
    final shown = tester.widget<MergeEditorSurface>(merge);
    final ours = added ? _addedHere : _current;
    final theirs = added ? _addedThere : _incoming;
    expect(shown.base, added ? '' : _base);
    expect(shown.input1Title, rebase ? 'Current' : 'Incoming');
    expect(shown.input2Title, rebase ? 'Incoming' : 'Current');
    expect(shown.input1, rebase ? ours : theirs);
    expect(shown.input2, rebase ? theirs : ours);
    expect(shown.unresolvedConflictCount, 1);
    expect(find.descendant(of: merge, matching: input), findsOneWidget);
    expect(text(), disk(added ? _added : _modified));
    expect(text(), contains('<<<<<<< HEAD'));
    expect(result().inputWindow.document.isDirty, isFalse);
    expect(index(), initialIndex);
  }

  Future<void> choose(int side, String expected) async {
    tester.state<RustTextInputFieldState>(input).requestFocus();
    await tester.pump();
    await run('merge.acceptAllInput$side');
    await wait(
        () => text() == expected && result().inputWindow.document.isDirty,
        'apply input $side');
    expect(tester.widget<MergeEditorSurface>(merge).unresolvedConflictCount, 0);
    expect(index(), initialIndex);
  }

  testWidgets(
      'mergeEditor defaults off, then the command binds and saves the active result',
      (owner) async {
    await open(owner, enabled: false);
    final original = file(_modified).readAsBytesSync();
    await run('git.openChange', _modified);
    await plain();
    final document = result().inputWindow.document;
    await run(_open);
    await checkSurface();
    expect(result().inputWindow.document, same(document));
    await choose(2, _current);
    expect(file(_modified).readAsBytesSync(), original);
    await run(_save);
    await wait(() => !document.isDirty, 'save resolved document');
    expect(
        file(_modified).readAsStringSync(), _current.replaceAll('\n', '\r\n'));
    expect(index(), initialIndex);
    expect(git(['status', '--porcelain', '-z']), contains('UU $_modified\x00'));
  });

  testWidgets(
      'openFile stays plain; openChange checks all three index objects before save',
      (owner) async {
    await open(owner);
    final original = file(_modified).readAsBytesSync();
    await run('git.openFile', _modified);
    await plain();
    await run('git.openChange', _modified);
    await checkSurface();
    await choose(1, _incoming);

    // Replace only stage 3. The path, UU status and file on disk are unchanged.
    final baseOid = git(['rev-parse', ':1:$_modified']).trim();
    final oldOid = git(['rev-parse', ':3:$_modified']).trim();
    expect(baseOid, isNot(oldOid));
    await tester.runAsync(() async {
      final child = await Process.start(
          'git', ['update-index', '-z', '--index-info'],
          workingDirectory: root);
      final error = child.stderr.transform(utf8.decoder).join();
      final output = child.stdout.drain<void>();
      child.stdin.add(utf8.encode('100644 $baseOid 3\t$_modified\x00'));
      await child.stdin.close();
      final code = await child.exitCode;
      await output;
      expect(code, 0, reason: await error);
    });
    final rewritten = index();
    expect(
        rewritten,
        initialIndex.replaceFirst(
            '$oldOid 3\t$_modified', '$baseOid 3\t$_modified'));
    expect(rewritten, isNot(initialIndex));
    expect(git(['status', '--porcelain', '-z']), contains('UU $_modified\x00'));
    await run(_save);
    await wait(
        () => notices.items.any((item) => item.message.contains('Git 索引已变化')),
        'reject stale merge save');
    expect(merge, findsOneWidget);
    expect(result().inputWindow.document.isDirty, isTrue);
    expect(text(), _incoming);
    expect(file(_modified).readAsBytesSync(), original);
    expect(index(), rewritten);
  });

  testWidgets(
      'missing sides use read-only diffs, but both-added opens with an empty base',
      (owner) async {
    await open(owner);
    final kept = file(_deleted).readAsBytesSync();
    await run('git.openFile', _modified);
    await plain();
    await run(_open, _deleted);
    await wait(
        () => notices.items.any((item) => item.message.contains('无法打开三方合并')),
        'explain missing side');
    expect(merge, findsNothing);
    final changes = find.byType(GitChangeEditor);
    for (final (name, side, label, base, keptText) in [
      (
        _deleted,
        'Theirs',
        'Incoming',
        'will be removed on main\n',
        'kept on topic\n'
      ),
      (
        _removedOnTopic,
        'Ours',
        'Current',
        'will be removed on topic\n',
        'kept on main\n'
      ),
    ]) {
      await run('git.openChange', name);
      await wait(
          () =>
              changes.evaluate().length == 1 &&
              tester.widget<GitChangeEditor>(changes).preview.title ==
                  '$name（$side）',
          'two-way diff for $name');
      final diff = tester.widget<GitChangeEditor>(changes).preview;
      expect(
          diff.patch,
          startsWith(
              '--- a/index-stage-1\n+++ b/index-stage-${side == 'Ours' ? 2 : 3}\n'));
      expect((diff.left?.label, diff.left?.readOnly, diff.left?.text),
          ('Base', true, base));
      expect((diff.right.label, diff.right.readOnly, diff.right.text),
          (label, true, keptText));
      expect(merge, findsNothing);
      expect(file(name).readAsStringSync(), keptText);
    }
    expect(file(_deleted).readAsBytesSync(), kept);
    expect(index(), initialIndex);
    await tap('git-m-$_added');
    await checkSurface(added: true);
  });

  testWidgets('worktree command binds Workspace to stage 2 and Worktree to 3',
      (owner) async {
    await open(owner);
    final original = file(_modified).readAsBytesSync();
    await run('git.openWorktreeMergeEditor', _modified);
    await wait(() => merge.evaluate().length == 1, 'worktree merge editor');
    final shown = tester.widget<MergeEditorSurface>(merge);
    expect(shown.base, _base);
    expect((shown.input1Title, shown.input1), ('Workspace', _current));
    expect((shown.input2Title, shown.input2), ('Worktree', _incoming));
    expect(text(), disk(_modified));
    expect(result().inputWindow.document.isDirty, isFalse);
    expect(file(_modified).readAsBytesSync(), original);
    expect(index(), initialIndex);
  });

  testWidgets(
      'openDiffOnClick off opens text; the rebase button swaps input direction',
      (owner) async {
    await open(owner, diffOnClick: false, rebase: true);
    await tap('git-m-$_modified');
    await plain();
    final document = result().inputWindow.document;
    await tap('git-open-merge-editor');
    await checkSurface(rebase: true);
    expect(result().inputWindow.document, same(document));
    await choose(1, _current);
    expect(disk(_modified), contains('<<<<<<< HEAD'));
  });
}
