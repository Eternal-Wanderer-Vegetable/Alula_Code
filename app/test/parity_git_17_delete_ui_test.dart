import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_change_editor.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_output_panel.dart';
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

void main() {
  setUpAll(mockNativeDragDrop);
  const from = '子 目录/中文 👩‍💻.txt';
  const fresh = '新建.txt';
  const other = '无关.txt';
  const clean = '干净 👩‍💻.txt';
  String text(String marker) => '保留第一行 😀\n第二行\n第三行\n$marker\n';
  String disk(String marker) => text(marker).replaceAll('\n', '\r\n');
  List<int> bytes(String marker) => utf8.encode('\uFEFF${disk(marker)}');
  late WidgetTester tester;
  late CommandService commands;
  late NotificationCenter notices;
  late String root, staged, unrelated, head;
  File file(String relative) => File(p.joinAll([root, ...relative.split('/')]));
  Finder key(String value) => find.byKey(ValueKey(value));
  bool visible(String value) => key(value).evaluate().isNotEmpty;
  final quick = key('quick-input');
  final field = find.descendant(of: quick, matching: find.byType(TextField));
  final editor = find.byType(RustTextInputField);
  final input = key('rust-bounded-text-input');
  RustTextInputField view() => tester.widget(editor);
  GitChangeEditor? preview() => tester
      .widgetList<GitChangeEditor>(find.byType(GitChangeEditor))
      .firstOrNull;
  GitChangesList list() =>
      tester.widget<GitChangesList>(find.byType(GitChangesList));
  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args ${result.stderr}');
    return result.stdout as String;
  }

  String oid(String spec) => git(['rev-parse', spec]).trim();
  String index() => git(['ls-files', '--stage', '-z']);
  String status() =>
      git(['--no-optional-locks', 'status', '--porcelain', '-z', '-uall']);

  Future<void> until(bool Function() ready, String reason) async {
    for (var i = 0; i < 500; i++) {
      if (ready()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    final output = tester
        .widgetList<GitProgress>(find.byType(GitProgress))
        .firstOrNull
        ?.output;
    fail('$reason ${notices.items.map((n) => n.message)} '
        'status=${jsonEncode(status())} pending=${commands.context['git.statusPending']} '
        'reads=${output?.running.map((op) => op.command)} '
        'log=${output?.rows.reversed.take(12).map((r) => r.text)}');
  }

  Future<void> finish(Future<CommandExecutionStatus> future, String id) async {
    CommandExecutionStatus? status;
    final result = future.then((value) => status = value);
    await until(() => status != null, id);
    expect(await result, CommandExecutionStatus.executed);
    await tester.pump();
  }

  Future<void> open(WidgetTester owner, {String active = clean}) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-git-delete-');
    final profile = Directory(scratch.resolveSymbolicLinksSync());
    String path(String name) => p.join(profile.path, name);
    root = (Directory(path('repo'))..createSync()).path;
    notices = NotificationCenter()..setDoNotDisturb(true);
    tester.view.physicalSize = const Size(1680, 1200);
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
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'delete@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    for (final name in [from, other, clean]) {
      file(name).parent.createSync(recursive: true);
      file(name).writeAsBytesSync(bytes('base $name'));
    }
    file(from).writeAsBytesSync(bytes('HEAD'));
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    head = oid('HEAD');
    file(from).writeAsBytesSync(bytes('index'));
    file(other).writeAsBytesSync(bytes('separate'));
    git(['add', '--', from, other]);
    staged = oid(':$from');
    unrelated = oid(':$other');
    file(from).writeAsBytesSync(bytes('disk'));
    file(fresh).writeAsBytesSync(bytes('new'));
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.untrackedChanges': 'mixed',
      'files.autoSave': 'off',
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
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await finish(commands.execute('workbench.view.scm'), 'SCM');
    await until(() => visible('git-s-$from') && visible('git-w-$from'),
        'partial staging');
    if (active == clean) {
      await finish(commands.execute('workbench.view.explorer'), 'Explorer');
      await tester.tap(key('explorer-node:${file(active).path}'));
      await tester.pump(const Duration(milliseconds: 250));
      await finish(commands.execute('workbench.view.scm'), 'SCM');
    } else {
      await finish(
          commands.execute('git.openFile', arguments: file(active).uri),
          'open $active');
    }
    await until(
        () =>
            editor.evaluate().isNotEmpty &&
            view().inputWindow.document.resync().content ==
                text(active == clean ? 'base $clean' : 'disk'),
        'editor');
  }

  Future<void> draft() async {
    await tester.enterText(input, text('draft 🥝'));
    await tester.pump();
    expect(view().inputWindow.document.isDirty, isTrue);
  }

  Future<void> confirm(String keyName, {bool cancel = false}) async {
    await until(() => visible(keyName), keyName);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(
        cancel ? find.widgetWithText(TextButton, '取消').last : key(keyName));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> run(String id) => finish(commands.execute(id), id);
  void others() {
    expect(oid('HEAD'), head);
    expect(oid(':$other'), unrelated);
    expect(oid(':$from'), staged);
  }

  Future<void> select(String path) async {
    await run('workbench.view.explorer');
    Finder row(String name) => key('explorer-node:${file(name).path}');
    if (path == from && row(path).evaluate().isEmpty) {
      await tester.tap(row('子 目录'));
    }
    await until(() => row(path).evaluate().isNotEmpty, 'find $path');
    await tester.tap(row(path));
    await tester.pump(const Duration(milliseconds: 250));
  }

  testWidgets(
      'palette deletes only the committed file, closes the clean editor and retires HEAD on restore',
      (owner) async {
    await open(owner);
    final initial = view().inputWindow.document;
    final before = index();
    tester.state<RustTextInputFieldState>(editor).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await until(() => field.evaluate().isNotEmpty, 'palette');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(field, 'Git: 删除');
    await tester.pump();
    await tester.tap(key('qi-Git: 删除'));
    await tester.pump();
    await confirm('git-delete-confirm');
    await until(
        () =>
            visible('git-s-$clean') &&
            (editor.evaluate().isEmpty ||
                view().inputWindow.document != initial),
        'deleted');
    expect(file(clean).existsSync(), isFalse);
    expect(index(), isNot(contains('\t$clean\x00')));
    expect(status(), contains('D  $clean\x00'));
    others();
    await tester.tap(key('git-s-$clean'));
    await until(() => preview()?.preview.path == clean, 'deleted HEAD');
    final deck = preview()!.deck;
    expect(deck.active!.right.text, disk('base $clean'));
    expect(deck.active!.right.readOnly, isTrue);
    git(['restore', '--source=HEAD', '--staged', '--worktree', '--', clean]);
    await run('git.refresh');
    await until(
        () => deck.items.isEmpty && !visible('git-s-$clean'), 'restored');
    expect(index(), before);
    expect(file(clean).readAsBytesSync(), bytes('base $clean'));
    others();
  });

  testWidgets(
      'Git refuses staged, working and new paths and protects the active dirty editor',
      (owner) async {
    await open(owner);
    await draft();
    final doc = view().inputWindow.document;
    final before = index();
    for (final path in [from, other, fresh]) {
      await finish(commands.execute('git.delete', arguments: file(path).uri),
          'refuse $path');
      expect(file(path).existsSync(), isTrue);
      expect(index(), before);
    }
    expect(notices.items.any((e) => e.message.contains('没有未提交更改')), isTrue);
    final cancelled = commands.execute('git.delete');
    await confirm('git-delete-confirm', cancel: true);
    await finish(cancelled, 'cancelled');
    expect(index(), before);
    expect(file(clean).readAsBytesSync(), bytes('base $clean'));
    final action = commands.execute('git.delete');
    await confirm('git-delete-confirm');
    await finish(action, 'deleted draft');
    expect(file(clean).existsSync(), isFalse);
    expect(status(), contains('D  $clean\x00'));
    expect(view().inputWindow.document, same(doc));
    expect(doc.resync().content, text('draft 🥝'));
    expect(doc.isDirty, isTrue);
    await run('workbench.action.files.save');
    expect(file(clean).existsSync(), isFalse);
    others();
  });

  for (final explorer in [false, true]) {
    testWidgets(
        'replacement while confirming ${explorer ? "Explorer" : "Git"} deletion survives with the draft',
        (owner) async {
      await open(owner);
      if (explorer) await select(clean);
      await draft();
      final doc = view().inputWindow.document;
      final before = index();
      final action = commands.execute(explorer ? 'deleteFile' : 'git.delete');
      final button =
          explorer ? 'explorer-delete-confirm' : 'git-delete-confirm';
      await until(() => visible(button), 'confirm replacement');
      file(clean).renameSync(file('backup').path);
      file(clean).writeAsBytesSync(bytes('external replacement'));
      await confirm(button);
      await finish(action, 'replacement');
      expect(file(clean).readAsBytesSync(), bytes('external replacement'));
      expect(file('backup').readAsBytesSync(), bytes('base $clean'));
      expect(index(), before);
      expect(view().inputWindow.document, same(doc));
      expect(doc.isDirty, isTrue);
      expect(doc.resync().content, text('draft 🥝'));
    });
  }

  testWidgets(
      'Explorer deletes and restores MM, staged, unstaged and new files without changing the index',
      (owner) async {
    await open(owner, active: from);
    final before = index();
    for (final side in ['s', 'w']) {
      await tester.tap(key('git-$side-$from'));
      await until(() => preview()?.preview.source.staged == (side == 's'),
          'compare $side');
      await tester.pump(const Duration(milliseconds: 200));
    }
    final deck = preview()!.deck;
    file(clean).writeAsBytesSync(bytes('working only'));
    for (final name in [from, other, clean, fresh]) {
      await select(name);
      final remove = commands.execute('deleteFile');
      await confirm('explorer-delete-confirm');
      await finish(remove, 'remove $name');
      expect(file(name).existsSync(), isFalse);
      expect(index(), before);
      if (name == from) {
        expect(status(), contains('MD $from\x00'));
        expect(deck.items.single.source.staged, isTrue);
        expect(deck.items.single.right.text, disk('index'));
      } else if (name == other) {
        expect(status(), contains('MD $other\x00'));
      } else if (name == clean) {
        expect(status(), contains(' D $clean\x00'));
      } else {
        expect(status(), isNot(contains(fresh)));
        file(fresh).writeAsBytesSync(bytes('external'));
        await run('alula.explorer.undoDelete');
        expect(file(fresh).readAsBytesSync(), bytes('external'));
        file(fresh).deleteSync();
      }
      await run('alula.explorer.undoDelete');
      expect(index(), before);
      expect(
          file(name).readAsBytesSync(),
          bytes(name == from
              ? 'disk'
              : name == clean
                  ? 'working only'
                  : name == other
                      ? 'separate'
                      : 'new'));
      await run('workbench.view.scm');
      await run('git.refresh');
      await until(
          () =>
              visible('git-w-$from') &&
              list().entries.any((e) => e.path == fresh),
          'restored groups');
    }
    others();
  });

  testWidgets(
      'external deletion retires the live comparison, keeps the staged side and the dirty model',
      (owner) async {
    await open(owner, active: from);
    await draft();
    final doc = view().inputWindow.document;
    final before = index();
    for (final side in ['s', 'w']) {
      await tester.tap(key('git-$side-$from'));
      await until(() => preview()?.preview.source.staged == (side == 's'),
          'compare $side');
      await tester.pump(const Duration(milliseconds: 200));
    }
    final deck = preview()!.deck;
    file(from).deleteSync();
    await run('git.refresh');
    await until(
        () =>
            deck.items.length == 1 &&
            list().entries.any((e) => e.path == from && e.code == 'MD'),
        'external deletion');
    expect(deck.items.single.source.staged, isTrue);
    expect(deck.items.single.right.text, disk('index'));
    expect(view().inputWindow.document, same(doc));
    file(from).writeAsBytesSync(bytes('recreated'));
    await run('git.refresh');
    await until(
        () => list().entries.any((e) => e.path == from && e.code == 'MM'),
        'recreation');
    await tester.tap(key('git-w-$from'));
    await until(() => deck.active?.working == true, 'reopen live side');
    expect(deck.active!.right.text, disk('draft 🥝'));
    expect(doc.resync().content, text('draft 🥝'));
    expect(doc.isDirty, isTrue);
    expect(file(from).readAsBytesSync(), bytes('recreated'));
    expect(index(), before);
    others();
  });
}
