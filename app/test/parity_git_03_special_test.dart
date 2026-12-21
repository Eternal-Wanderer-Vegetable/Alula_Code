import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/git/git_diff_patch_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const source = 'src/原 file.txt', target = 'dst/新 😀.txt';
final initial = utf8.encode('\uFEFF👩‍💻 e\u0301\r\n${'same\r\n' * 16}');
final edited = [...initial, ...utf8.encode('edit\r\n')];

class _Repo {
  _Repo(Directory profile)
      : root = Directory(p.join(profile.path, 'repo'))..createSync() {
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    file('.gitattributes').writeAsStringSync('*.bin binary\n');
    file(source)
      ..createSync(recursive: true)
      ..writeAsBytesSync(initial);
    file(target).parent.createSync();
    file('data.bin').writeAsBytesSync([1, 0, 255, 7]);
    file('empty.bin').writeAsBytesSync([2, 3, 0]);
    file('Case.txt').writeAsStringSync('keep\r\n');
    file('neighbor.txt').writeAsStringSync('base\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'base']);
    git(['mv', '--', source, target]);
    file(target).writeAsBytesSync(edited);
    file('data.bin').writeAsBytesSync([5, 0, 255, 42]);
    file('empty.bin').writeAsBytesSync([]);
    file('neighbor.txt').writeAsStringSync('untouched\r\n');
  }
  final Directory root;
  File file(String name) => File(p.join(root.path, name));
  List<int> git(List<String> args) {
    final r = Process.runSync('git', ['--literal-pathspecs', ...args],
        workingDirectory: root.path, stdoutEncoding: null);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    return r.stdout as List<int>;
  }

  List<int> get index => git(['ls-files', '--stage', '-z']);
  void check(String name, List<int>? bytes) {
    final files = git(['ls-files', '-z', '--', name]);
    if (bytes == null) {
      expect(files, isEmpty);
    } else {
      expect(files, utf8.encode('$name\u0000'));
      expect(git(['show', ':$name']), bytes);
      expect(git(['rev-parse', ':$name']), git(['hash-object', '--', name]),
          reason: 'disk and index OID for $name');
    }
  }
}

void main() {
  setUpAll(mockNativeDragDrop);

  test('only the side reporting a rename binds its source, never a copy', () {
    for (final xy in ['RM', ' R', 'C ', ' M']) {
      final entry =
          GitStatusEntry(x: xy[0], y: xy[1], path: target, origPath: source);
      expect(entry.pathsForSide(staged: true),
          xy[0] == 'R' ? [source, target] : [target]);
      expect(entry.pathsForSide(staged: false),
          xy[1] == 'R' ? [source, target] : [target]);
    }
    expect(
        () => const GitStatusEntry(x: 'R', y: ' ', path: target)
            .pathsForSide(staged: true),
        throwsA(isA<GitError>()));
  });

  test(
      'a locked rename, directory substitution on either side and case-only rename preserve worktree bytes',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-pair-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Repo(profile);
    final cli = GitCli(root: repo.root.path);
    final pair = (await cli.status(expandUntracked: true))
        .singleWhere((e) => e.path == target)
        .pathsForSide(staged: true);
    final initialIndex = repo.index;
    final lock = repo.file('.git/index.lock')..writeAsStringSync('fixture');
    await expectLater(
        cli.unstage(pair),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'reason', 'indexLocked')
            .having((e) => e.retryStamp, 'unsafe single path retry', isNull)));
    expect(lock.readAsStringSync(), 'fixture');
    lock.deleteSync();
    expect(repo.index, initialIndex);
    expect(repo.file(target).readAsBytesSync(), edited);
    final changed = throwsA(
        isA<GitRunFailure>().having((e) => e.status, 'reason', 'writeChanged'));
    for (final name in [source, target]) {
      if (name == target) repo.file(target).deleteSync();
      final child = repo.file('$name/neighbor')
        ..createSync(recursive: true)
        ..writeAsStringSync('local');
      await expectLater(cli.unstage(pair), changed);
      await expectLater(cli.stage(pair), changed);
      expect(repo.index, initialIndex);
      expect(child.readAsStringSync(), 'local');
      child.deleteSync();
      child.parent.deleteSync();
    }
    repo.file(target).writeAsBytesSync(edited);
    repo.git(['mv', '--', 'Case.txt', 'case.txt']);
    final rename =
        (await cli.status()).singleWhere((e) => e.path == 'case.txt');
    expect(rename.pathsForSide(staged: true), ['Case.txt', 'case.txt']);
    await cli.unstage(rename.pathsForSide(staged: true));
    expect(repo.git(['ls-files', '-z', '--', 'Case.txt', 'case.txt']),
        utf8.encode('Case.txt\u0000'));
    expect(repo.file('case.txt').readAsBytesSync(), utf8.encode('keep\r\n'));
    expect(repo.index, initialIndex);
  });

  testWidgets(
      'real rename pairs follow scoped similarity, exact group writes and binary diffs',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-special-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Repo(profile);
    tester.view.physicalSize = const Size(1600, 1150);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    void settings(int threshold) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          'git.similarityThreshold': threshold,
        }));
    settings(50);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: repo.root.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    Finder key(String id) => find.byKey(ValueKey(id));
    bool visible(String id) => key(id).evaluate().isNotEmpty;
    int version() => commands.context['git.statusVersion'] as int? ?? 0;
    Future<void> until(bool Function() done, String label) async {
      for (var i = 0; i < 300; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('timeout $label');
    }

    Future<void> button(String id) async {
      final old = version();
      await tester.tap(key(id));
      await until(() => version() > old, id);
      await tester.pumpAndSettle();
    }

    String? code(String name) {
      final finder = find.byType(GitChangesList);
      if (finder.evaluate().isEmpty) return null;
      final entries = tester.widget<GitChangesList>(finder).entries;
      final e = entries.where((e) => e.path == name).firstOrNull;
      return e == null ? null : e.x + e.y;
    }

    final head = repo.git(['rev-parse', 'HEAD']);
    final original = repo.git(['rev-parse', 'HEAD:$source']);
    await until(() => code(target) == 'RM', 'initial');
    expect(repo.git(['rev-parse', ':$target']), original);
    await tester.tap(key('git-w-$target'));
    await until(() => find.byType(GitDiffPatchView).evaluate().isNotEmpty,
        'worktree patch');
    expect(tester.widget<GitDiffPatchView>(find.byType(GitDiffPatchView)).patch,
        contains('+edit'));
    await button('git-action-w-$target');
    expect(code(target), 'R ');
    repo.check(target, edited);
    repo.check(source, null);
    // The worktree now matches the index, so there is no patch widget
    // until a new resource with differences has finished loading.
    await until(() => find.text('没有文本差异').evaluate().isNotEmpty,
        'refreshed worktree matches index');
    final stagedIndex = repo.index;
    settings(100);
    await until(() => code(target) == 'A ' && code(source) == 'D ',
        '100% separates names');
    expect(repo.index, stagedIndex);
    settings(0);
    await until(() => code(target) == 'R ', 'default threshold');
    await tester.tap(key('git-s-$target'));
    await until(
        () => tester
            .widgetList<GitDiffPatchView>(find.byType(GitDiffPatchView))
            .any((view) => view.patch.contains('rename from')),
        'rename patch');
    await button('git-action-s-$target');
    expect(repo.git(['rev-parse', ':$source']), original);
    repo.check(target, null);
    expect(code(source), ' D');
    expect(code(target), '??');
    expect(repo.file(target).readAsBytesSync(), edited);
    expect(repo.file(source).existsSync(), isFalse);
    repo.git(['add', '-N', '--', target]);
    unawaited(commands.execute('git.refresh'));
    await until(() => code(target) == ' R', 'intent');
    await button('git-action-w-$target');
    expect(code(target), 'R ');
    repo.check(source, null);
    repo.check(target, edited);
    await tester.tap(key('git-w-data.bin'));
    await until(() => visible('git-diff-binary'), 'binary');
    await tester.pumpAndSettle();
    expect(find.byType(GitDiffPatchView), findsNothing);
    expect(visible('git-diff-next-change'), isFalse);
    expect(commands.context['gitDiffNavigationAvailable'], isFalse);
    for (final name in ['data.bin', 'empty.bin']) {
      final bytes = repo.file(name).readAsBytesSync();
      await button('git-action-w-$name');
      repo.check(name, bytes);
      await tester.tap(key('git-s-$name'));
      await until(() => find.text('$name（暂存区）').evaluate().isNotEmpty, name);
      expect(visible('git-diff-binary'), isTrue);
      await button('git-action-s-$name');
      expect(repo.git(['rev-parse', ':$name']),
          repo.git(['rev-parse', 'HEAD:$name']));
      expect(repo.file(name).readAsBytesSync(), bytes);
    }
    await button('scm-inline-git.unstageAll');
    expect(repo.git(['rev-parse', ':$source']), original);
    repo.check(target, null);
    expect(repo.file(target).readAsBytesSync(), edited);
    expect(repo.git(['rev-parse', 'HEAD']), head);
    expect(repo.file('neighbor.txt').readAsStringSync(), 'untouched\r\n');
    expect(repo.git(['rev-parse', ':neighbor.txt']),
        repo.git(['rev-parse', 'HEAD:neighbor.txt']));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
