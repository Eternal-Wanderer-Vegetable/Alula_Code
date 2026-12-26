import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart' show GitRunFailure;
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_working_sets.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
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
  late GitCli cli;
  late GitCommitDetails reader;
  late String first, last;
  late File file;
  String path(String name) => p.join(profile.path, name);
  String git(List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Alice',
          '-c',
          'user.email=a@example.invalid',
          '-c',
          'commit.gpgsign=false',
          '-c',
          'tag.gpgSign=false',
          '-c',
          'core.autocrlf=false',
          ...args
        ],
        workingDirectory: root.path,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return (result.stdout as String).trimRight();
  }

  const remote = 'refs/remotes/origin/topic/part';
  const tag = 'refs/tags/release';
  String branch() =>
      git(['symbolic-ref', 'HEAD']).substring('refs/heads/'.length);
  String head() => git(['rev-parse', 'HEAD']);
  String branches() =>
      git(['for-each-ref', '--format=%(refname) %(objectname)', 'refs/heads']);
  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-branch-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(path('repo'))..createSync();
    git(['init', '-q', '-b', 'main']);
    file = File(p.join(root.path, '中文 😀.txt'))
      ..writeAsStringSync('\uFEFFfirst 👩‍💻\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    first = head();
    git(['remote', 'add', 'origin', path('local.git')]);
    git(['update-ref', remote, first]);
    git(['tag', '-a', 'release', '-m', 'tag']);
    file.writeAsStringSync('\uFEFFlast 👩‍💻\r\n');
    git(['commit', '-qam', 'last']);
    last = head();
    git(['branch', 'older', first]);
    cli = GitCli(root: root.path);
    reader = GitCommitDetails(cli);
    addTearDown(reader.close);
  });

  Future<GitCheckout> plan(String id, {bool detached = false}) async =>
      GitCheckout.resolve(await reader.referenceCatalog(), id,
          detached: detached);
  Future<void> select(String id, {bool detached = false}) async =>
      cli.checkout(await plan(id, detached: detached), current: () => true);

  test(
      'local, annotated tag, detached commit, first remote and existing tracking branch',
      () async {
    final extra = File(p.join(root.path, 'notes.txt'))
      ..writeAsStringSync('keep');
    await select('older');
    expect(branch(), 'older');
    expect(head(), first);
    expect(extra.readAsStringSync(), 'keep');
    await select(tag);
    expect(await cli.currentBranch(), 'HEAD');
    expect(head(), first);
    await select(last);
    expect(await cli.currentBranch(), 'HEAD');
    expect(head(), last);
    await select(remote);
    expect(branch(), 'topic/part');
    expect(head(), first);
    expect(git(['rev-parse', '--symbolic-full-name', '@{u}']), remote);
    git(['branch', '-m', 'renamed']);
    await select('main');
    git(['update-ref', remote, last]);
    await select(remote);
    expect(branch(), 'renamed');
    expect(head(), first);
    await select(remote, detached: true);
    expect(await cli.currentBranch(), 'HEAD');
    expect(head(), last);
    expect(extra.readAsStringSync(), 'keep');
  });

  test('losing a nested repository never switches its parent', () async {
    final nested = p.join(root.path, 'nested');
    git(['clone', '-q', '--no-local', root.path, nested]);
    final child = GitCli(root: nested);
    final owner = GitCommitDetails(child);
    addTearDown(owner.close);
    final chosen = GitCheckout.commit(await owner.referenceCatalog(), first);
    Directory(p.join(nested, '.git')).renameSync(path('moved.git'));
    await expectLater(
        child.checkout(chosen, current: () => true),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'writeChanged')));
    expect(branch(), 'main');
    expect(head(), last);
    expect(file.readAsStringSync(), 'last 👩‍💻\r\n');
  });

  test(
      'dirty carry, overwrite refusal, stale command, ambiguous name and occupied worktree',
      () async {
    final occupied = path('another');
    git(['worktree', 'add', '-q', occupied, 'older']);
    await expectLater(select('older'),
        throwsA(predicate((e) => e.toString().contains('其他工作树'))));
    expect(branch(), 'main');
    git(['worktree', 'remove', occupied]);
    git(['branch', 'release']);
    await expectLater(plan('release'), throwsA(isA<GitError>()));
    final stale = await plan(tag);
    git(['tag', '-f', 'release', last]);
    await expectLater(
        cli.checkout(stale, current: () => true), throwsA(isA<GitError>()));
    await expectLater(cli.checkout(await plan('older'), current: () => false),
        throwsA(isA<GitError>()));
    expect(branch(), 'main');
    file.writeAsStringSync('dirty 👩‍💻');
    await select('refs/heads/release');
    expect(branch(), 'release');
    expect(await cli.currentBranch(), 'release');
    expect(file.readAsStringSync(), 'dirty 👩‍💻');
    final index = git(['ls-files', '--stage']), refs = branches();
    await expectLater(select('older'), throwsA(isA<GitError>()));
    expect(branch(), 'release');
    expect(head(), last);
    expect(branches(), refs);
    expect(file.readAsStringSync(), 'dirty 👩‍💻');
    expect(git(['ls-files', '--stage']), index);
    file.writeAsStringSync('\uFEFFlast 👩‍💻\r\n');
    await select('older');
    expect(branch(), 'older');
  });

  test(
      'working sets keep relative scope and bounded journal without buffer contents',
      () {
    final sets = GitWorkingSets();
    final tab = (path: file.path, group: 'editor', active: true);
    for (var i = 0; i < 34; i++) {
      sets.save(root.path, 'branch$i', List.filled(72, tab));
    }
    sets.save(root.path, 'bad',
        [(path: path('unrelated'), group: 'editor', active: false)]);
    final restored = GitWorkingSets()
      ..restore(jsonDecode(jsonEncode(sets.encode())));
    expect(restored.encode(), hasLength(GitWorkingSets.capacity));
    expect(restored.read(root.path, 'branch0'), isNull);
    expect(restored.read(root.path, 'branch33'),
        hasLength(GitWorkingSets.maxTabs));
    expect(restored.read(root.path, 'bad'), isEmpty);
    expect(restored.read(profile.path, 'branch33'), isNull);
    restored.clear();
    expect(restored.encode(), isEmpty);
  });

  testWidgets(
      'checkout status picker, working set restore, graph cancel and dirty buffer retention',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'scm.workingSets.enabled': true,
      'scm.workingSets.default': 'empty',
      'git.checkoutType': ['local']
    }));
    late CommandService commands;
    Finder key<T>(T value) => find.byKey(ValueKey<T>(value));
    Future<void> until(Finder f, {bool visible = true}) async {
      for (var i = 0; i < 300; i++) {
        if (f.evaluate().isNotEmpty == visible) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 90));
      }
      fail('timeout ${f.describeMatch(Plurality.one)} visible=$visible');
    }

    Future<void> tap(Finder f, {int buttons = kPrimaryButton}) async {
      await until(f);
      await tester.ensureVisible(f);
      await tester.tap(f, buttons: buttons);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    SessionStore(path: path('session.json')).save({
      'v': 1,
      'focused': 'editor',
      'workspace': root.path,
      'workbench.editor.useModal': 'off',
      'groups': [
        {
          'region': 'editor',
          'active': 10,
          'docs': [
            {'id': 10, 'path': file.path}
          ]
        }
      ]
    });
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            autoLsp: false,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (s) => commands = s)));
    await tester.pump(const Duration(milliseconds: 500));

    final editor = key('rust-bounded-text-input');
    await until(editor);
    String content() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document
        .resync()
        .content;
    expect(content(), contains('last'));
    final status = key('git-status-branch');
    await tap(status);
    final picker = key('quick-input');
    await until(picker);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)), 'older');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(find.text(' older'));
    if (editor.evaluate().isNotEmpty) {
      expect(content(), startsWith('// Alula Code'));
    }
    await commands.execute('workbench.view.scm');
    Finder active(String name) => find.descendant(
        of: key('git-browse-references'), matching: find.text(name));
    // SCM publishes the branch title before the graph has mounted and
    // possibly while a previous checkout is still refreshing its snapshot.
    Future<void> showHistory(String name, List<String> commits) async {
      final header = key('git-graph-header');
      final retry = find.descendant(
          of: key('git-graph-more'), matching: find.text('加载失败，重试'));
      bool visible(Finder f) => f.evaluate().isNotEmpty;
      bool ready() =>
          visible(active(name)) &&
          visible(header) &&
          commands.context['git.head'] == commits.first &&
          commands.context['git.statusPending'] != true;
      var refreshed = false;
      var retried = false;
      for (var i = 0; i < 300; i++) {
        if (ready()) {
          if (!refreshed) {
            expect(await commands.execute('workbench.scm.action.graph.refresh'),
                CommandExecutionStatus.executed);
            refreshed = true;
          } else if (commits.every((id) => visible(key('git-graph-$id')))) {
            expect(head(), commits.first);
            return;
          } else if (!retried && visible(retry)) {
            retried = true;
            await tester.tap(retry);
          }
        }
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 90));
      }
      fail('history $name $commits, head=${commands.context['git.head']}, '
          'pending=${commands.context['git.statusPending']}, '
          'header=${visible(header)}, refreshed=$refreshed, retried=$retried, '
          'loading=${visible(key('git-graph-loading'))}, '
          'empty=${visible(key('git-graph-empty'))}, failure=${visible(retry)}');
    }

    await until(active('older'));
    expect(head(), first);
    await showHistory('older', [first]);

    // The reference title can change before checkout finishes restoring
    // editors and refreshing the repository. Pump both real Git and frames.
    CommandExecutionStatus? checkout;
    final pending = commands
        .execute('git.checkout', arguments: 'main')
        .then((value) => checkout = value);
    for (var i = 0; i < 300 && checkout == null; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 90));
    }
    expect(checkout, CommandExecutionStatus.executed);
    await pending;
    await until(editor);
    await until(active('main'));
    expect(content(), contains('last'));
    expect(head(), last);
    // Request history for the restored root before editing. The parent
    // alone could still be a row from the single-commit older branch.
    await showHistory('main', [last, first]);
    await tester.enterText(editor, 'dirty 👩‍💻');
    await tester.pump(const Duration(milliseconds: 500));
    final doc = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;
    await tap(key('git-graph-$first'), buttons: kSecondaryMouseButton);
    await tap(find.text('游离检出此提交'));
    await until(key('git-checkout-keep'));
    await tester.pump(const Duration(milliseconds: 400));
    await tap(find.text('取消'));
    expect(branch(), 'main');
    expect(head(), last);
    expect(doc.resync().content, 'dirty 👩‍💻');
    await tap(key('git-browse-references'));
    await tap(key(('git-ref-menu', tag)));
    await tap(find.text('游离检出'));
    await until(key('git-checkout-keep'));
    await tester.pump(const Duration(milliseconds: 400));
    await tap(key('git-checkout-keep'));
    await until(active('HEAD'));
    expect(head(), first);
    expect(doc.resync().content, 'dirty 👩‍💻');
    expect(file.readAsStringSync(), 'first 👩‍💻\r\n');
    expect(editor, findsOneWidget);
  });
}
