import 'dart:convert';
import 'dart:io';

import 'package:alula_app/search/search_path_filter.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/src-02/ignore-rules.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;
  final query = fixture['query'] as String;
  final files = fixture['roots'] as Map<String, Object?>;
  final settings = fixture['settings'] as Map<String, Object?>;
  final cases = (fixture['cases'] as List).cast<Map<String, Object?>>();
  final hasRipgrep = _hasRipgrep();

  Map<String, String> createRoots(Directory temp) {
    _write(p.join(temp.path, 'config', 'git', 'ignore'),
        fixture['globalIgnore'] as String);
    final parents = fixture['parents'] as Map<String, Object?>;
    for (final MapEntry(key: id, :value) in parents.entries) {
      for (final MapEntry(key: path, value: text)
          in (value as Map<String, Object?>).entries) {
        _write(p.joinAll([temp.path, id, ...path.split('/')]), text as String);
      }
    }
    final roots = <String, String>{};
    for (final MapEntry(key: id, :value) in files.entries) {
      final root = roots[id] = p.join(temp.path, id, 'workspace');
      for (final MapEntry(key: path, value: text)
          in (value as Map<String, Object?>).entries) {
        _write(
          p.joinAll([root, ...path.split('/')]),
          switch (text) {
            true => '$query\n',
            false => 'no match\n',
            _ => text as String,
          },
        );
      }
    }
    return roots;
  }

  List<String> expectedFiles(Map<String, Object?> scenario) {
    if (scenario['expected'] case final List expected) {
      return expected.cast<String>().toList()..sort();
    }
    final omitted = scenario['omitted'] as List;
    return [
      for (final id in (scenario['roots'] as List).cast<String>())
        for (final MapEntry(key: path, :value)
            in (files[id] as Map<String, Object?>).entries)
          if (value == true && !omitted.contains('$id/$path')) '$id/$path',
    ]..sort();
  }

  test('SRC-02 ignore rules agree with the fixed Code-OSS fixture',
      skip: !hasRipgrep, () async {
    final temp = Directory.systemTemp.createTempSync('alula-src02-ignore-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final roots = createRoots(temp);
    final service = SearchService(
      root: roots['left']!,
      defaultBackend: SearchBackend.ripgrep,
      starter: (exe, args, {workingDirectory}) => Process.start(
        exe,
        args,
        workingDirectory: workingDirectory,
        environment: {
          'HOME': temp.path,
          'USERPROFILE': temp.path,
          'XDG_CONFIG_HOME': p.join(temp.path, 'config'),
        },
      ),
    );
    final ids = {for (final entry in roots.entries) entry.value: entry.key};

    for (final scenario in cases) {
      final selected = (scenario['roots'] as List).cast<String>();
      final scoped = scenario['defaults'] == true ? const {} : settings;
      final overrides = scenario['overrides'] as Map<String, Object?>?;
      final configured = {
        for (final id in selected)
          roots[id]!: SearchFolderSettings(
            [
              _settings(scoped['user']),
              if (scenario['noWorkspaceSettings'] != true)
                _settings(scoped['workspace']),
              _settings(scoped[id]),
              _settings(overrides?[id]),
            ],
            useExcludesAndIgnoreFiles: scenario['bypass'] != true,
          ),
      };
      final plan = SearchPathFilter.forWorkspace(
        roots: {for (final id in selected) roots[id]!: id},
        multiRoot: selected.length > 1,
        include: scenario['include'] as String? ?? '',
        exclude: scenario['exclude'] as String? ?? '',
        settings: configured,
      );
      final hits = await service.search(query, paths: plan).toList();
      expect(
        hits.map((hit) => '${ids[hit.root]}/${hit.path}').toList()..sort(),
        expectedFiles(scenario),
        reason: scenario['id'] as String,
      );
    }
  });

  test('Git fallback keeps explicit excludes when standard ignores are off',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-src02-git-ignore-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = createRoots(temp)['left']!;
    final init =
        await Process.run('git', ['init', '-q'], workingDirectory: root);
    expect(init.exitCode, 0, reason: init.stderr.toString());
    final service = SearchService(
      root: root,
      defaultBackend: SearchBackend.gitGrep,
    );
    Future<List<String>> search(bool enabled) async {
      final plan = SearchPathFilter.forWorkspace(
        roots: {root: 'left'},
        multiRoot: false,
        include: 'git-only.txt, config-file.txt',
        exclude: 'config-file.txt',
        settings: {
          root: SearchFolderSettings([], useExcludesAndIgnoreFiles: enabled),
        },
      );
      return (await service.search(query, paths: plan).toList())
          .map((hit) => hit.path)
          .toList();
    }

    expect(await search(true), isEmpty);
    expect(await search(false), ['nested/git-only.txt']);
  });

  testWidgets('Search toggle reruns and a root switch uses its own settings',
      skip: !hasRipgrep, (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-src02-ignore-ui-');
    final roots = createRoots(temp);
    final workspacePath = p.join(temp.path, 'pair.code-workspace');
    _write(
      workspacePath,
      jsonEncode({
        'folders': [
          for (final MapEntry(key: name, value: path) in roots.entries)
            {'name': name, 'path': path},
        ],
        'settings': settings['workspace'],
      }),
    );
    _write(p.join(temp.path, 'settings.json'), jsonEncode(settings['user']));
    for (final MapEntry(key: id, value: root) in roots.entries) {
      _write(
          p.join(root, '.vscode', 'settings.json'), jsonEncode(settings[id]));
    }
    tester.view.physicalSize = const Size(1250, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => temp.delete(recursive: true));
    });

    final session = SessionStore(path: p.join(temp.path, 'session.json'));
    expect(
        session.save({'groups': [], 'workspaceFile': workspacePath}), isTrue);
    late CommandService commands;
    await tester.pumpWidget(
      MaterialApp(
        home: WorkbenchPage(
          autoLsp: false,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(temp.path, 'keys.json')),
          sessionStore: session,
          onCommandServiceReady: (value) => commands = value,
          searchProcessStarter: Process.start,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    Finder field(String key) => find.byKey(ValueKey(key));
    Future<void> expectMatches(int count) async {
      final status = find.textContaining('ripgrep · $count 个匹配');
      for (var i = 0; i < 100 && status.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      final text = tester.widget<Text>(field('search-status'));
      expect(text.data, contains('ripgrep · $count 个匹配'));
    }

    await tester.tap(field('search-path-filters'));
    await tester.pump();
    final toggle = field('search-use-excludes-and-ignore-files');
    await tester.enterText(field('search-input'), query);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final mergedCount = expectedFiles(cases[1]).length;
    await expectMatches(mergedCount);
    expect(tester.widget<IconButton>(toggle).isSelected, isTrue);

    await tester.enterText(field('search-exclude'), 'config-file.txt');
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<IconButton>(toggle).isSelected, isFalse);
    await expectMatches(expectedFiles(cases[5]).length);
    await tester.enterText(field('search-exclude'), '');
    await tester.tap(toggle);
    await expectMatches(mergedCount);

    final opening = commands.execute('file.openFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.labelText == '文件夹路径'),
      roots['right']!,
    );
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    await opening;
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    await tester.enterText(field('search-input'), query);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await expectMatches(expectedFiles(cases.last).length);
    expect(find.text('config-file.txt · 行 1'), findsOneWidget);
    expect(find.text('cross.txt · 行 1'), findsNothing);
    expect(find.text('scope.txt · 行 1'), findsNothing);
  });
}

Map<String, Object?> _settings(Object? value) =>
    value as Map<String, Object?>? ?? const {};

void _write(String path, String contents) {
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
