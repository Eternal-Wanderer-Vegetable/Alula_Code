import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_reference_browser.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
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
  late Directory profile, root;
  late String base, head;
  String path(String name) => p.join(profile.path, name);
  const topic = 'refs/heads/topic/part';
  const remote = 'refs/remotes/origin/topic/part';
  const tag = 'refs/tags/release';
  String git(List<String> args, {String date = '2026-01-02T12:00:00Z'}) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Alice',
          '-c',
          'user.email=a@example.invalid',
          '-c',
          'commit.gpgSign=false',
          '-c',
          'tag.gpgSign=false',
          '-c',
          'core.autocrlf=false',
          ...args
        ],
        workingDirectory: root.path,
        stdoutEncoding: utf8,
        environment: {'GIT_AUTHOR_DATE': date, 'GIT_COMMITTER_DATE': date});
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return (result.stdout as String).trimRight();
  }

  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-refs-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(path('repo'))..createSync();
    git(['init', '-q', '-b', 'main']);
    final file = File(p.join(root.path, 'file.txt'))
      ..writeAsStringSync('\uFEFF👩‍💻 e\u0301\r\nfirst\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    base = git(['rev-parse', 'HEAD']);
    git(['branch', 'a']);
    git(['update-ref', remote, base]);
    git(['symbolic-ref', 'refs/remotes/origin/HEAD', remote]);
    file.writeAsStringSync('\uFEFF👩‍💻 e\u0301\r\nlast\r\n');
    git(['commit', '-qam', 'second 😀'], date: '2026-01-03T12:00:00Z');
    head = git(['rev-parse', 'HEAD']);
    git(['branch', 'topic/part']);
    git(['tag', 'alias']);
    git(['tag', '-a', 'release', '-m', 'annotated']);
  });
  test(
      'catalog keeps fully qualified names, sort, aliases, detached HEAD and both graph endpoints',
      () async {
    final reader = GitCommitDetails(GitCli(root: root.path));
    addTearDown(reader.close);
    final list = await reader.referenceCatalog();
    GitRefChoice item(String id) =>
        list.rows.singleWhere((r) => r.ref.id == id);
    expect(list.rows.where(list.isCurrent).single.name, 'main');
    expect(list.branch, 'main');
    expect(item(topic).ref.tip, head);
    expect(item(remote).ref.tip, base);
    expect(item(tag).ref.tip, head);
    expect(item(tag).summary?.subject, 'second 😀');
    expect(item('refs/tags/alias').summary, item(tag).summary);
    expect(list.group(GitRefKind.remote).single.name, 'origin/topic/part');
    expect(
        list.group(GitRefKind.local, folders: true).first.name, 'topic/part');
    expect(list.group(GitRefKind.local).first.name, 'main');
    expect(list.group(GitRefKind.local, alphabetical: true).first.name, 'a');
    final info = await reader.read(head);
    final comparison = await reader.compare(info, GitCompareAction.ref,
        ref: remote, expected: base, expectedTarget: item(tag).ref);
    expect(comparison.title, 'origin/topic/part ↔ release');
    expect((comparison.left, comparison.right), (base, head));
    expect(comparison.changes.files.single.path, 'file.txt');
    git(['tag', '-f', 'release', base]);
    await expectLater(
        reader.validateReferences(list, [item(tag)]), throwsA(isA<GitError>()));
    await expectLater(
        reader.compare(info, GitCompareAction.ref,
            ref: remote, expected: base, expectedTarget: item(tag).ref),
        throwsA(isA<GitError>()));
    git(['checkout', '--detach', '-q', head]);
    await expectLater(reader.validateReferences(list, [item(topic)]),
        throwsA(isA<GitError>()));
    final detached = await reader.referenceCatalog();
    expect(detached.head, head);
    expect(detached.branch, isNull);
    expect(detached.rows.where(detached.isCurrent), isEmpty);
    final other = Directory(path('other'));
    git(['clone', '-q', '--no-local', root.path, other.path]);
    final another = GitCommitDetails(GitCli(root: other.path));
    addTearDown(another.close);
    await expectLater(another.validateReferences(detached, detached.rows),
        throwsA(isA<GitError>()));
  });

  test(
      'checkout respects configured order, legacy values and detached exclusions',
      () {
    expect(GitRefKind.checkout(null), GitRefKind.values);
    expect(GitRefKind.checkout([]), GitRefKind.values);
    expect(GitRefKind.checkout('all'), GitRefKind.values);
    expect(GitRefKind.checkout('tags'), [GitRefKind.tags]);
    expect(GitRefKind.checkout(['tags', 'local', 'tags', 'bad']),
        [GitRefKind.tags, GitRefKind.local]);
    expect(GitRefKind.checkout(['remote', 'tags'], detached: true),
        [GitRefKind.remote]);
  });

  testWidgets(
      'repository menu copies, compares, filters checkout and retires on refresh',
      (tester) async {
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.checkoutType': ['remote'],
      'git.commitShortHashLength': 10,
      'git.showReferenceDetails': false,
    }));
    late CommandService commands;
    Finder key<T>(T value) => find.byKey(ValueKey<T>(value));
    Future<void> wait(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 35)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('timeout $label');
    }

    Future<void> until(Finder f) =>
        wait(() => f.evaluate().isNotEmpty, f.describeMatch(Plurality.one));
    Future<void> tap(Finder f) async {
      await until(f);
      await tester.ensureVisible(f);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(f);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 120));
    }

    Future<void> action(String id, String label) async {
      final menu = key(('git-ref-menu', id));
      if (menu.evaluate().isEmpty) {
        final list = find.descendant(
            of: key('git-reference-browser'), matching: find.byType(ListView));
        await tester.scrollUntilVisible(menu.hitTestable(), 60,
            scrollable:
                find.descendant(of: list, matching: find.byType(Scrollable)));
      }
      await tap(menu);
      await tap(find.text(label).last);
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await commands.execute('workbench.view.scm');
    await tap(key('git-browse-references'));
    await until(key('git-ref-head'));
    expect(tester.widget<Text>(key('git-ref-head')).data, 'main');
    for (final id in gitReferenceCommands.keys) {
      expect(commands.registry.byId(id)?.showInPalette, isFalse);
    }
    await action(topic, '复制分支名称');
    await wait(() => copied.isNotEmpty, 'branch');
    await action(tag, '复制标签名称');
    await wait(() => copied.length == 2, 'tag');
    await action(tag, '复制提交哈希');
    await wait(() => copied.length == 3, 'hash');
    expect(copied, ['topic/part', 'release', head]);

    await tap(key('git-ref-picker'));
    await until(key('quick-input'));
    final picker = key('quick-input');
    expect(
        find.descendant(of: picker, matching: find.textContaining('release')),
        findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(key('git-ref-selected'));
    expect(tester.widget<SelectableText>(key('git-ref-selected')).data,
        contains(remote));
    await action(tag, '与引用比较…');
    await until(picker);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 500));
    expect(key('git-details'), findsNothing);
    expect(key('git-ref-selected'), findsNothing);
    await action(tag, '与引用比较…');
    await until(picker);
    await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)),
        'origin/topic');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(key('git-compare-left'));
    expect(tester.widget<SelectableText>(key('git-compare-left')).data,
        contains(base));
    expect(tester.widget<SelectableText>(key('git-compare-right')).data,
        contains(head));
    expect(find.text('origin/topic/part ↔ release'), findsOneWidget);
    await tap(key('git-details-close'));
    await tester.pump(const Duration(milliseconds: 400));
    git(['update-ref', remote, head]);
    await action(remote, '复制提交哈希');
    await until(key('git-ref-error'));
    expect(copied, hasLength(3));
    unawaited(commands.execute('git.refresh'));
    await until(find.textContaining('仓库已变化'));
    expect(key(('git-ref', topic)), findsNothing);
    await tap(key('git-ref-close'));
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['status', '--porcelain']), isEmpty);
  });
}
