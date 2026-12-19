import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/search/search_path_filter.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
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
      final git = await Process.run('git', [
        'init',
        '-q',
      ], workingDirectory: root);
      expect(git.exitCode, 0, reason: git.stderr.toString());
    }
    return roots;
  }

  final hasRipgrep = _hasRipgrep();
  for (final backend in SearchBackend.values) {
    test(
      'SRC-02 shared Code-OSS cases through $backend',
      () async {
        final temp = await Directory.systemTemp.createTemp('alula-src02-');
        addTearDown(() => temp.delete(recursive: true));
        final roots = await createRoots(temp);
        final service = SearchService(
          root: roots['left']!,
          defaultBackend: backend,
        );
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
            expect(
              plan,
              throwsFormatException,
              reason: scenario['id'] as String,
            );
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
      skip: backend == SearchBackend.ripgrep && !hasRipgrep
          ? 'rg unavailable'
          : false,
    );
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

  test(
    'filtered files emit no context and ripgrep shares its occurrence cap across roots',
    skip: !hasRipgrep,
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'alula-src02-context-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final roots = await createRoots(temp);
      for (final MapEntry(key: label, value: root) in roots.entries) {
        await File(p.join(root, 'shared', 'cap.txt'))
            .writeAsString('$label context\nneedle needle\n');
        await File(p.join(root, 'shared', 'excluded.txt'))
            .writeAsString('excluded context\nneedle needle\n');
      }
      final paths = SearchPathFilter.forWorkspace(
        roots: {roots['left']!: 'Left', roots['right']!: 'Right'},
        multiRoot: true,
        include: './Left/shared/*.txt, ./Right/shared/*.txt',
        exclude: 'excluded.txt, same.txt, private',
      );
      final contextLines = <SearchContextLine>[];
      final hits =
          await SearchService(
                root: roots['left']!,
                defaultBackend: SearchBackend.ripgrep,
                maxHits: 3,
              )
              .search(
                'needle',
                wholeWord: true,
                contextLines: 1,
                paths: paths,
                onContext: contextLines.add,
              )
              .toList();
      expect(hits.map((hit) => (hit.root, hit.path, hit.matchCount)), [
        (roots['left'], 'shared/cap.txt', 2),
        (roots['right'], 'shared/cap.txt', 1),
      ]);
      expect(
        contextLines.map((line) => (line.root, line.path, line.lineText)),
        [
          (roots['left'], 'shared/cap.txt', 'left context'),
          (roots['right'], 'shared/cap.txt', 'right context'),
        ],
      );
    },
  );

  testWidgets(
    'search filters round-trip through the view and open the matching root',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync(
        'alula-src02-workbench-',
      );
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
            roots['right']!: 'Right',
          },
        }),
        isTrue,
      );
      late CommandService commands;
      var useRipgrep = false;
      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            autoLsp: false,
            layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
            keybindingsStore: KeybindingsStore(
              path: p.join(temp.path, 'keys.json'),
            ),
            sessionStore: session,
            onCommandServiceReady: (value) => commands = value,
            searchProcessStarter: (exe, args, {workingDirectory}) {
              if (exe == 'rg' && !useRipgrep) {
                throw ProcessException(exe, args, 'use Git fallback');
              }
              return Process.start(
                exe,
                args,
                workingDirectory: workingDirectory,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await commands.execute('view.search');
      await tester.pumpAndSettle();
      Finder field(String key) => find.byKey(ValueKey(key));

      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 80 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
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
      await waitFor(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              (widget.controller?.text.startsWith('right header') ?? false),
        ),
      );
      final editor = tester.widget<TextField>(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              (widget.controller?.text.startsWith('right header') ?? false),
        ),
      );
      expect(editor.controller!.selection.baseOffset, 'right header\n'.length);

      await tester.enterText(exclude, './Right/shared/same.txt');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await waitFor(find.textContaining('0 个匹配'));
      expect(right, findsNothing);

      await tester.enterText(exclude, '');
      await tester.enterText(include, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await waitFor(find.textContaining('10 个匹配'));

      if (hasRipgrep) {
        await tester.runAsync(() async {
          for (final MapEntry(key: label, value: root) in roots.entries) {
            await File(
              p.join(root, 'shared', 'multiline.txt'),
            ).writeAsString('$label before\r\nfirst\r\n第二\r\n$label after\r\n');
          }
        });
        await tester.enterText(field('search-input'), '');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await waitFor(find.textContaining('0 个匹配'));
        useRipgrep = true;
        await tester.tap(find.byMaterialTooltip('使用正则表达式'));
        await tester.pump();
        await tester.tap(find.byMaterialTooltip('上下文行数'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1 行'));
        await tester.pumpAndSettle();
        await tester.enterText(field('search-input'), r'first\n第.');
        await tester.enterText(include, './Right/shared/multiline.txt');
        await tester.testTextInput.receiveAction(TextInputAction.done);

        final context = find.text('Right/shared/multiline.txt · 行 1');
        await waitFor(context);
        expect(find.text('left before'), findsNothing);
        await tester.tap(context);
        final multilineEditor = find.descendant(
          of: find.byType(RustTextInputField),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is EditableText &&
                widget.controller.text.startsWith('right before'),
          ),
        );
        await waitFor(multilineEditor);
        final controller = tester
            .widget<EditableText>(multilineEditor)
            .controller;
        expect(controller.selection.baseOffset, 0);

        await tester.tap(find.text('Right/shared/multiline.txt · 行 2'));
        for (var i = 0; i < 80 && controller.selection.isCollapsed; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(controller.selection.textInside(controller.text), 'first\n第二');
      }
    },
  );
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
