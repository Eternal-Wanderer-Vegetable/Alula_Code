import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/git_timeline.dart';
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
  mockNativeDragDrop();
  late Directory profile, root;
  late String head;
  late File file;
  late GitCli cli;
  const branch = 'feat/分支';
  const prefix =
      'https://vscode.dev/github/Fork/Repo/blob/feat/%E5%88%86%E6%94%AF';
  const url = '$prefix/%E4%B8%AD%E6%96%87%20%23.txt';
  const name = '中文 #.txt';
  String path(String name) => p.join(profile.path, name);
  String git(List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Link',
          '-c',
          'user.email=link@example.invalid',
          '-c',
          'commit.gpgsign=false',
          ...args
        ],
        workingDirectory: root.path,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return (result.stdout as String).trim();
  }

  setUp(() {
    profile = Directory.systemTemp.createTempSync('link-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(path('repo'))..createSync();
    cli = GitCli(root: root.path);
    git(['init', '-q', '-b', branch]);
    file = File(p.join(root.path, name))
      ..writeAsStringSync('\uFEFF😀a\r\nb\r\nc\r\n');
    git(['add', '.']);
    git(['commit', '-qm', 'linked']);
    head = git(['rev-parse', 'HEAD']);
    git(['remote', 'add', 'unsafe', 'https://user:fake@github.com/not/used']);
    git(['remote', 'add', 'upstream', 'git@github.com:Source/Repo.git']);
    git(['remote', 'add', 'origin', 'https://github.com/Fork/Repo.git']);
    for (final remote in ['upstream', 'origin']) {
      git(['update-ref', 'refs/remotes/$remote/$branch', head]);
    }
    git(['branch', '--set-upstream-to', 'origin/$branch']);
  });
  test(
      'fetch target, escaped path and lines, detached revision and bounded ancestry',
      () async {
    Future<GitHubFileLink> link() =>
        cli.vscodeDevLink(file: file.path, startLine: 1, endLine: 3);
    final result = await link();
    expect(result.uri.toString(), '$url#L1-L3');
    expect(result.warning, isNull);
    expect(
        (await cli.vscodeDevLink(file: file.path, includeFile: false))
            .uri
            .toString(),
        prefix);
    expect((await cli.vscodeDevLink(file: file.path)).uri.toString(), url);
    expect(
        (await cli.vscodeDevLink(file: file.path, startLine: 2, endLine: 2))
            .uri
            .toString(),
        '$url#L2');
    expect((await cli.githubCommitLink(head)).toString(),
        'https://github.com/Source/Repo/commit/$head');
    git(['update-ref', '-d', 'refs/remotes/upstream/$branch']);
    expect((await cli.githubCommitLink(head)).toString(),
        'https://github.com/Fork/Repo/commit/$head');
    file.writeAsStringSync('change');
    expect((await link()).warning, GitHubLinkWarning.dirty);
    git(['commit', '-am', 'local']);
    expect((await link()).warning, GitHubLinkWarning.ahead);
    final local = git(['rev-parse', 'HEAD']);
    await expectLater(cli.githubCommitLink(local), throwsA(isA<GitError>()));
    git(['update-ref', 'refs/remotes/origin/$branch', local]);
    git(['switch', '--detach', head]);
    expect((await link()).uri.toString(), contains('/blob/$head/'));
    expect((await cli.githubCommitLink(head)).path, '/Fork/Repo/commit/$head');
    await expectLater(cli.githubCommitLink('HEAD'), throwsA(isA<GitError>()));
    await expectLater(
        cli.vscodeDevLink(file: path('outside')), throwsA(isA<GitError>()));
    git(['remote', 'remove', 'origin']);
    git(['remote', 'remove', 'upstream']);
    await expectLater(
        link(),
        throwsA(predicate(
            (e) => e is GitError && e.message == '没有可用于链接的 GitHub 远端。')));
  });

  testWidgets(
      'registered commands copy selection, cancel publication and open only confirmed links',
      (tester) async {
    late CommandService commands;
    final copied = <String>[], opened = <Uri>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final session = SessionStore(path: path('session.json'))
      ..save({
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
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.autofetch': false
    }));
    tester.view.physicalSize = const Size(1450, 1100);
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
      onCommandServiceReady: (value) => commands = value,
      autoFolder: root.path,
      autoLsp: false,
      gitHubLinkOpener: (uri) async {
        opened.add(uri);
        return uri.host == 'github.com';
      },
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: session,
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
    )));
    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> wait(bool Function() done, String reason) async {
      for (int i = 0; i < 350 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(done(), isTrue, reason: reason);
      await tester.pumpAndSettle();
    }

    Future<void> until(Finder finder) => wait(
        () => finder.evaluate().isNotEmpty,
        finder.describeMatch(Plurality.one));
    final field = key('rust-bounded-text-input');
    await until(field);
    await wait(
        () => commands.context['gitRepositoryAvailable'] == true, 'repository');
    final input = tester.widget<TextField>(field).controller!;
    input.selection =
        TextSelection(baseOffset: input.text.indexOf('c'), extentOffset: 2);
    await tester.pumpAndSettle();
    Future<void> copy(String id, int count, {Object? arg}) async {
      expect(commands.registry.byId(id)?.showInPalette, isFalse);
      commands.execute(id, arguments: arg);
      await wait(() => copied.length == count, id);
    }

    const select = 'github.copyVscodeDevLink';
    await copy(select, 1);
    await copy('github.copyVscodeDevLinkWithoutRange', 2,
        arg: Uri.file(file.path));
    await copy('github.copyVscodeDevLinkFile', 3);
    await copy(select, 4, arg: {'uri': Uri.file(file.path), 'lineNumber': 1});
    expect(copied, ['$url#L1-L3', url, prefix, '$url#L1']);
    final open = key('github-link-open');
    for (final cancel in [true, false]) {
      commands.execute('github.openOnVscodeDev');
      await until(open);
      expect(find.text(url), findsOneWidget);
      await tester.tap(cancel ? find.text('取消').last : open);
      await tester.pumpAndSettle();
      if (cancel) expect(opened, isEmpty);
    }
    await until(find.textContaining('无法打开外部链接'));
    expect(opened.single.toString(), url);
    await tester.tap(key('timeline-section'));
    final row = key('timeline-item-${GitTimelineProvider.sourceId}-$head');
    await until(row);
    await tester.ensureVisible(row);
    await tester.tap(find.descendant(
        of: row, matching: find.byType(PopupMenuButton<VoidCallback>)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('在 GitHub 上打开').last);
    await until(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final commit = 'https://github.com/Source/Repo/commit/$head';
    expect(opened.last.toString(), commit);
    commands.execute('workbench.scm.history.focus');
    await until(key('git-graph-$head'));
    commands.execute('github.graph.openOnGitHub',
        arguments: {'root': root.path, 'id': head});
    await until(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(opened.map((uri) => uri.toString()), [url, commit, commit]);
    git(['branch', '--unset-upstream']);
    commands.execute(select);
    await until(find.text('当前分支尚未发布。'));
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    git(['remote', 'remove', 'origin']);
    git(['remote', 'remove', 'upstream']);
    commands.execute(select);
    await until(find.textContaining('没有可用于链接的 GitHub 远端'));
    expect(copied.length, 4);
    expect(file.readAsStringSync(), '😀a\r\nb\r\nc\r\n');
    expect(git(['rev-parse', 'HEAD']), head);
  });
}
