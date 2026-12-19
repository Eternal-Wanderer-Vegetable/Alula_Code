import 'dart:convert';
import 'dart:io';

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
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/src-06/result-view.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final rootLabels = (fixture['roots'] as List).cast<String>();
  final roots = {for (final label in rootLabels) p.absolute(label): label};
  final batches = (fixture['batches'] as List).cast<List>();

  List<SearchResultLine> entries(List batch) => [
        for (final entry in batch)
          for (final line in entry['lines'] as List)
            SearchHit(
              root: p.absolute(entry['root'] as String),
              path: entry['path'] as String,
              line: line as int,
              lineText: 'needle $line',
            ),
      ];

  testWidgets('SRC-06 keeps groups, removals and focus across batches',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final lines = entries(batches[0]);
    SearchResultLine? opened;
    Future<void> render({bool searching = true}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: WorkspaceSearchResults(
          lines: lines,
          roots: roots,
          preview: (line) => Text(line.lineText),
          open: (line) => opened = line,
          header: const SizedBox.shrink(),
          searching: searching,
          refreshing: false,
          searched: true,
          limit: 500,
          truncated: false,
        )),
      ));
      await tester.pumpAndSettle();
    }

    Finder row(String title, {int index = 0}) => find.ancestor(
          of: find.text(title).at(index),
          matching: find.byType(ListTile),
        );
    void count(String stage) {
      final [matches, files] = fixture[stage] as List;
      expect(find.text('$matches 个匹配，$files 个文件'), findsOneWidget);
    }

    await render();
    count('afterFirst');
    expect(find.text('same.txt'), findsNWidgets(2));
    expect(find.text('pkg'), findsNWidgets(2)); // list path descriptions
    await tester.tap(find.byMaterialTooltip('显示为文件夹树'));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(row('pkg')).title, isA<Text>());
    await tester.tap(row('pkg'));
    await tester.pumpAndSettle();
    expect(find.text('Left/pkg/same.txt · 行 1'), findsNothing);
    expect(find.text('Right/pkg/same.txt · 行 1'), findsOneWidget);

    await tester.tap(row('beta'));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(row('beta')).selected, isTrue);
    lines.addAll(entries(batches[1]));
    await render(searching: false);
    count('afterSecond');
    expect(tester.widget<ListTile>(row('beta')).selected, isTrue);
    expect(find.text('Left/pkg/same.txt · 行 5'), findsNothing);
    expect(find.text('Right/pkg/same.txt · 行 4'), findsOneWidget);

    await tester.tap(find.byMaterialTooltip('显示为文件列表'));
    await tester.pumpAndSettle();
    await tester.tap(find.byMaterialTooltip('排序搜索结果'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('匹配数降序'));
    await tester.pumpAndSettle();
    final countOrder = (fixture['countOrder'] as List).cast<String>();
    for (var i = 1; i < countOrder.length; i++) {
      expect(
        tester.getTopLeft(row(p.basename(countOrder[i - 1]))).dy,
        lessThan(tester.getTopLeft(row(p.basename(countOrder[i]))).dy),
      );
    }

    final removal = fixture['dismiss'] as Map;
    final location = "${removal['root']}/${removal['path']} · 行 ";
    await tester.tap(row('$location${removal['line']}'));
    await tester.pump();
    expect(opened?.line, removal['line']);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    count('afterDismiss');
    expect(find.text('$location${removal['line']}'), findsNothing);
    expect(
        tester
            .widget<ListTile>(row('$location${removal['nextLine']}'))
            .selected,
        isTrue);

    final early = row('early.md');
    await tester
        .tap(find.descendant(of: early, matching: find.byMaterialTooltip('移除此搜索结果')));
    await tester.pumpAndSettle();
    lines.addAll(entries([batches.first[1]]));
    await render(searching: false);
    expect(find.text('early.md'), findsNothing);
    expect(find.text('6 个匹配，3 个文件'), findsOneWidget);
  });

  testWidgets('SRC-06 distinguishes empty, truncation and failure',
      (tester) async {
    Future<void> render(
      List<SearchResultLine> lines, {
      String? outcome,
      bool truncated = false,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: WorkspaceSearchResults(
          lines: lines,
          roots: roots,
          preview: (line) => Text(line.lineText),
          open: (_) {},
          header: const SizedBox.shrink(),
          searching: false,
          refreshing: false,
          searched: true,
          limit: 4,
          truncated: truncated,
          outcome: outcome,
        )),
      ));
    }

    await render([]);
    expect(find.text('无搜索结果 · 0 个匹配，0 个文件'), findsOneWidget);
    await render(entries(batches[0]));
    expect(find.textContaining('已达'), findsNothing);
    await render(entries(batches[0]), truncated: true);
    expect(find.text('4 个匹配，3 个文件 · 已达 4 个匹配的上限'), findsOneWidget);
    await render([], outcome: '搜索失败：无效正则表达式');
    expect(find.text('搜索失败：无效正则表达式'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('workspace flags both an exact limit and a truncated result',
      (tester) async {
    mockNativeDragDrop();
    // Session persistence includes the query. Keep it out of ripgrep's input.
    final profile = Directory.systemTemp.createTempSync('alula-src06-');
    final root = Directory(p.join(profile.path, 'workspace'))..createSync();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      profile.deleteSync(recursive: true);
    });
    final exact = List.filled(500, 'exact').join(' ');
    final extra = List.filled(501, 'extra').join(' ');
    final below = List.filled(499, 'below').join(' ');
    File(p.join(root.path, 'limits.txt'))
        .writeAsStringSync('$below\n$exact\n$extra');
    late CommandService commands;
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          autoLsp: false,
          layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
          sessionStore:
              SessionStore(path: p.join(profile.path, 'session.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(profile.path, 'keys.json')),
          onCommandServiceReady: (value) => commands = value,
        ),
      ));
      await commands.execute('view.search');
      await tester.pump();
      final input = find.byKey(const ValueKey('search-input'));
      final searching = find.byKey(const ValueKey('search-cancel'));
      final status = find.byKey(const ValueKey('search-status'));
      Future<String> search(String word) async {
        await tester.enterText(input, word);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        for (var i = 0; i < 100 && searching.evaluate().isNotEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(searching, findsNothing);
        return tester.widget<Text>(status).data!;
      }

      expect(await search('below'), endsWith('499 个匹配，1 个文件'));
      expect(await search('exact'), contains('已达 500 个匹配的上限'));
      expect(await search('extra'), contains('已达 500 个匹配的上限'));
    });
  }, skip: !_hasRipgrep());
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
