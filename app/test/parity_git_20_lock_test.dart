import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/git/git_cli.dart';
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

const _disk = '\ufeffdisk 👩‍💻 e\u0301\r\n';

class _Repo {
  _Repo(Directory profile, this.name)
      : root = Directory(p.join(profile.path, '仓库 😀'))..createSync() {
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    doc.writeAsStringSync('base\n');
    git(['add', '--', name]);
    git(['commit', '-qm', 'base']);
    doc.writeAsStringSync(_disk);
  }
  final String name;
  final Directory root;
  File get doc => File(p.join(root.path, name));
  File metadata(String name) => File(p.join(root.path, '.git', name));
  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root.path, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return result.stdout as String;
  }

  String get head => git(['rev-parse', 'HEAD']).trim();
  String get index => git(['ls-files', '-s']);
  List<int> get staged {
    final result = Process.runSync('git', ['show', ':$name'],
        workingDirectory: root.path, stdoutEncoding: null);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return result.stdout as List<int>;
  }

  File hold(String name) => metadata(name)
    ..createSync(exclusive: true)
    ..writeAsStringSync('fixture-owned');
  void release(File file) {
    expect(file.readAsStringSync(), 'fixture-owned');
    file.deleteSync();
  }
}

void main() {
  setUpAll(mockNativeDragDrop);

  test('retry verifies external writes, operation and bytes before dispatch',
      () async {
    final profile = Directory.systemTemp.createTempSync('alula-lock-');
    addTearDown(() => profile.deleteSync(recursive: true));
    final repo = _Repo(profile, '-中文 👩‍💻 e\u0301.txt');
    final git = GitCli(root: repo.root.path);
    final paths = [repo.name];
    Future<String> failLocked(Future<void> Function() write) async {
      final lock = repo.hold('index.lock');
      final before = repo.metadata('index').readAsBytesSync();
      try {
        await write();
        fail('unexpected write');
      } on GitError catch (e) {
        expect(e.diagnostic, 'indexLocked');
        expect(e.retryStamp, hasLength(64));
        expect(e.toString(), isNot(contains(e.retryStamp!)));
        expect(repo.metadata('index').readAsBytesSync(), before);
        return e.retryStamp!;
      } finally {
        repo.release(lock);
      }
    }

    final changed = throwsA(
        isA<GitRunFailure>().having((e) => e.status, 'status', 'writeChanged'));
    final first = await failLocked(() => git.stage(paths));
    repo.doc.writeAsStringSync(_disk.replaceFirst('disk', 'edit'));
    await expectLater(git.stage(paths, retryStamp: first), changed);
    expect(repo.staged, utf8.encode('base\n'));
    repo.doc.writeAsStringSync(_disk);
    await expectLater(git.unstage(paths, retryStamp: first), changed);
    File(p.join(repo.root.path, 'other')).writeAsStringSync('external');
    repo.git(['add', '--', 'other']);
    final external = repo.index;
    await expectLater(git.stage(paths, retryStamp: first), changed);
    expect(repo.index, external);
    await git.stage(paths);
    expect(repo.staged, utf8.encode(_disk));
    final second = await failLocked(() => git.unstage(paths));
    final head = repo.head;
    await git.unstage(paths, retryStamp: second);
    expect(repo.index, external);
    expect(repo.head, head);
    expect(repo.doc.readAsBytesSync(), utf8.encode(_disk));
    final third = await failLocked(() => git.stage(paths));
    repo.git(['switch', '-qc', 'elsewhere']);
    await expectLater(git.stage(paths, retryStamp: third), changed);
    expect(repo.index, external);
    expect(repo.git(['branch', '--show-current']).trim(), 'elsewhere');
  });

  testWidgets(
      'SCM reconciles failed writes and retries once without losing edits',
      (tester) async {
    final profile = Directory.systemTemp.createTempSync('alula-git-write-');
    String path(String name) => p.join(profile.path, name);
    final exe = path(Platform.isWindows ? 'proxy.exe' : 'proxy');
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(profile, tester: tester);
    });
    final repo = _Repo(profile, 'seed.txt');
    await tester.runAsync(() async {
      final build = await Process.run('rustc',
          ['../tools/vscode-parity/fixtures/git-20/lock.rs', '-o', exe]);
      expect(build.exitCode, 0, reason: build.stderr.toString());
    });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'git.path': exe,
      'git.autorefresh': false,
      'git.promptToSaveFilesBeforeCommit': 'never',
      'security.workspace.trust.enabled': false,
    }));
    late CommandService commands;
    final center = NotificationCenter()..setDoNotDisturb(true);
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 240; i++) {
        if (done()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('$reason ${center.items.map((n) => n.message)}');
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: repo.root.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      notifications: center,
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await tester.tap(key('explorer-node:${repo.doc.path}'));
    await tester.pumpAndSettle();
    const edit = 'unsaved 👨‍💻 e\u0301\n';
    final editor = find.byType(RustTextInputField);
    await tester.enterText(editor, edit);
    await tester.pump();
    await commands.execute('workbench.view.scm');
    final stage = key('git-action-w-seed.txt');
    await until(() => stage.evaluate().isNotEmpty, 'stage');
    final input = key('commit-input');
    const message = '草稿 👩‍💻 e\u0301';
    await tester.enterText(input, message);
    await tester.pump();
    String draft() => tester.widget<TextField>(input).controller!.text;
    int version() => commands.context['git.statusVersion'] as int;
    void preserved() {
      expect(draft(), message);
      expect(tester.state<RustTextInputFieldState>(editor).editingValue.text,
          edit);
      expect(repo.doc.readAsBytesSync(), utf8.encode(_disk));
    }

    final head = repo.head;
    Future<WorkbenchNotification> failed(
        Finder trigger, String reason, String retry) async {
      final before = version();
      final index = repo.index;
      await tester.tap(trigger);
      await until(
          () => center.items.any((n) => n.sourceId == 'alula.git'), reason);
      final failure =
          center.items.singleWhere((n) => n.sourceId == 'alula.git');
      expect(failure.message, contains(reason));
      expect(failure.message, isNot(contains('private-canary')));
      expect(failure.actions.map((a) => a.label), ['刷新仓库状态', retry]);
      expect(version(), greaterThan(before));
      expect(repo.index, index);
      expect(repo.head, head);
      preserved();
      return failure;
    }

    Future<void> replay(WorkbenchNotification n) async {
      var done = false;
      final retry = n.actions.last;
      final action =
          center.runPrimaryAction(n, retry).whenComplete(() => done = true);
      await until(() => done, 'explicit retry');
      await action;
      await retry.run();
      await tester.pump();
    }

    final mode = repo.metadata('write-mode');
    for (final entry in {'readonly': '只读', 'full': '空间'}.entries) {
      mode.writeAsStringSync(entry.key);
      final failure = await failed(stage, entry.value, '重试暂存');
      expect(repo.metadata('index.lock').existsSync(), isFalse);
      if (entry.key == 'readonly') {
        await replay(failure);
        final repeated =
            center.items.singleWhere((n) => n.sourceId == 'alula.git');
        expect(repeated.actions.single.label, '刷新仓库状态');
        center.dismiss(repeated.id);
      } else {
        center.dismiss(failure.id);
      }
      preserved();
    }
    mode.deleteSync();
    final lock = repo.hold('index.lock');
    final add = await failed(stage, 'index.lock', '重试暂存');
    repo.release(lock);
    await replay(add);
    expect(repo.staged, utf8.encode(_disk));
    expect(repo.head, head);
    preserved();
    final ref = repo.hold('refs/heads/main.lock');
    final commit = key('commit-button');
    final stale = await failed(commit, '引用被锁定', '重试提交');
    repo.release(ref);
    await tester.enterText(input, 'changed');
    await replay(stale);
    final stopped = center.items.singleWhere((n) => n.sourceId == 'alula.git');
    expect(stopped.message, contains('已停止重试'));
    expect(stopped.actions.single.label, '刷新仓库状态');
    center.dismiss(stopped.id);
    expect(draft(), 'changed');
    expect(repo.head, head);
    await tester.enterText(input, message);
    final again = repo.hold('refs/heads/main.lock');
    final finish = await failed(commit, '引用被锁定', '重试提交');
    repo.release(again);
    await replay(finish);
    expect(repo.git(['rev-parse', 'HEAD^']).trim(), head);
    expect(repo.git(['log', '-1', '--format=%s']).trim(), message);
    expect(repo.staged, utf8.encode(_disk));
    expect(repo.doc.readAsBytesSync(), utf8.encode(_disk));
    expect(draft(), isEmpty);
    expect(
        tester.state<RustTextInputFieldState>(editor).editingValue.text, edit);
  });
}
