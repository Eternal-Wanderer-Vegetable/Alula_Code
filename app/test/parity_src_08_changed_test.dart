import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/search/search_path_filter.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/src-08/changed-files.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final query = fixture['query'] as String;
  List<String> files(String name) => (fixture[name] as List).cast<String>();
  final hasGit = _hasTool('git');
  final hasRipgrep = _hasTool('rg');
  late Directory temp;
  late Directory repo;
  late Directory plain;

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('alula-src08-changed-');
    repo = Directory(p.join(temp.path, 'repo'))..createSync();
    plain = Directory(p.join(temp.path, 'plain'))..createSync();
    File(p.join(plain.path, 'plain.txt'))
        .writeAsStringSync('$query outside Git');
    if (!hasGit) return;
    void git(List<String> args) {
      final result = Process.runSync('git', args, workingDirectory: repo.path);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    void put(Iterable<String> selected, String version) {
      for (final relative in selected) {
        final destination = File(p.join(repo.path, relative));
        destination.parent.createSync(recursive: true);
        destination.writeAsStringSync('$query $version\n');
      }
    }

    git(['init', '-q']);
    put(files('tracked'), 'base');
    git(['add', '.']);
    git([
      '-c',
      'user.name=Alula Fixture',
      '-c',
      'user.email=fixture@example.invalid',
      '-c',
      'commit.gpgsign=false',
      'commit',
      '-qm',
      'fixture',
    ]);
    put(files('staged'), 'index');
    git(['add', ...files('staged')]);
    put(files('working'), 'working');
    put(files('untracked'), 'untracked');
  });
  tearDownAll(() => deleteWatchedFixture(temp));

  test('SRC-08 assembles Git states once and intersects manual path criteria',
      () async {
    final git = GitCli(root: repo.path);
    final paths = await git.changedSearchPaths();
    expect(paths, unorderedEquals(files('changed')));
    expect(
      await GitCli(root: p.join(repo.path, 'nested')).changedSearchPaths(),
      {'untracked.txt'},
    );
    await expectLater(GitCli(root: plain.path).changedSearchPaths(),
        throwsA(isA<GitError>()));
    final options = SearchPathFilter.forWorkspace(
      roots: {repo.path: 'Repo', plain.path: 'Plain'},
      multiRoot: true,
      include: fixture['include'] as String,
      exclude: fixture['exclude'] as String,
      changedFiles: {repo.path: paths},
    );
    expect(options.keys, [repo.path]);
    final matches = await SearchService(root: repo.path)
        .search(
          query,
          backend: SearchBackend.ripgrep,
          paths: options,
        )
        .toList();
    expect(matches.map((hit) => hit.path), unorderedEquals(files('filtered')));
    final empty = SearchPathFilter.forWorkspace(
      roots: {repo.path: 'Repo'},
      multiRoot: false,
      include: '',
      exclude: '',
      changedFiles: {},
    );
    expect(empty, isEmpty);
  }, skip: !hasGit || !hasRipgrep);

  testWidgets(
      'Search enables changed mode for Git and disables it without a repository',
      (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1320, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    final toggle = find.byKey(const ValueKey('search-only-changed-files'));
    final status = find.byKey(const ValueKey('search-status'));
    await tester.runAsync(() async {
      late CommandService commands;
      Future<void> mount(Directory workspace) async {
        await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
            key: ValueKey(workspace.path),
            autoFolder: workspace.path,
            autoLsp: false,
            layoutStore: LayoutStore(
                path: p.join(
                    temp.path, '${p.basename(workspace.path)}-layout.json')),
            sessionStore: SessionStore(
                path: p.join(
                    temp.path, '${p.basename(workspace.path)}-session.json')),
            keybindingsStore:
                KeybindingsStore(path: p.join(temp.path, 'keys.json')),
            onCommandServiceReady: (service) => commands = service,
          ),
        ));
        await commands.execute('view.search');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('search-path-filters')));
        await tester.pump();
      }

      Future<void> count(int total) => _wait(
          tester,
          () =>
              tester.widget<Text>(status).data?.contains('$total 个匹配') ?? false,
          reason: () => 'Expected $total matches, '
              'status=${tester.widget<Text>(status).data}, '
              'changed=${tester.widget<IconButton>(toggle).isSelected}, '
              'SCM=${commands.context["gitRepositoryAvailable"]}');
      Future<void> search() async {
        final input = find.byKey(const ValueKey('search-input'));
        await tester.enterText(input, query);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      }

      await mount(repo);
      // Search can see changed paths before SCM has finished validating
      // the workspace. Wait for both publications before sending Enter.
      await _wait(
          tester,
          () =>
              commands.context['gitRepositoryAvailable'] == true &&
              tester.widget<IconButton>(toggle).onPressed != null);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(toggle).isSelected, isTrue);
      await search();
      await count(4);
      for (final path in files('changed')) {
        expect(find.text(p.basename(path)), findsOneWidget);
      }
      expect(find.text('clean.txt'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('search-include')),
          fixture['include'] as String);
      await tester.enterText(find.byKey(const ValueKey('search-exclude')),
          fixture['exclude'] as String);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await count(2);
      expect(find.text('working.txt'), findsNothing);
      expect(find.text('untracked.txt'), findsNothing);
      await tester.tap(toggle);
      await count(3);
      expect(find.text('clean.txt'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await mount(plain);
      expect(tester.widget<IconButton>(toggle).onPressed, isNull);
      await search();
      await count(1);
      expect(find.text('plain.txt'), findsOneWidget);
    });
  }, skip: !hasGit || !hasRipgrep);
}

Future<void> _wait(WidgetTester tester, bool Function() ready,
    {String Function()? reason}) async {
  for (var attempt = 0; attempt < 100 && !ready(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(ready(), isTrue, reason: reason?.call());
}

bool _hasTool(String executable) {
  try {
    return Process.runSync(executable, ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
