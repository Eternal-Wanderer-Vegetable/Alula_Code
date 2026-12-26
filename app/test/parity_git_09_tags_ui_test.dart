import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_graph_layout.dart';
import 'package:alula_app/git/git_graph_pane.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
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

void main() {
  setUpAll(mockNativeDragDrop);
  late Directory profile, root;
  late String first, head;
  late CommandService commands;
  late WidgetTester tester;
  const existing = 'refs/tags/existing';
  String path(String name) => p.join(profile.path, name);
  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root.path, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return (result.stdout as String).trimRight();
  }

  String tags() =>
      git(['for-each-ref', '--format=%(refname) %(objectname)', 'refs/tags']);
  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-tags-ui-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(path('repo'))..createSync();
    git(['init', '-q', '-b', 'main']);
    for (final option in {
      'user.name': 'Alice',
      'user.email': 'alice@example.invalid',
      'commit.gpgSign': 'false',
      'tag.gpgSign': 'false',
    }.entries) {
      git(['config', '--local', option.key, option.value]);
    }
    final file = File(p.join(root.path, 'file.txt'))
      ..writeAsStringSync('one\n');
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    first = git(['rev-parse', 'HEAD']);
    file.writeAsStringSync('two\n');
    git(['commit', '-qam', 'second']);
    head = git(['rev-parse', 'HEAD']);
    git(['tag', 'existing']);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.checkoutType': ['local'],
    }));
  });

  Finder key<T>(T value) => find.byKey(ValueKey<T>(value));
  Future<void> wait(bool Function() done, String label) async {
    for (var i = 0; i < 300; i++) {
      if (done()) return;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 90));
    }
    final messages = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .where((s) => s.contains('标签') || s.contains('仓库'));
    fail('timeout $label. ${messages.join(' | ')}');
  }

  Future<void> until(Finder f) =>
      wait(() => f.evaluate().isNotEmpty, f.describeMatch(Plurality.one));
  Future<void> tap(Finder f, {int buttons = kPrimaryButton}) async {
    await until(f);
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(f, buttons: buttons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> open(WidgetTester owner) async {
    tester = owner;
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
    });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (service) => commands = service)));
    await tester.pump(const Duration(milliseconds: 500));
    await commands.execute('workbench.view.scm');
    await until(key('git-graph-$head'));
  }

  Future<void> fill(String name, {String? message}) async {
    final field = key('git-tag-name');
    await until(field);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(field, name);
    if (message != null) {
      await tester.enterText(key('git-tag-message'), message);
    }
    await tester.pump();
  }

  // A missing graph row during a refresh is not evidence that a label was removed.
  Future<void> label(String commit, String ref, {bool present = true}) => wait(
      () => tester
          .widgetList<CustomPaint>(find.descendant(
              of: key('git-graph-$commit'), matching: find.byType(CustomPaint)))
          .map((paint) => paint.painter)
          .whereType<GitGraphPainter>()
          .any((painter) => painter.row.commit.refs.contains(ref) == present),
      '$ref on $commit (present=$present)');

  Future<void> write(Finder button) async {
    final graph = tester.widget<GitGraphPane>(find.byType(GitGraphPane));
    final output = graph.repository.output!;
    final start = output.rows.lastOrNull?.sequence ?? 0;
    writes() => output.rows.where((r) =>
        r.sequence > start &&
        (r.command == 'tag' || r.command == 'update-ref'));
    await tap(button);
    await wait(() => writes().isNotEmpty && graph.isWriting?.call() != true,
        'tag write completion');
    for (final row in writes()) {
      expect(row.exitCode, 0, reason: row.text);
    }
  }

  testWidgets(
      'the create command makes a lightweight tag at HEAD and refreshes references',
      (owner) async {
    await open(owner);
    var finished = false;
    final action = commands.execute('git.createTag').whenComplete(() {
      finished = true;
    });
    await fill('new label');
    await tap(key('git-tag-create'));
    await wait(() => finished, 'create command');
    expect(await action, CommandExecutionStatus.executed);
    const ref = 'refs/tags/new-label';
    expect(git(['cat-file', '-t', ref]), 'commit');
    expect(git(['rev-parse', ref]), head);
    await tap(key('git-browse-references'));
    await until(key(('git-ref', ref)));
    expect(find.text('new-label'), findsWidgets);
    await tap(key('git-ref-close'));
  });

  testWidgets('the graph attaches an annotation to the selected history commit',
      (owner) async {
    await open(owner);
    await tap(key('git-graph-$first'), buttons: kSecondaryMouseButton);
    await tap(find.text('在此提交创建标签…'));
    const message = '版本说明 👩‍💻';
    await fill('archive', message: message);
    await write(key('git-tag-create'));
    const ref = 'refs/tags/archive';
    await label(first, ref);
    expect(git(['cat-file', '-t', ref]), 'tag');
    expect(git(['rev-parse', '$ref^{commit}']), first);
    expect(git(['for-each-ref', '--format=%(contents)', ref]), message);
    expect(git(['rev-parse', 'HEAD']), head);
  });

  testWidgets(
      'the repository browser can cancel creation and confirm local deletion',
      (owner) async {
    await open(owner);
    final original = tags();
    await tap(key('git-browse-references'));
    await until(key('git-ref-head'));
    await tap(key('git-ref-create-tag'));
    await fill('cancelled');
    await tap(find.text('取消'));
    expect(tags(), original);
    Future<void> requestDelete() async {
      await tap(key('git-browse-references'));
      await tap(key(('git-ref-menu', existing)));
      await tap(find.text('删除标签…'));
      await until(key('git-tag-delete-accept'));
    }

    await requestDelete();
    await tap(find.text('取消'));
    expect(tags(), original);
    await requestDelete();
    await write(key('git-tag-delete-accept'));
    await label(head, existing, present: false);
    expect(tags(), isEmpty);
  });

  testWidgets(
      'the delete picker shows only tags and cancellation preserves them',
      (owner) async {
    git(['branch', '--no-track', 'topic']);
    git(['update-ref', 'refs/remotes/origin/demo', first]);
    await open(owner);
    final original = tags();
    var finished = false;
    final action = commands.execute('git.deleteTag').whenComplete(() {
      finished = true;
    });
    await until(key('qi-existing'));
    for (final branch in ['main', 'topic', 'origin/demo']) {
      expect(key('qi-$branch'), findsNothing);
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait(() => finished && key('quick-input').evaluate().isEmpty,
        'picker cancellation');
    expect(await action, CommandExecutionStatus.executed);
    expect(tags(), original);
  });

  testWidgets('the graph deletes a tag directly and drops its decoration',
      (owner) async {
    await open(owner);
    await label(head, existing);
    await tap(key('git-graph-$head'), buttons: kSecondaryMouseButton);
    await write(find.text('删除标签 existing'));
    await label(head, existing, present: false);
    expect(tags(), isEmpty);
    expect(git(['symbolic-ref', 'HEAD']), 'refs/heads/main');
  });
}
