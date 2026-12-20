import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_repositories.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';
import 'parity_git_01_discover_test.dart' show init;

const preference = 'git.openRepositoryInParentFolders';
const openParent = 'git.openRepositoriesInParentFolders';
const manageUnsafe = 'git.manageUnsafeRepositories';

void main() {
  setUpAll(mockNativeDragDrop);

  test('parent decisions are exact, physical and separate from workspace trust',
      () async {
    final scratch = Directory.systemTemp.createTempSync('parent-policy-');
    addTearDown(() => deleteWatchedFixture(scratch));
    final dir = await scratch.resolveSymbolicLinks();
    final parent = p.join(dir, 'outer 😀');
    final nested = p.join(parent, 'inner');
    final other = p.join(dir, 'other');
    for (final repo in [parent, nested, other]) {
      await init(repo);
      Directory(p.join(repo, 'sub')).createSync();
    }
    final child = p.join(parent, 'sub');
    final file = File(p.join(child, 'e\u0301.txt'))
      ..writeAsStringSync('\uFEFF😀\r\n');
    final commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    Future<GitRepositories> scan(List<String> folders,
            {String mode = 'prompt',
            bool trusted = true,
            List<String> grants = const []}) =>
        GitScanPlan.from(WorkspaceConfiguration(
            roots: WorkspaceRoots.untitled(folders),
            workspaceTrusted: trusted,
            user: {
              preference: mode,
              'git.autoRepositoryDetection': false
            },
            folders: {
              p.join(other, 'sub'): {preference: 'always'}
            })).discover(commands,
            activeFile: file.path,
            rememberedParents: () async => grants,
            query: (path) => GitCli(root: path, commands: commands));
    final pending = await scan([child]);
    expect(pending.prompt, isTrue);
    expect(pending.parents, [parent]);
    expect(pending.activeRoot, isNull);
    final denied = await scan([child], mode: 'never');
    expect(denied.prompt, isFalse);
    expect(denied.parents, [parent]);
    expect(denied.roots, isEmpty);
    expect((await scan([child], mode: 'always')).roots, [parent]);
    expect((await scan([child, parent])).roots, [parent]);
    final mixed = [child, p.join(nested, 'sub'), p.join(other, 'sub')];
    final reopened = await scan(mixed, mode: 'never', grants: [parent]);
    expect(reopened.roots, [parent, other]);
    expect(reopened.parents, [nested]);
    expect(
        (await scan(mixed, trusted: false)).parents, [parent, nested, other]);
    expect(file.readAsBytesSync(), utf8.encode('\uFEFF😀\r\n'));
  });

  testWidgets('SCM confirms one physical directory, never writes on cancel',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('git-trust-');
    final dir = temp.resolveSymbolicLinksSync();
    final profile = Directory(p.join(dir, 'profile'))..createSync();
    String path(String name) => p.join(profile.path, name);
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    final alpha = p.join(dir, 'alpha');
    final beta = p.join(dir, 'beta');
    final parent = p.join(dir, 'parent');
    final child = p.join(parent, 'sub');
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
          ['../tools/vscode-parity/fixtures/git-01/trust.rs', '-o', exe]);
      expect(build.exitCode, 0, reason: build.stderr.toString());
      for (final folder in [alpha, beta, parent]) {
        await init(folder);
        if (folder != parent) {
          File(p.join(folder, '.git', 'test-owner')).createSync();
        }
      }
    });
    Directory(child).createSync();
    final manifest = File(p.join(dir, 'roots.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          for (final root in [child, alpha, beta]) {'path': root}
        ]
      }));
    final settings = File(path('settings.json'))
      ..writeAsStringSync(jsonEncode({
        'git.path': exe,
        'security.workspace.trust.enabled': false,
      }));
    final original = settings.readAsStringSync();
    final config = File(path('isolated.gitconfig'));
    final calls = File(path('calls.log'));
    final workspaceTrust = File(path('workspace-trust.json'));
    final remembered = File(p.join(
        profile.path, 'git-parent-repositories', 'workspace-trust.json'));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
      workspaceTrustStore: trust,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    Finder key(String name) => find.byKey(ValueKey(name));
    Future<void> until(bool Function() ready, String reason) async {
      for (var i = 0; i < 300; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      fail(
          '$reason ${calls.existsSync() ? calls.readAsStringSync() : "no fixture calls"}');
    }

    Future<void> press(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    Future<void> chooseAlpha() async {
      unawaited(commands.execute(manageUnsafe));
      await tester.pumpAndSettle();
      await press(alpha);
      expect(find.textContaining('safe.directory'), findsOneWidget);
      expect(find.textContaining(alpha), findsOneWidget);
    }

    await commands.execute('workbench.view.scm');
    await until(() => commands.context['git.unsafeRepositoryCount'] == 2,
        'ownership candidates');
    expect(commands.isVisible(openParent), isTrue);
    expect(commands.isEnabled(manageUnsafe), isTrue);
    expect(key('commit-input'), findsNothing);
    expect(find.text('打开父文件夹中的仓库？'), findsOneWidget);
    await tester.tap(key('git-parent-repositories'));
    await tester.pumpAndSettle();
    await press('取消');
    await chooseAlpha();
    await press('取消');
    expect([config, workspaceTrust, remembered].any((f) => f.existsSync()),
        isFalse);
    expect(settings.readAsStringSync(), original);
    expect(
        calls
            .readAsLinesSync()
            .every((s) => s.contains('--version') || s.contains('rev-parse')),
        isTrue);
    unawaited(commands.execute(openParent));
    await tester.pumpAndSettle();
    await press('从不提示父仓库');
    await until(
        () => find.text('父文件夹中的仓库 (1)').evaluate().isNotEmpty, 'silent parent');
    expect(jsonDecode(settings.readAsStringSync())[preference], 'never');
    expect(remembered.existsSync(), isFalse);
    unawaited(commands.execute(openParent));
    await tester.pumpAndSettle();
    await press('打开此仓库');
    await until(
        () => key('commit-input').evaluate().isNotEmpty, 'approved parent');
    expect(commands.isVisible(openParent), isFalse);
    final grants = await tester.runAsync(() => WorkspaceTrustStore(
            applicationDataDirectory: p.dirname(remembered.path))
        .load());
    expect(
        p.equals(grants!.trustedUris.map(localPathFromFileUri).single, parent),
        isTrue);
    expect(config.existsSync(), isFalse);
    await chooseAlpha();
    await press('信任并打开此仓库');
    await until(() => commands.context['git.unsafeRepositoryCount'] == 1,
        'one remaining');
    final roots = tester.widget<Tooltip>(key('git-repository-roots')).message!;
    expect(roots, contains(alpha));
    expect(roots, contains(parent));
    expect(roots, isNot(contains(beta)));
    final grantsOnDisk = config
        .readAsLinesSync()
        .where((s) => s.contains('directory ='))
        .toList();
    expect(grantsOnDisk.single.trim(),
        'directory = ${alpha.replaceAll(p.separator, "/")}');
    expect(calls.readAsLinesSync().where((s) => s.contains('safe.directory')),
        hasLength(1));
    expect(workspaceTrust.existsSync(), isFalse);
    for (final root in [parent, alpha, beta]) {
      expect(File(p.join(root, '.git', 'index')).existsSync(), isFalse);
    }
  });
}
