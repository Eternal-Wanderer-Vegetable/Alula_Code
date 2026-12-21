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
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const name = '-中 😀 [ab].txt', other = '-中 😀 a.txt';
const base = '\ufeffbase 👩‍💻 e\u0301\r\n';
const edit = '\ufeffworking 👩‍💻 e\u0301\r\n';

class _Repo {
  _Repo(Directory profile)
      : root = Directory(p.join(profile.path, 'repo'))..createSync() {
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    file(name).writeAsStringSync(base);
    file(other).writeAsStringSync(base);
  }

  final Directory root;
  File file(String path) => File(p.join(root.path, path));
  List<int> git(List<String> args) {
    final result = Process.runSync('git', ['--literal-pathspecs', ...args],
        workingDirectory: root.path, stdoutEncoding: null);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return result.stdout as List<int>;
  }

  void index(String path, String? text) {
    final files = git(['ls-files', '-z', '--', path]);
    if (text == null) {
      expect(files, isEmpty);
    } else {
      expect(files, utf8.encode('$path\u0000'));
      expect(git(['show', ':$path']), utf8.encode(text));
    }
  }
}

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets('retired inline actions cannot write the same path in a new root',
      (tester) async {
    final calls = <String>[];
    Future<void> show(String root) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: GitChangesList(
            repository: root,
            entries: const [GitStatusEntry(x: 'M', y: 'M', path: name)],
            onStage: (path) async {
              calls.add('stage $root');
            },
            onUnstage: (path) async {
              calls.add('unstage $root');
            },
            onOpen: (_, {required staged, required preserveFocus}) async {},
          )),
        ));
    await show('left');
    IconButton button(String side) => tester
        .widget<IconButton>(find.byKey(ValueKey('git-action-$side-$name')));
    final old = [button('w'), button('s')];
    await show('right');
    for (final action in old) {
      action.onPressed!();
    }
    expect(calls, isEmpty);
    button('s').onPressed!();
    expect(calls, ['unstage right']);
  });

  test('custom runner uses literal pathspecs for both index writes', () async {
    final profile = Directory.systemTemp.createTempSync('alula-literal-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Repo(profile);
    final cli = GitCli(root: repo.root.path, runner: processRunnerUtf8);
    await cli.stage([name]);
    repo.index(name, base);
    repo.index(other, null);
    await cli.stage([other]);
    repo.file(name).writeAsStringSync(edit);
    await cli.unstage([name]);
    repo.index(name, null);
    repo.index(other, base);
    expect(repo.file(name).readAsBytesSync(), utf8.encode(edit));
  });

  test(
      'locked unborn index and a replacement directory never expand a file write',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-file-lock-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Repo(profile);
    final cli = GitCli(root: repo.root.path);
    await cli.stage([name]);
    repo.file(name).writeAsStringSync(edit);
    final lock = repo.file('.git/index.lock')..writeAsStringSync('held');
    late String stamp;
    try {
      await cli.unstage([name]);
      fail('lock ignored');
    } on GitError catch (e) {
      expect(e.diagnostic, 'indexLocked');
      stamp = e.retryStamp!;
    }
    expect(lock.readAsStringSync(), 'held');
    lock.deleteSync();
    repo.index(name, base);
    repo.index(other, null);
    final changed = throwsA(
        isA<GitRunFailure>().having((e) => e.status, 'status', 'writeChanged'));
    repo.file(name).writeAsStringSync('external');
    await expectLater(cli.unstage([name], retryStamp: stamp), changed);
    repo.file(name).deleteSync();
    final child = repo.file('$name/child')
      ..createSync(recursive: true)
      ..writeAsStringSync('nested');
    final before = repo.git(['ls-files', '--stage', '-z']);
    await expectLater(cli.stage([name]), changed);
    await expectLater(cli.unstage([name]), changed);
    expect(repo.git(['ls-files', '--stage', '-z']), before);
    expect(child.readAsStringSync(), 'nested');
  });

  testWidgets(
      'SCM checks the selected side, exact index blob and disk across HEAD creation and deletion',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-git-file-');
    String path(String name) => p.join(profile.path, name);
    final repo = _Repo(profile);
    tester.view.physicalSize = const Size(1550, 1050);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.untrackedChanges': 'separate',
    }));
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
    int version() => commands.context['git.statusVersion'] as int? ?? 0;
    String? status() {
      if (find.byType(GitChangesList).evaluate().isEmpty) return null;
      final list = tester.widget<GitChangesList>(find.byType(GitChangesList));
      return list.entries
          .where((e) => e.path == name)
          .map((e) => e.x + e.y)
          .join(',');
    }

    Future<void> wait(String xy, [int previous = 0]) async {
      for (var i = 0; i < 300; i++) {
        if (version() > previous && status() == xy) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('expected $xy, got ${status()} at ${version()}');
    }

    Future<void> refresh(String xy) async {
      final previous = version();
      unawaited(commands.execute('git.refresh'));
      await wait(xy, previous);
    }

    Future<void> act(String side, String xy) async {
      final previous = version();
      await tester.tap(key('git-action-$side-$name'));
      await wait(xy, previous);
    }

    void check(String groups, String? staged, String? disk, String? neighbor) {
      for (final group in ['s', 'w', 'u']) {
        expect(key('git-$group-$name'),
            groups.contains(group) ? findsOneWidget : findsNothing);
      }
      repo.index(name, staged);
      repo.index(other, neighbor);
      if (disk == null) {
        expect(repo.file(name).existsSync(), isFalse);
      } else {
        expect(repo.file(name).readAsBytesSync(), utf8.encode(disk));
      }
    }

    final doc = repo.file(name);
    await wait('??');
    await act('u', 'A ');
    check('s', base, base, null);
    doc.writeAsStringSync(edit);
    await refresh('AM');
    check('sw', base, edit, null);
    await act('s', '??');
    check('u', null, edit, null);
    doc.writeAsStringSync(base);
    repo.git(['add', '.']);
    repo.git(['commit', '-qm', 'base']);
    final head = repo.git(['rev-parse', 'HEAD']);
    repo.file(other).writeAsStringSync('neighbor\r\n');
    const staged = 'staged\r\n';
    doc.writeAsStringSync(staged);
    await refresh(' M');
    await act('w', 'M ');
    check('s', staged, staged, base);
    doc.writeAsStringSync(edit);
    await refresh('MM');
    check('sw', staged, edit, base);
    await act('s', ' M');
    check('w', base, edit, base);
    doc.deleteSync();
    await refresh(' D');
    await act('w', 'D ');
    check('s', null, null, base);
    doc.writeAsStringSync(edit);
    await refresh('D ,??');
    check('su', null, edit, base);
    await act('s', ' M');
    check('w', base, edit, base);

    // External deletion after the menu opens, without a watcher refresh.
    await tester.tap(key('git-w-$name'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    doc.deleteSync();
    final previous = version();
    await tester.tap(key('scm-context-stage'));
    await wait(' D', previous);
    check('w', base, null, base);
    expect(repo.git(['rev-parse', 'HEAD']), head);
    expect(repo.file(other).readAsStringSync(), 'neighbor\r\n');
  });
}
