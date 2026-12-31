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
  const to = '目标/改名 😀.txt';
  const other = '无关.txt';
  const occupied = '目标/已存在.txt';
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

  Future<void> open(WidgetTester owner) async {
    tester = owner;
    final scratch = Directory.systemTemp.createTempSync('alula-git-move-');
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
    git(['config', 'user.email', 'move@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    for (final name in [from, other, occupied, 'Case.txt']) {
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
    await finish(commands.execute('git.openFile', arguments: file(from).uri),
        'open $from');
    await until(() => editor.evaluate().isNotEmpty, 'editor');
    await tester.enterText(input, text('draft 🥝'));
    await tester.pump();
    expect(view().inputWindow.document.isDirty, isTrue);
  }

  Future<void> accept(String value) async {
    await until(() => field.evaluate().isNotEmpty, 'rename input');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(field, value);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets(
      'git.rename follows staged and dirty comparisons, preserves undo and saves to the new name',
      (owner) async {
    await open(owner);
    final doc = view().inputWindow.document;
    for (final side in ['s', 'w']) {
      await tester.tap(key('git-$side-$from'));
      await until(() => preview()?.preview.source.staged == (side == 's'),
          'open $side');
      await tester.pump(const Duration(milliseconds: 200));
    }
    final deck = preview()!.deck;
    expect(deck.items, hasLength(2));
    expect(deck.active!.dirty, isTrue);
    tester.state<RustTextInputFieldState>(editor).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await until(() => field.evaluate().isNotEmpty, 'palette');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(field, 'Git: 重命名');
    await tester.pump();
    await tester.tap(key('qi-Git: 重命名'));
    await tester.pump();
    await until(
        () =>
            field.evaluate().length == 1 &&
            tester.widget<TextField>(field).controller!.text ==
                p.relative(file(from).path, from: root),
        'initial relative path');
    final value = tester.widget<TextField>(field).controller!.value;
    expect(value.selection.textInside(value.text), p.posix.basename(from));
    await accept('  $to  ');
    await until(
        () =>
            visible('git-s-$to') &&
            visible('git-w-$to') &&
            deck.items.length == 2 &&
            deck.items.every((item) => item.path == to),
        'refresh both views');
    final row = list().entries.singleWhere((e) => e.path == to);
    expect(row.origPath, from);
    expect(row.code, 'RM');
    expect(visible('git-w-$from'), isFalse);
    expect(status(), contains('RM $to\x00$from\x00'));
    expect(file(from).existsSync(), isFalse);
    expect(file(to).readAsBytesSync(), bytes('disk'));
    expect(oid(':$to'), staged);
    expect(oid(':$other'), unrelated);
    expect(oid('HEAD'), head);
    expect(view().inputWindow.document, same(doc));
    expect(doc.resync().content, text('draft 🥝'));
    expect(doc.isDirty, isTrue);
    final indexed = deck.items.singleWhere((item) => item.source.staged);
    final working = deck.items.singleWhere((item) => !item.source.staged);
    expect(indexed.left!.text, disk('HEAD'));
    expect(indexed.right.text, disk('index'));
    expect(working.left!.text, disk('index'));
    expect(working.right.text, disk('draft 🥝'));
    expect(working.dirty, isTrue);
    await finish(commands.execute('workbench.action.files.save'), 'save');
    expect(file(to).readAsBytesSync(), bytes('draft 🥝'));
    expect(oid(':$to'), staged);
    expect(file(from).existsSync(), isFalse);
    tester.state<RustTextInputFieldState>(editor).requestFocus();
    await tester.pump();
    final modifier = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(modifier);
    await tester.pump();
    expect(doc.resync().content, text('disk'));
    expect(doc.isDirty, isTrue);
  });

  testWidgets(
      'cancel, collision and cross-repository destination preserve the source draft and both indexes',
      (owner) async {
    await open(owner);
    final outside = Directory(p.join(p.dirname(root), 'other'))..createSync();
    String external(List<String> args) {
      final r = Process.runSync('git', args, workingDirectory: outside.path);
      expect(r.exitCode, 0);
      return r.stdout as String;
    }

    external(['init', '-q']);
    final peer = File(p.join(outside.path, 'peer.txt'))
      ..writeAsStringSync('neighbor');
    external(['add', 'peer.txt']);
    final peerIndex = external(['ls-files', '--stage', '-z']);
    final before = index(), beforeStatus = status();
    void unchanged() {
      expect(index(), before);
      expect(status(), beforeStatus);
      expect(file(from).readAsBytesSync(), bytes('disk'));
      expect(file(occupied).readAsBytesSync(), bytes('base $occupied'));
      expect(external(['ls-files', '--stage', '-z']), peerIndex);
      expect(peer.readAsStringSync(), 'neighbor');
      expect(File(p.join(outside.path, 'new.txt')).existsSync(), isFalse);
      expect(view().inputWindow.document.resync().content, text('draft 🥝'));
      expect(view().inputWindow.document.isDirty, isTrue);
    }

    final cancelled = commands.execute('git.rename');
    await until(() => field.evaluate().isNotEmpty, 'cancel');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await finish(cancelled, 'cancelled');
    unchanged();
    for (final name in [occupied, '../other/new.txt']) {
      final action = commands.execute('git.rename');
      await accept(name);
      await finish(action, name);
      unchanged();
    }
    expect(
        notices.items.any((item) => item.message.contains('目标路径已存在')), isTrue);
    expect(notices.items.any((item) => item.message.contains('相对路径')), isTrue);
  });

  testWidgets(
      'an explicit clean file URI supports a case-only move without closing another draft',
      (owner) async {
    await open(owner);
    final original = oid(':Case.txt');
    final change =
        commands.execute('git.rename', arguments: file('Case.txt').uri);
    await accept('case.txt');
    await finish(change, 'case-only');
    expect(index(), contains('\tcase.txt\x00'));
    expect(index(), isNot(contains('\tCase.txt\x00')));
    expect(oid(':case.txt'), original);
    expect(oid(':$from'), staged);
    expect(oid(':$other'), unrelated);
    expect(file('case.txt').readAsBytesSync(), bytes('base Case.txt'));
    expect(Directory(root).listSync().map((f) => p.basename(f.path)),
        contains('case.txt'));
    expect(view().inputWindow.document.resync().content, text('base Case.txt'));
    await finish(commands.execute('git.openFile', arguments: file(from).uri),
        'return to draft');
    expect(view().inputWindow.document.resync().content, text('draft 🥝'));
    expect(view().inputWindow.document.isDirty, isTrue);
  });

  Finder row(String path) => key('explorer-node:${file(path).path}');

  Future<void> selectSource() async {
    await finish(commands.execute('workbench.view.explorer'), 'Explorer');
    await until(
        () =>
            row(from).evaluate().isNotEmpty ||
            row('子 目录').evaluate().isNotEmpty,
        'Explorer tree');
    if (row(from).evaluate().isEmpty) {
      await tester.tap(row('子 目录'));
      await until(() => row(from).evaluate().isNotEmpty, 'source visible');
    }
    await tester.tap(row(from));
    await tester.pump(const Duration(milliseconds: 250));
  }

  testWidgets(
      'Explorer rename leaves the old staged comparison intact and saves only the new file',
      (owner) async {
    await open(owner);
    final doc = view().inputWindow.document;
    final output =
        tester.widget<GitProgress>(find.byType(GitProgress).first).output;
    // The fixture uses Process.runSync as an independent Git oracle. On Unix
    // Dart can reap a concurrent native Git child. Repository discovery starts
    // before git.statusPending is set, and previews can outlive a refresh.
    Future<void> idle(String step) => until(
        () =>
            output.running.isEmpty &&
            commands.context['git.statusPending'] != true,
        'Git reads before $step');
    await idle('initial snapshot');
    final before = index();
    final oldStatus = status();
    for (final side in ['s', 'w']) {
      await tester.tap(key('git-$side-$from'));
      await until(() => preview()?.preview.source.staged == (side == 's'),
          'compare $side');
      await tester.pump(const Duration(milliseconds: 200));
    }
    final deck = preview()!.deck;
    await selectSource();
    final cancel = commands.execute('renameFile');
    await until(() => field.evaluate().isNotEmpty, 'Explorer rename');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await finish(cancel, 'cancel rename');
    await tester.pump(const Duration(milliseconds: 250));
    await idle('cancelled rename snapshot');
    expect(index(), before);
    expect(status(), oldStatus);
    expect(deck.items, hasLength(2));
    const next = '子 目录/新名 😀.txt';
    final rename = commands.execute('renameFile');
    await accept(p.posix.basename(next));
    await finish(rename, 'Explorer rename');
    expect(file(from).existsSync(), isFalse);
    expect(file(next).readAsBytesSync(), bytes('disk'));
    expect(deck.items.single.source.staged, isTrue);
    expect(deck.items.single.path, from);
    expect(deck.items.single.right.text, disk('index'));
    expect(view().inputWindow.document, same(doc));
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, text('draft 🥝'));
    await finish(commands.execute('workbench.view.scm'), 'back to SCM');
    // Showing SCM can finish before the repository context is restored.
    // Wait for the original repository, then require a real refresh.
    await until(
        () =>
            commands.isEnabled('git.refresh') &&
            tester
                .widgetList<GitChangesList>(find.byType(GitChangesList))
                .any((changes) => p.equals(changes.repository, root)),
        'SCM repository after Explorer rename');
    await finish(commands.execute('git.refresh'), 'refresh');
    await until(
        () =>
            list().entries.any((e) => e.path == next && e.code == '??') &&
            list().entries.any((e) => e.path == from && e.code == 'MD'),
        'disk-only move');
    await idle('renamed snapshot');
    expect(index(), before);
    final renamed = status();
    expect(renamed, contains('MD $from\x00'));
    expect(renamed, contains('?? $next\x00'));
    await finish(
        commands.execute('workbench.action.files.save'), 'save new name');
    expect(file(next).readAsBytesSync(), bytes('draft 🥝'));
    expect(file(from).existsSync(), isFalse);
    await idle('saved snapshot');
    expect(index(), before);
  });

  testWidgets(
      'Explorer cut and paste into a nested repository preserves both indexes and the draft',
      (owner) async {
    await open(owner);
    final doc = view().inputWindow.document;
    final before = index();
    final dest = file('目标').path;
    String peer(List<String> args) => git(['-C', dest, ...args]);
    peer(['init', '-q', '-b', 'main']);
    peer(['add', '--', '已存在.txt']);
    final peerBefore = peer(['ls-files', '--stage', '-z']);
    await selectSource();
    await finish(commands.execute('filesExplorer.cut'), 'cut');
    await tester.tap(row('目标'));
    await tester.pump(const Duration(milliseconds: 200));
    await finish(commands.execute('filesExplorer.paste'), 'paste');
    final next = '目标/${p.posix.basename(from)}';
    expect(file(from).existsSync(), isFalse);
    expect(file(next).readAsBytesSync(), bytes('disk'));
    expect(status(), contains('MD $from\x00'));
    expect(peer(['status', '--porcelain', '-z']),
        contains('?? ${p.posix.basename(from)}\x00'));
    expect(index(), before);
    expect(peer(['ls-files', '--stage', '-z']), peerBefore);
    expect(view().inputWindow.document, same(doc));
    expect(doc.isDirty, isTrue);
    expect(doc.resync().content, text('draft 🥝'));
    await finish(
        commands.execute('workbench.action.files.save'), 'save in peer');
    expect(file(next).readAsBytesSync(), bytes('draft 🥝'));
    expect(file(from).existsSync(), isFalse);
    expect(index(), before);
    expect(peer(['ls-files', '--stage', '-z']), peerBefore);
  });
}
