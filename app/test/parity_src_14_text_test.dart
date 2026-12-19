import 'dart:convert';
import 'dart:io';

import 'package:alula_app/search/search_path_filter.dart';
import 'package:alula_app/search/search_result_page.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_search_results.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

typedef MatchId = (String root, String path, int line, int start, int end);

void main() {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/src-14/text-batches.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final query = fixture['query'] as String;
  final size = fixture['pageSize'] as int;
  final counts = (fixture['pageCounts'] as List).cast<int>();
  final definitions = fixture['files'] as Map<String, dynamic>;
  final hasRipgrep = _available('rg');
  final hasNode = _available('node');
  late Directory temp;
  String root(String id) => p.join(temp.path, id);
  late Map<String, SearchPathFilter> paths;

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('alula-src14-text-');
    paths = {
      for (final id in definitions.keys) root(id): const SearchPathFilter.all(),
    };
    for (final entry in definitions.entries) {
      Directory(root(entry.key)).createSync();
      for (final file in (entry.value as Map<String, dynamic>).entries) {
        final info = file.value as Map<String, dynamic>;
        final delimiter = info['oneLine'] == true ? ' ' : '\n';
        final content =
            List.filled(info['count'] as int, query).join(delimiter);
        File(p.join(root(entry.key), file.key)).writeAsStringSync('$content\n');
      }
    }
  });
  tearDownAll(() => temp.deleteSync(recursive: true));

  Future<List<MatchId>> readPage(SearchResultPage page) async {
    final hits = SearchService(
      root: paths.keys.first,
      defaultBackend: SearchBackend.ripgrep,
      maxHits: page.remainingReads,
    ).search(query, deterministicOrder: true, paths: paths);
    return [
      await for (final hit in hits)
        for (final match in page.take(hit))
          (
            match.root!,
            match.path,
            match.line,
            match.matchRanges.single.startUtf16,
            match.matchRanges.single.endUtf16,
          ),
    ];
  }

  test('SRC-14 conserves all UTF-16 matches across bounded pages', () async {
    final all = <MatchId>[];
    SearchPageCursor? cursor;
    for (final count in counts) {
      final page = SearchResultPage(size: size, cursor: cursor);
      final hits = await readPage(page);
      expect(page.prefixVerified, isTrue);
      expect(hits, hasLength(count));
      all.addAll(hits);
      cursor = page.next;
    }
    expect(cursor, isNull);
    expect(all.toSet(), hasLength(fixture['total'] as int));
    expect(all, [
      for (var index = 0; index < 615; index++)
        (root('left'), 'a-dense.txt', 1, index * 4, index * 4 + 3),
      for (var line = 1; line <= 20; line++)
        (root('left'), 'z-tail.txt', line, 0, 3),
      for (var line = 1; line <= 420; line++)
        (root('right'), 'last.txt', line, 0, 3),
    ]);
  }, skip: !hasRipgrep);

  test('SRC-14 drops a cursor when a prefix match changes on disk', () async {
    final initial = SearchResultPage(size: size);
    expect(await readPage(initial), hasLength(size));
    final file = File(p.join(root('left'), 'a-dense.txt'));
    final original = file.readAsStringSync();
    file.writeAsStringSync(original.replaceFirst(query, 'old'));
    try {
      final stale = SearchResultPage(size: size, cursor: initial.next!);
      expect(await readPage(stale), isEmpty);
      expect(stale.prefixVerified, isFalse);
      expect(stale.next, isNull);
    } finally {
      file.writeAsStringSync(original);
    }
  }, skip: !hasRipgrep);

  testWidgets('Search continues to the tail and reaps a cancelled page worker',
      (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1320, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Process? worker;
    int? workerExit;
    var hold = false;
    addTearDown(() async {
      worker?.kill();
      await tester.pumpWidget(const SizedBox.shrink());
    });
    late CommandService commands;
    final session = SessionStore(path: p.join(temp.path, 'session.json'));
    expect(
        session.save({
          'groups': const [],
          'workspaceFolders': paths.keys.toList(),
          'workspaceFolderNames': {
            root('left'): 'Left',
            root('right'): 'Right'
          },
        }),
        isTrue);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoLsp: false,
          sessionStore: session,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(temp.path, 'keys.json')),
          onCommandServiceReady: (service) => commands = service,
          searchProcessStarter: (exe, args, {workingDirectory}) async {
            if (hold && exe == 'rg' && args.contains('--json')) {
              final started = await Process.start(
                'node',
                ['-e', 'setInterval(() => {}, 1000)'],
                workingDirectory: workingDirectory,
              );
              worker = started;
              started.exitCode.then((code) => workerExit = code);
              return started;
            }
            return Process.start(exe, args, workingDirectory: workingDirectory);
          },
        ),
      ));
      await commands.execute('view.search');
      await tester.pump();
      final input = find.byKey(const ValueKey('search-input'));
      final status = find.byKey(const ValueKey('search-status'));
      final more = find.byKey(const ValueKey('search-continue-results'));
      final cancel = find.byKey(const ValueKey('search-cancel'));
      bool shows(String value) =>
          tester.widget<Text>(status).data?.contains(value) ?? false;
      Future<void> firstPage() async {
        await tester.enterText(input, query);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await _wait(tester, () => more.evaluate().isNotEmpty);
        expect(shows('500 个匹配'), isTrue);
      }

      await firstPage();
      hold = true;
      await tester.tap(more);
      await _wait(tester, () => worker != null);
      await tester.tap(cancel);
      await _wait(tester, () => shows('搜索已取消') && workerExit != null);
      expect(workerExit, isNot(0));
      expect(more, findsNothing);

      hold = false;
      await firstPage();
      await tester.tap(more);
      await tester.pump();
      await _wait(tester, () => more.evaluate().isNotEmpty);
      expect(shows('500 个匹配'), isTrue);
      await tester.tap(more);
      await _wait(tester, () => shows('55 个匹配') && cancel.evaluate().isEmpty);
      expect(more, findsNothing);
      final scrollable = find
          .descendant(
            of: find.byType(WorkspaceSearchResults),
            matching: find.byType(Scrollable),
          )
          .last;
      final tail = find.text('Right/last.txt · 行 420');
      await tester.scrollUntilVisible(tail, 450, scrollable: scrollable);
      expect(tail.hitTestable(), findsOneWidget);

      await firstPage();
      await tester.enterText(input, 'different');
      await tester.tap(more);
      await _wait(tester, () => shows('搜索条件已变化'));
      expect(more, findsNothing);
    });
  }, skip: !hasRipgrep || !hasNode);
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 140 && !ready(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(ready(), isTrue);
}

bool _available(String executable) {
  try {
    return Process.runSync(executable, ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
