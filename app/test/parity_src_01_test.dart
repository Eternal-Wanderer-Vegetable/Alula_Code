import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/src-01/search.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  final hasRipgrep = _hasRipgrep();
  late Directory workspace;

  setUpAll(() {
    workspace = Directory.systemTemp.createTempSync('alula-src-01-');
    for (final entry in (fixture['files'] as Map<String, dynamic>).entries) {
      File(p.join(workspace.path, entry.key)).writeAsStringSync(
        entry.value as String,
      );
    }
  });
  tearDownAll(() => workspace.deleteSync(recursive: true));

  for (final scenario in fixture['cases'] as List<dynamic>) {
    final entry = scenario as Map<String, dynamic>;
    test(entry['id'] as String,
        skip: hasRipgrep ? false : 'ripgrep unavailable', () async {
      final expected = entry['expected'] as Map<String, dynamic>;
      final service = SearchService(
        root: workspace.path,
        defaultBackend: SearchBackend.ripgrep,
      );
      final context = <String, List<List<Object>>>{};
      final results = service.search(
        entry['query'] as String,
        caseSensitive: entry['caseSensitive'] == true,
        wholeWord: entry['wholeWord'] == true,
        isRegExp: entry['isRegExp'] == true,
        contextLines: (entry['contextLines'] as int?) ?? 0,
        onContext: (line) => (context[line.path] ??= []).add(
          [line.line, line.lineText],
        ),
      );
      if (expected['error'] == true) {
        await expectLater(results.toList(), throwsFormatException);
        expect(context, isEmpty);
        return;
      }
      final matches = <String, List<List<int>>>{};
      await for (final hit in results) {
        final ranges = matches[hit.path] ??= [];
        for (final range in hit.matchRanges) {
          ranges.add([
            ..._position(hit, range.startUtf16),
            ..._position(hit, range.endUtf16),
          ]);
        }
      }
      expect(matches, expected['matches']);
      expect(context, expected['context']);
    });
  }

  test('multiple submatches on one line respect the occurrence limit',
      skip: hasRipgrep ? false : 'ripgrep unavailable', () async {
    final service = SearchService(
      root: workspace.path,
      defaultBackend: SearchBackend.ripgrep,
      maxHits: 1,
    );
    final context = <int>[];
    final hits = await service
        .search(
          'foo',
          contextLines: 1,
          onContext: (line) => context.add(line.line),
        )
        .toList();
    expect(hits, hasLength(1));
    expect(hits.single.matchRanges, hasLength(1));
    expect(context, [2]);
  });

  testWidgets('workbench searches, shows context and selects a CRLF range',
      skip: !hasRipgrep, (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1250, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = Directory.systemTemp.createTempSync('alula-src-01-state-');
    addTearDown(() => state.deleteSync(recursive: true));

    late CommandService commands;
    final status = find.byKey(const ValueKey('search-status'));
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
          layoutStore: LayoutStore(path: p.join(state.path, 'layout.json')),
          sessionStore: SessionStore(path: p.join(state.path, 'session.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(state.path, 'keys.json')),
          onCommandServiceReady: (value) => commands = value,
        ),
      ));
      await commands.execute('view.search');
      await tester.pump();
      await tester.tap(find.byMaterialTooltip('使用正则表达式'));
      await tester.pump();
      await tester.tap(find.byMaterialTooltip('上下文行数'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 行'));
      await tester.pumpAndSettle();

      final input = find.byKey(const ValueKey('search-input'));
      await tester.enterText(input, r'first\n第.');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _waitUntil(
          tester,
          () =>
              find.byKey(const ValueKey('search-cancel')).evaluate().isEmpty &&
              tester.widget<Text>(status).data!.contains('3 个匹配'));
      expect(find.text('before'), findsWidgets);
      expect(find.text('after'), findsWidgets);

      final hit = find.ancestor(
        of: find.text('unicode.txt · 行 5'),
        matching: find.byType(ListTile),
      );
      await tester.ensureVisible(hit.first);
      await tester.tap(hit.first);
      final editor = find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText),
      );
      await _waitUntil(
        tester,
        () =>
            editor.evaluate().isNotEmpty &&
            !tester
                .widget<EditableText>(editor.first)
                .controller
                .selection
                .isCollapsed,
      );
      final controller = tester.widget<EditableText>(editor.first).controller;
      expect(controller.selection.textInside(controller.text), 'first\n第二');

      await tester.enterText(input, 'first');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(tester.widget<TextField>(input).controller!.text, 'first\n');

      await tester.enterText(input, '[');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _waitUntil(
          tester, () => tester.widget<Text>(status).data!.contains('无效正则表达式'));
      expect(find.byKey(const ValueKey('search-hit-0')), findsNothing);
      expect(File(p.join(workspace.path, 'unicode.txt')).readAsStringSync(),
          (fixture['files'] as Map<String, dynamic>)['unicode.txt']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

List<int> _position(SearchHit hit, int offset) {
  final prefix = hit.lineText.substring(0, offset);
  return [
    hit.line + '\n'.allMatches(prefix).length,
    offset - (prefix.lastIndexOf('\n') + 1),
  ];
}

Future<void> _waitUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await tester.pump();
  }
  expect(ready(), isTrue);
}
