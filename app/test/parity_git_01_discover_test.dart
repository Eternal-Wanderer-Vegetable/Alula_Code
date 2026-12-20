import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:alula_app/git/git_repositories.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

Future<void> init(String root) async {
  Directory(root).createSync(recursive: true);
  final result = await Process.run('git', ['init', '-q', '-b', 'main'],
      workingDirectory: root);
  expect(result.exitCode, 0, reason: result.stderr.toString());
}

void main() {
  setUpAll(mockNativeDragDrop);

  test(
      'Git discovery merges workspace roots, aliases, subfolders and the active editor',
      () async {
    final scratch = Directory.systemTemp.createTempSync('alula-discover-');
    addTearDown(() => deleteWatchedFixture(scratch));
    final dir = await scratch.resolveSymbolicLinks();
    String path(String name) => p.join(dir, name);
    final parent = path('parent 👨‍💻');
    final left = p.join(parent, 'opened');
    final nested = p.join(left, 'src', 'nested');
    final explicit = p.join(left, 'modules', 'extra');
    final ignored = p.join(left, 'node_modules', 'hidden');
    final direct = p.join(left, 'one');
    final other = createAliasedTempFixture('alula-other-')
      ..createSync(recursive: true);
    final right = await other.resolveSymbolicLinks();
    final alias = Platform.isWindows ? other.path : path('alias');
    if (!Platform.isWindows) Link(alias).createSync(right);
    final empty = Directory(path('empty'))..createSync();
    for (final root in [parent, right, nested, direct, explicit, ignored]) {
      await init(root);
    }
    final active = File(p.join(nested, 'e\u0301😀.txt'))
      ..writeAsStringSync('\uFEFFtext\r\n');
    final second = File(p.join(alias, 'right.txt'))..writeAsStringSync('data');
    final core = AlulaCore.load();
    final discovery = GitDiscovery(core);
    final roots = WorkspaceRoots.untitled([left, right, alias]);
    Future<GitRepositories> scan(
        {Object auto = true,
        int depth = 1,
        List<String> include = const [],
        List<String> exclude = const [],
        List<String> skip = const ['node_modules'],
        String? file,
        WorkspaceRoots? workspace,
        bool trusted = true,
        AlulaGitRunner? runner}) async {
      final plan = GitScanPlan.from(WorkspaceConfiguration(
        roots: workspace ?? roots,
        workspaceTrusted: trusted,
        user: {
          'git.openRepositoryInParentFolders': 'always',
          'git.autoRepositoryDetection': auto,
          'git.ignoredRepositories': exclude
        },
        folders: {
          left: {
            'git.repositoryScanMaxDepth': depth,
            'git.scanRepositories': include,
            'git.repositoryScanIgnoredFolders': skip
          }
        },
      ));
      final commands = runner ?? AlulaGitRunner(core);
      try {
        return await plan.discover(commands,
            activeFile: file,
            query: (root) => GitCli(
                root: root,
                resolveInstallation: discovery.resolve,
                commands: commands));
      } finally {
        commands.close();
      }
    }

    final base = await scan(file: second.path);
    expect(base.roots, [parent, right, direct]);
    expect(base.activeRoot, right);
    expect(base.ownerOf(p.join(left, 'own.txt')), parent);
    expect(base.ownerOf('$right-sibling/other.txt'), isNull);
    expect(base.directories, greaterThan(0));
    expect(base.truncated, isFalse);
    expect((await scan(auto: false, file: active.path)).roots, [parent, right]);
    expect((await scan(auto: 'subFolders', file: active.path)).roots,
        [parent, right, direct]);
    final focused = await scan(auto: 'openEditors', file: active.path);
    expect(focused.roots, [parent, right]);
    expect(focused.activeRoot, parent);
    final plain = path('plain');
    final unowned = p.join(plain, 'src', 'deep');
    await init(unowned);
    final loose = File(p.join(unowned, 'sample.txt'))
      ..writeAsStringSync('sample');
    final extra = WorkspaceRoots.untitled([plain, right]);
    expect((await scan(auto: 'openEditors', workspace: extra)).roots, [right]);
    final opened =
        await scan(auto: 'openEditors', workspace: extra, file: loose.path);
    expect(opened.roots, [right, unowned]);
    expect(opened.activeRoot, unowned);
    expect(
        (await scan(auto: 'subFolders', workspace: extra, file: loose.path))
            .roots,
        [right]);
    expect(
        (await scan(
                auto: 'openEditors',
                workspace: WorkspaceRoots.untitled([]),
                file: loose.path))
            .roots,
        isEmpty);
    expect(
        (await scan(depth: 0, include: [
          'modules/extra',
          'modules/extra',
          '.git',
          '../outside',
          ignored
        ]))
            .roots,
        [parent, right, explicit]);
    final all = await scan(depth: -1);
    expect(
        all.roots, unorderedEquals([parent, right, direct, nested, explicit]));
    expect(all.ownerOf(active.path), nested);
    expect(
        (await scan(
                depth: 2,
                skip: ['src', 'node_modules'],
                exclude: [right, 'one']))
            .roots,
        [parent, explicit]);
    expect((await scan(depth: 0, exclude: [alias])).roots, [parent]);
    expect((await scan(workspace: WorkspaceRoots.folder(empty.path))).roots,
        isEmpty);
    expect(
        (await scan(trusted: false, auto: 'openEditors', file: active.path))
            .roots,
        [parent, right]);
    final runner = AlulaGitRunner(core);
    final pending = scan(depth: -1, runner: runner);
    runner.close();
    await expectLater(
        pending,
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'cancelled')));
    expect(
        (await scan(workspace: WorkspaceRoots.folder(right), file: active.path))
            .roots,
        [right]);
    expect(active.readAsBytesSync(), utf8.encode('\uFEFFtext\r\n'));
  });

  testWidgets(
      'SCM follows depth and ignores; removing a root retires a slow refresh',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-discovery-widget-');
    final profile = Directory(p.join(temp.path, 'profile'))..createSync();
    String path(String name) => p.join(profile.path, name);
    final left = p.join(temp.path, 'left');
    final right = p.join(temp.path, 'right');
    final nested = p.join(left, 'a', 'deep');
    final doc = File(p.join(right, 'right.txt'));
    final exe = path(Platform.isWindows ? 'fixture.exe' : 'fixture');
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    await tester.runAsync(() async {
      final build = await Process.run('rustc',
          ['../tools/vscode-parity/fixtures/git-20/output.rs', '-o', exe]);
      expect(build.exitCode, 0, reason: build.stderr.toString());
      for (final folder in [left, right, nested]) {
        await init(folder);
      }
    });
    doc.writeAsStringSync('right');
    File(p.join(left, 'left.txt')).writeAsStringSync('left');
    final manifest = File(p.join(temp.path, 'test.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'}
        ]
      }));
    void settings(int depth, [List<String> skip = const []]) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.path': exe,
          'git.repositoryScanMaxDepth': depth,
          'git.repositoryScanIgnoredFolders': skip,
        }));
    settings(1);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    Finder key(String name) => find.byKey(ValueKey(name));
    List<String> labels() {
      final view = key('git-repository-roots');
      if (view.evaluate().isEmpty) return [];
      return tester.widget<Tooltip>(view).message!.split('\n');
    }

    Future<void> until(bool Function() ready, String description) async {
      for (var i = 0; i < 250; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail('$description: ${labels()}');
    }

    await commands.execute('workbench.view.scm');
    await until(() => labels().length == 2, 'dual roots');
    expect(labels().first, endsWith('left'));
    expect(key('git-w-left.txt'), findsOneWidget);
    await tester.enterText(key('commit-input'), 'left draft');
    settings(2);
    await until(() => labels().length == 3, 'increased depth');
    expect(labels().last, endsWith('deep'));
    settings(2, ['a']);
    await until(() => labels().length == 2, 'ignored subtree');
    await commands.execute('workbench.view.explorer');
    final rightFile = find.byKey(ValueKey((right, doc.path)));
    await until(() => rightFile.evaluate().isNotEmpty, 'second root child');
    await tester.tap(rightFile);
    await tester.pumpAndSettle();
    await commands.execute('workbench.view.scm');
    await until(() => key('git-w-right.txt').evaluate().isNotEmpty,
        'active repository');
    expect(labels().last, startsWith('✓ '));
    expect(tester.widget<TextField>(key('commit-input')).controller!.text,
        isEmpty);
    File(p.join(right, '.git', 'output-mode')).writeAsStringSync('slow');
    final marker = File(p.join(right, '.git', 'output-started'));
    var retired = false;
    unawaited(commands.execute('git.refresh').then((_) {
      retired = true;
    }));
    await until(marker.existsSync, 'slow status started');
    unawaited(commands.execute('removeRootFolder', arguments: right));
    await until(() => retired && labels().length == 1, 'removed repository');
    await tester.pumpAndSettle();
    expect(labels().single, endsWith('left'));
    expect(key('git-w-right.txt'), findsNothing);
    expect(key('git-w-left.txt'), findsOneWidget);
    expect(tester.widget<TextField>(key('commit-input')).controller!.text,
        'left draft');
    expect(doc.readAsStringSync(), 'right');
  });
}
