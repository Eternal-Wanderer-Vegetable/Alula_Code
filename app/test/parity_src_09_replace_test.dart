import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/workspace_edit.dart';
import 'package:alula_app/search/search_replace_plan.dart';
import 'package:alula_app/search/search_result_page.dart';
import 'package:alula_app/search/search_service.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = (jsonDecode(
          File('../tools/vscode-parity/fixtures/src-09/replace.json')
              .readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  final available = _hasRipgrep();

  for (final (index, values) in fixture.indexed) {
    test('SRC-09 fixed replacement fixture ${index + 1}', () async {
      final root = Directory.systemTemp.createTempSync('alula-src09-plan-');
      addTearDown(() => root.deleteSync(recursive: true));
      final file = File(p.join(root.path, 'sample.txt'));
      final raw = values['source'] as String;
      final text = raw.replaceAll('\r\n', '\n');
      file.writeAsStringSync(raw);
      final options = (
        query: values['query'] as String,
        replacement: values['replacement'] as String,
        isRegExp: values['type'] == 'regex',
        caseSensitive: values['caseSensitive'] as bool,
        preserveCase: values['preserveCase'] as bool,
      );
      final page = SearchResultPage(size: 500);
      final hits = [
        await for (final hit in SearchService(
          root: root.path,
          defaultBackend: SearchBackend.ripgrep,
        ).search(options.query,
            isRegExp: options.isRegExp, caseSensitive: options.caseSensitive))
          ...page.take(hit),
      ];
      expect(hits.length, greaterThan(1));
      final snapshot = WorkspaceDocumentSnapshot(
          id: 1, uri: file.uri.toString(), version: 7, text: text);
      for (final (scope, expected) in [
        (hits.take(1).toList(), values['single']),
        (hits, values['all']),
      ]) {
        final edit = await prepareSearchReplacement(
          sources: [(snapshot: snapshot, hits: scope)],
          options: options,
          cancelSignal: Completer<void>().future,
        );
        final plan = const WorkspaceEditPlanner().plan(edit!, [snapshot]);
        expect(plan.documents.single.before, text);
        expect(plan.documents.single.baseVersion, 7);
        expect(plan.documents.single.after, expected);
        expect(file.readAsStringSync(), raw);
      }
      final stale = WorkspaceDocumentSnapshot(
        id: snapshot.id,
        uri: snapshot.uri,
        version: 8,
        text: 'changed\n$text',
      );
      await expectLater(
        prepareSearchReplacement(
          sources: [(snapshot: stale, hits: hits)],
          options: options,
          cancelSignal: Completer<void>().future,
        ),
        throwsA(isA<WorkspaceEditException>()),
      );
    }, skip: !available);
  }

  testWidgets('SRC-09 previews single, file and all without writing on cancel',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-src09-review-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    final raw = fixture.first['source'] as String;
    final first = File(p.join(root.path, 'open.txt'))..writeAsStringSync(raw);
    final second = File(p.join(root.path, 'closed.txt'))
      ..writeAsBytesSync([0xEF, 0xBB, 0xBF, ...utf8.encode(raw)]);
    final diskBefore = second.readAsBytesSync();
    tester.view.physicalSize = const Size(1360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temp.delete(recursive: true));
    });
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        autoLsp: false,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 150 && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    await tester.pump(const Duration(milliseconds: 600));
    await commands.execute('workbench.action.quickOpen', arguments: first.path);
    final item = find.byKey(const ValueKey('qi-open.txt'));
    await waitFor(() => item.evaluate().isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    final editor = find.byType(RustTextInputField);
    await waitFor(() => editor.evaluate().isNotEmpty);
    final input =
        find.descendant(of: editor, matching: find.byType(EditableText));
    final dirty = '${raw.replaceAll('\r\n', '\n')}dirty marker\n';
    await tester.enterText(input, dirty);
    await tester.pumpAndSettle();
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('使用正则表达式'));
    await tester.tap(find.byKey(const ValueKey('search-replace-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('search-replace-input')),
        fixture.first['replacement'] as String);
    await tester.enterText(find.byKey(const ValueKey('search-input')),
        fixture.first['query'] as String);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final dialog = find.byKey(const ValueKey('search-replace-preview-dialog'));
    final all = find.byKey(const ValueKey('search-replace-all'));

    await waitFor(() => tester.widget<IconButton>(all).onPressed != null);
    final match = find.byTooltip('预览替换此匹配').first;
    final file = find.byTooltip('预览替换此文件').first;
    for (final (button, edits, documents) in [
      (match, 1, 1),
      (file, 2, 1),
      (all, 2, 2),
    ]) {
      await tester.tap(button);
      await waitFor(() => dialog.evaluate().isNotEmpty);
      final checkboxes =
          find.descendant(of: dialog, matching: find.byType(CheckboxListTile));
      expect(checkboxes, findsNWidgets(edits));
      final resource2 =
          find.byKey(const ValueKey('search-replace-preview-resource-1'));
      expect(resource2, documents == 2 ? findsOneWidget : findsNothing);
      expect(find.descendant(of: dialog, matching: find.text('βeta↵ALPHA!')),
          findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await waitFor(() => dialog.evaluate().isEmpty);
      expect(tester.widget<RustTextInputField>(editor).inputWindow.text, dirty);
      expect(first.readAsStringSync(), raw);
      expect(second.readAsBytesSync(), diskBefore);
    }
    await tester.tap(all);
    await waitFor(() => dialog.evaluate().isNotEmpty);
    await tester.tap(find.widgetWithText(FilledButton, '确认方案'));
    await waitFor(() => dialog.evaluate().isEmpty);
    expect(find.textContaining('已确认 4 处替换预览'), findsOneWidget);
    expect(tester.widget<RustTextInputField>(editor).inputWindow.text, dirty);
    expect(second.readAsBytesSync(), diskBefore);
  }, skip: !available);
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
