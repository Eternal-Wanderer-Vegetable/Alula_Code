import 'dart:convert';
import 'dart:io';

import 'package:alula_app/search/search_path_filter.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/src-02/path-filters.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  final query = fixture['query'] as String;
  final files = fixture['roots'] as Map<String, dynamic>;

  Future<Map<String, String>> createRoots(Directory temp) async {
    final roots = <String, String>{};
    for (final MapEntry(key: id, value: entries) in files.entries) {
      final root = p.join(temp.path, id, 'shared-root');
      roots[id] = root;
      for (final MapEntry(key: path, value: content)
          in (entries as Map<String, dynamic>).entries) {
        final file = File(p.joinAll([root, ...path.split('/')]));
        await file.create(recursive: true);
        await file.writeAsString(content as String);
      }
      final git =
          await Process.run('git', ['init', '-q'], workingDirectory: root);
      expect(git.exitCode, 0, reason: git.stderr.toString());
    }
    return roots;
  }

  for (final backend in SearchBackend.values) {
    test('SRC-02 shared Code-OSS cases through $backend', () async {
      final temp = await Directory.systemTemp.createTemp('alula-src02-');
      addTearDown(() => temp.delete(recursive: true));
      final roots = await createRoots(temp);
      final service =
          SearchService(root: roots['left']!, defaultBackend: backend);
      final ids = {for (final entry in roots.entries) entry.value: entry.key};

      for (final scenario
          in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
        final single = scenario['singleFolder'] == true;
        final duplicate = scenario['duplicateLabels'] == true;
        final labels = {
          roots['left']!: duplicate ? 'Mirror' : 'Left',
          if (!single) roots['right']!: duplicate ? 'Mirror' : 'Right',
        };
        Map<String, SearchPathFilter> plan() => SearchPathFilter.forWorkspace(
              roots: labels,
              multiRoot: !single,
              include: scenario['include'] as String? ?? '',
              exclude: scenario['exclude'] as String? ?? '',
            );
        if (scenario['error'] == true) {
          expect(plan, throwsFormatException, reason: scenario['id'] as String);
          continue;
        }
        final hits = await service.search(query, paths: plan()).toList();
        expect(
          hits.map((hit) => '${ids[hit.root]}/${hit.path}').toList()..sort(),
          scenario['expected'],
          reason: scenario['id'] as String,
        );
      }
    },
        skip: backend == SearchBackend.ripgrep && !_hasRipgrep()
            ? 'rg unavailable'
            : false);
  }

  test('only accepted hits consume the cap shared by all roots', () async {
    final temp = await Directory.systemTemp.createTemp('alula-src02-limit-');
    addTearDown(() => temp.delete(recursive: true));
    final roots = await createRoots(temp);
    final started = <String>[];
    final service = SearchService(
      root: roots['left']!,
      maxHits: 2,
      defaultBackend: SearchBackend.gitGrep,
      starter: (exe, args, {workingDirectory}) {
        started.add(workingDirectory!);
        return Process.start(exe, args, workingDirectory: workingDirectory);
      },
    );
    final plan = SearchPathFilter.forWorkspace(
      roots: {roots['left']!: 'Left', roots['right']!: 'Right'},
      multiRoot: true,
      include: 'shared/same.txt',
      exclude: '',
    );
    final hits = await service.search(query, paths: plan).toList();
    expect(started, [roots['left'], roots['right']]);
    expect(hits.map((hit) => (hit.root, hit.path)), [
      (roots['left'], 'shared/same.txt'),
      (roots['right'], 'shared/same.txt'),
    ]);
  });

  testWidgets(
      'search filters round-trip through the view and open the matching root',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-src02-workbench-');
    final roots = (await tester.runAsync(() => createRoots(temp)))!;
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
      session.save({
        'groups': const [],
        'workspaceFolders': roots.values.toList(),
        'workspaceFolderNames': {
          roots['left']!: 'Left',
          roots['right']!: 'Right'
        },
      }),
      isTrue,
    );
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoLsp: false,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        sessionStore: session,
        onCommandServiceReady: (value) => commands = value,
        searchProcessStarter: (exe, args, {workingDirectory}) {
          if (exe == 'rg') {
            throw ProcessException(exe, args, 'use Git fallback');
          }
          return Process.start(exe, args, workingDirectory: workingDirectory);
        },
      ),
    ));
    await tester.pumpAndSettle();
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    Finder field(String key) => find.byKey(ValueKey(key));

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(
              const Duration(milliseconds: 25),
            ));
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(finder, findsOneWidget);
    }

    final toggle = field('search-path-filters');
    final include = field('search-include');
    final exclude = field('search-exclude');
    await tester.tap(toggle);
    await tester.pump();
    await tester.enterText(field('search-input'), query);
    await tester.enterText(include, r'.\Right\shared\same.txt');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final right = find.text('Right/shared/same.txt · 行 2');
    final left = find.text('Left/shared/same.txt · 行 2');
    await waitFor(right);
    expect(left, findsNothing);
    await tester.tap(right);
    await waitFor(find.byWidgetPredicate((widget) =>
        widget is TextField &&
        (widget.controller?.text.startsWith('right header') ?? false)));
    final editor = tester.widget<TextField>(find.byWidgetPredicate((widget) =>
        widget is TextField &&
        (widget.controller?.text.startsWith('right header') ?? false)));
    expect(editor.controller!.selection.baseOffset, 'right header\n'.length);

    await tester.enterText(exclude, './Right/shared/same.txt');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(find.textContaining('0 个匹配'));
    expect(right, findsNothing);

    await tester.enterText(exclude, '');
    await tester.enterText(include, '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(find.textContaining('10 个匹配'));
  });
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
