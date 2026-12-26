import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart' show AlulaException;
import 'package:alula_app/editor/merge_editor_surface.dart';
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

const _modified = 'merge 😀.txt';
const _other = 'other.txt';
const _gap = 'a\nb\nc\nd\ne\nf\ng\n';
const _gitAccept = 'git.acceptMerge';
const _confirm = 'merge-editor-accept-merge';

String _content(String first, String second) =>
    '开头 👩‍💻\n$first\n$_gap$second\n末尾\n';

String _crlf(String text) => text.replaceAll('\n', '\r\n');

void main() {
  setUpAll(mockNativeDragDrop);
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root;
  late String initialIndex, initialDisk, otherDisk, otherStages;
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
  String unmerged(String name) => git(['ls-files', '-u', '-z', '--', name]);
  String disk() => file(_modified).readAsStringSync();
  bool visible(String name) => key(name).evaluate().isNotEmpty;
  MergeEditorSurface surface() => tester.widget(merge);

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
      {bool fromScm = false,
      Future<void> Function(String)? beforeDocumentWrite}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-git-complete-');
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
    void commit(String side) {
      file(_modified).writeAsStringSync(_crlf(_content('$side-1', '$side-2')));
      file(_other).writeAsStringSync('$side\n');
      git(['add', '--all']);
      git(['commit', '-qm', side]);
    }

    commit('base');
    git(['checkout', '-qb', 'topic']);
    commit('theirs');
    git(['checkout', '-q', 'main']);
    commit('ours');
    git(['merge', '--no-edit', 'topic'], exit: 1);
    initialIndex = index();
    initialDisk = disk();
    otherDisk = file(_other).readAsStringSync();
    otherStages = unmerged(_other);
    expect(
        otherStages.split('\x00').where((row) => row.isNotEmpty), hasLength(3));
    expect('<<<<<<< HEAD'.allMatches(initialDisk), hasLength(2));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'files.autoSave': 'off',
      'git.autorefresh': false,
      'git.mergeEditor': true,
      'git.openDiffOnClick': true,
    }));
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root,
      autoLsp: false,
      beforeDocumentWrite: beforeDocumentWrite,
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
            visible('git-m-$_modified') &&
            visible('git-m-$_other') &&
            commands.context['gitRepositoryAvailable'] == true,
        'discover both merge rows');
    if (fromScm) {
      await tap('git-m-$_modified');
    } else {
      await run('git.openMergeEditor', _modified);
    }
    await wait(
        () => merge.evaluate().length == 1 && commands.isEnabled(_gitAccept),
        'Git completion available for the active result');
    tester.state<RustTextInputFieldState>(input).requestFocus();
    await tester.pump();
    expect(surface().unresolvedConflictCount, 2);
    expect(text(), initialDisk.replaceAll('\r\n', '\n'));
    expect(result().inputWindow.document.isDirty, isFalse);
  }

  Future<void> firstIncoming() async {
    await run('merge.goToNextUnhandledConflict');
    await run('merge.toggleActiveConflictInput1');
    expect(surface().unresolvedConflictCount, 1);
    expect(
        text(),
        _content('theirs-1',
            '<<<<<<< HEAD\nours-2\n=======\ntheirs-2\n>>>>>>> topic'));
    expect(result().inputWindow.document.isDirty, isTrue);
  }

  Future<void> allIncoming() async {
    await run('merge.acceptAllInput1');
    expect(surface().unresolvedConflictCount, 0);
    expect(text(), _content('theirs-1', 'theirs-2'));
  }

  Future<void> answer(
      {required bool confirm, void Function()? duringPrompt}) async {
    // Git must only act on the active result, even with an unrelated URI.
    final action = commands.execute(_gitAccept, arguments: file(_other).uri);
    await wait(() => visible('$_confirm-dialog'), 'unresolved confirmation');
    expect(find.textContaining('是否完成“$_modified”'), findsOneWidget);
    expect(find.text('仍有冲突也完成合并'), findsOneWidget);
    expect(disk(), initialDisk);
    expect(index(), initialIndex);
    duringPrompt?.call();
    await tap(confirm ? '$_confirm-confirm' : '$_confirm-cancel');
    CommandExecutionStatus? status;
    final done = action.then((value) => status = value);
    await wait(
        () => status != null && !visible('$_confirm-dialog'), 'answer prompt');
    expect(await done, CommandExecutionStatus.executed);
  }

  void otherUnchanged() {
    expect(unmerged(_other), otherStages);
    expect(file(_other).readAsStringSync(), otherDisk);
    expect(key('git-m-$_other'), findsOneWidget);
  }

  Future<void> staged(String expected) async {
    await wait(
        () =>
            merge.evaluate().isEmpty &&
            visible('git-s-$_modified') &&
            !visible('git-m-$_modified'),
        'refresh SCM after staging');
    expect(commands.isEnabled(_gitAccept), isFalse);
    expect(disk(), _crlf(expected));
    expect(unmerged(_modified), isEmpty);
    expect(git(['show', ':0:$_modified']), _crlf(expected));
    otherUnchanged();
  }

  testWidgets(
      'the Git button stages mixed choices and reveals only the remaining conflict',
      (owner) async {
    await open(owner, fromScm: true);
    await firstIncoming();
    await run('merge.goToNextUnhandledConflict');
    await run('merge.toggleActiveConflictInput2');
    final expected = _content('theirs-1', 'ours-2');
    expect(text(), expected);
    expect(surface().unresolvedConflictCount, 0);
    expect(disk(), initialDisk);
    expect(index(), initialIndex);
    await run('workbench.view.explorer');
    await wait(() => !visible('git-m-$_modified'), 'leave SCM');
    await tap('git-accept-merge');
    await staged(expected);
  });

  testWidgets(
      'cancel preserves dirty result, then explicit confirmation stages remaining markers',
      (owner) async {
    await open(owner);
    await firstIncoming();
    final partial = text();
    await answer(confirm: false);
    expect(merge, findsOneWidget);
    expect(result().inputWindow.document.isDirty, isTrue);
    expect(text(), partial);
    expect(disk(), initialDisk);
    expect(index(), initialIndex);
    expect(key('git-m-$_modified'), findsOneWidget);
    await answer(confirm: true);
    await staged(partial);
  });

  testWidgets(
      'editor completion saves a hand-edited last block without staging',
      (owner) async {
    await open(owner);
    await firstIncoming();
    final edited = _content('theirs-1', '手动完成 🍊');
    await tester.enterText(key('rust-bounded-text-input'), edited);
    await tester.pump();
    expect(text(), edited);
    expect(result().inputWindow.document.isDirty, isTrue);
    expect(disk(), initialDisk);
    await run('mergeEditor.acceptMerge');
    expect(key('$_confirm-dialog'), findsNothing);
    expect(merge, findsNothing);
    expect(disk(), _crlf(edited));
    expect(index(), initialIndex);
    expect(key('git-m-$_modified'), findsOneWidget);
    expect(key('git-s-$_modified'), findsNothing);
    otherUnchanged();
  });

  testWidgets(
      'failed result write keeps the merge dirty and unmerged until retry',
      (owner) async {
    var attempts = 0;
    await open(owner, beforeDocumentWrite: (path) async {
      expect(p.equals(path, file(_modified).path), isTrue);
      if (++attempts == 1) {
        throw AlulaException('SaveFailed', 'fixture result write failure');
      }
    });
    await allIncoming();
    final edited = text();
    await run(_gitAccept);
    expect(attempts, 1);
    expect(
        notices.items.any((item) =>
            item.source == '文件' &&
            item.message.contains('fixture result write failure')),
        isTrue);
    expect(merge, findsOneWidget);
    expect(result().inputWindow.document.isDirty, isTrue);
    expect(text(), edited);
    expect(disk(), initialDisk);
    expect(index(), initialIndex);
    expect(key('git-m-$_modified'), findsOneWidget);
    expect(key('git-s-$_modified'), findsNothing);
    otherUnchanged();

    await run(_gitAccept);
    await staged(edited);
    expect(attempts, 2);
  });

  testWidgets(
      'locked index leaves a saved closed file unmerged and reports staging failure',
      (owner) async {
    await open(owner);
    await allIncoming();
    final saved = text();
    final lock = file('.git/index.lock')..writeAsStringSync('busy');
    await run(_gitAccept);
    await wait(
        () => notices.items.any((item) => item.message.contains('未能确认暂存')),
        'explain failed staging');
    expect(merge, findsNothing);
    expect(disk(), _crlf(saved));
    expect(lock.readAsStringSync(), 'busy');
    expect(index(), initialIndex);
    expect(key('git-m-$_modified'), findsOneWidget);
    expect(key('git-s-$_modified'), findsNothing);
    otherUnchanged();
  });

  testWidgets(
      'external resolution during confirmation preserves the external index and local result',
      (owner) async {
    await open(owner);
    await firstIncoming();
    final partial = text();
    late String externalIndex;
    await answer(
        confirm: true,
        duringPrompt: () {
          git(['add', '--', _modified]);
          externalIndex = index();
          expect(unmerged(_modified), isEmpty);
        });
    expect(merge, findsOneWidget);
    expect(result().inputWindow.document.isDirty, isTrue);
    expect(text(), partial);
    expect(disk(), initialDisk);
    expect(index(), externalIndex);
    otherUnchanged();
  });

  testWidgets(
      'a changed disk result is not overwritten or staged on completion',
      (owner) async {
    await open(owner);
    await allIncoming();
    final edited = text();
    const external = '外部写入 🍋\n';
    file(_modified).writeAsStringSync(external);
    CommandExecutionStatus? status;
    final action = commands.execute(_gitAccept).then((value) => status = value);
    await wait(() => visible('external-conflict-dialog') || status != null,
        'detect disk change');
    if (visible('external-conflict-dialog')) {
      await tap('external-conflict-cancel');
    }
    await wait(() => status != null, 'stop Git completion');
    expect(await action, CommandExecutionStatus.executed);
    expect(merge, findsOneWidget);
    expect(result().inputWindow.document.isDirty, isTrue);
    expect(text(), edited);
    expect(disk(), external);
    expect(index(), initialIndex);
    expect(key('git-m-$_modified'), findsOneWidget);
    otherUnchanged();
  });
}
