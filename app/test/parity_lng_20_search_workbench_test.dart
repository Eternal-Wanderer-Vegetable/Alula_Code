import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/search/search_result_language.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/definition_peek.dart';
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
  final data = jsonDecode(
      File('../tools/vscode-parity/fixtures/src-12/search-editor.json')
          .readAsStringSync()) as Map;
  final name = data['relative'] as String;
  final source = data['source'] as String;
  final content = '# Query: Needle😀\n# Flags: RegExp\n\n${data['body']}';

  test('search-result desktop provider ranges and incomplete headers', () {
    final lines = content.split('\n');
    expect(searchHeaderSuggestions(lines, 2, 0).map((r) => r.label),
        ['# Including:', '# Excluding:', '# ContextLines:']);
    expect(searchHeaderSuggestions(lines, 1, 15).map((r) => r.label),
        ['CaseSensitive', 'IgnoreExcludeSettings', 'WordMatch']);
    expect(searchHeaderSuggestions(lines, 5, 0), isEmpty);
    expect(searchHeaderSuggestions(['#'], 0, 1).first.text, ' Query: ');
    final file = searchResultSections(content).single;
    expect([file.label, file.line, file.end - file.start], [name, 5, 7]);
    expect(file.rows.where((r) => r.match).map((r) => r.sourceLine), [1, 2]);
    expect(file.rows[1].start + 15,
        content.indexOf('Needle😀\n  3:') + 'Needle😀'.length);
    expect(searchResultSections('# Query: x\n\nNo Results'), isEmpty);
    const text = '😀.txt:\r\n  4: a⟪ 3 characters skipped ⟫😀b\r\n';
    final row = searchResultSections(text).single.rows.single;
    expect(row.start, text.indexOf('a⟪'));
    expect(row.spans.last.column, 4);
    expect(row.matches('aXXX😀b'), isTrue);
    expect(row.matches('aXXX😀c'), isFalse);
    final tail =
        searchResultSections('a.txt:\n  1: aaa⟪ 2 characters skipped ⟫')
            .single
            .rows
            .single;
    expect(tail.matches('aaa!!'), isTrue);
    expect(tail.matches('aaa'), isFalse);
  });

  for (final mode in [
    'definition',
    'peek',
    'trigger',
    'link',
    'stale',
    'invalid',
    'empty',
    'completion'
  ]) {
    testWidgets('search-result $mode', (tester) async {
      mockNativeDragDrop();
      final scratch =
          Directory.systemTemp.createTempSync('alula-search-result-');
      final root = Directory(p.join(scratch.path, 'root'))..createSync();
      final searched = File(p.join(root.path, name))
        ..writeAsStringSync('\ufeff$source');
      final text = switch (mode) {
        'invalid' => content.replaceFirst('$name:', '../missing.txt:'),
        'empty' => '# Query: Needle😀\n\nNo Results',
        'stale' => content.replaceFirst('prefix Needle', 'prefix Former'),
        _ => content
      };
      final saved = File(p.join(root.path, 'saved.code-search'))
        ..writeAsStringSync('\ufeff${text.replaceAll('\n', '\r\n')}');
      final bytes = saved.readAsBytesSync();
      tester.view.physicalSize = const Size(1540, 1120);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(scratch));
      });
      final session = SessionStore(path: p.join(scratch.path, 'session.json'))
        ..save({
          'v': 1,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 435001,
              'docs': [
                {'id': 435001, 'path': saved.path}
              ]
            }
          ],
        });
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: root.path,
        autoLsp: false,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(scratch.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(scratch.path, 'keys.json')),
        onCommandServiceReady: (value) => commands = value,
      )));
      Future<void> until(bool Function() condition, String label) async {
        for (var pass = 0; pass < 500 && !condition(); pass++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(condition(), isTrue, reason: label);
      }

      final editor = find.byType(RustTextInputField);
      RustTextInputField view() => tester.widget<RustTextInputField>(editor);
      final editable = find
          .descendant(of: editor, matching: find.byType(EditableText))
          .first;
      Future<void> caret(int offset) async {
        await tester.showKeyboard(editable);
        final value = tester.widget<EditableText>(editable).controller.value;
        tester.testTextInput.updateEditingValue(
            value.copyWith(selection: TextSelection.collapsed(offset: offset)));
        await tester.pump();
      }

      Future<void> execute(String command) async {
        CommandExecutionStatus? status;
        final request = commands.execute(command).then((v) => status = v);
        await until(() => status != null, command);
        expect(await request, CommandExecutionStatus.executed);
        await tester.pumpAndSettle();
      }

      await until(() => editable.evaluate().isNotEmpty, 'restore');
      expect(view().languageId, 'search-result');
      final original = view().inputWindow.text;
      expect(original.replaceAll('\r\n', '\n'), text);
      if (mode == 'peek') {
        await caret(original.indexOf(name) + 1);
        await execute('editor.action.revealDefinition');
        final peek = tester.widget<DefinitionPeek>(find.byType(DefinitionPeek));
        expect(peek.entries.map((e) => e.target.line), [1, 2]);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(view().inputWindow.text, original);
      } else if (mode == 'trigger') {
        final start = original.indexOf('\n\n') + 1;
        await caret(start);
        tester.testTextInput.updateEditingValue(TextEditingValue(
            text: original.replaceRange(start, start, '#'),
            selection: TextSelection.collapsed(offset: start + 1)));
        await tester.pump();
        final item = find.byWidgetPredicate((w) =>
            w is ListTile &&
            w.title is Text &&
            (w.title as Text).data == '# Including:');
        await until(() => item.evaluate().isNotEmpty, 'directive');
        await tester.tap(item);
        await until(() => view().inputWindow.text.contains('\n# Including: \n'),
            'directive applied');
      } else if (mode == 'completion') {
        await caret(original.indexOf('# Flags: RegExp') + '# Flags: '.length);
        final request = commands.execute('editor.completion');
        final item = find.byWidgetPredicate((w) =>
            w is ListTile &&
            w.title is Text &&
            (w.title as Text).data == 'CaseSensitive');
        await until(() => item.evaluate().isNotEmpty, 'flag');
        await tester.tap(item);
        expect(await request, CommandExecutionStatus.executed);
        await until(
            () => view()
                .inputWindow
                .text
                .contains('# Flags: CaseSensitive RegExp'),
            'insert');
        await execute('editor.undo');
        expect(view().inputWindow.text, original);
      } else if (mode == 'link') {
        await caret(original.indexOf(name) + 1);
        final request = commands.execute('workbench.action.gotoSymbol');
        await until(
            () => find.byKey(ValueKey('qi-$name')).evaluate().isNotEmpty,
            'file symbol');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(await request, CommandExecutionStatus.executed);
        await caret(original.indexOf(name) + 1);
        await execute('editor.action.openLink');
        await until(
            () => view().inputWindow.text.contains('next suffix'), 'file link');
      } else if (mode == 'definition') {
        await caret(original.indexOf('  2: prefix') + 20);
        await execute('editor.action.revealDefinition');
        await until(
            () =>
                view().inputWindow.text.contains('next suffix') &&
                view().languageId != 'search-result',
            'target');
        expect(view().inputWindow.initialValue.selection.extentOffset,
            view().inputWindow.text.indexOf('Needle😀') + 8);
      } else {
        final offset = original.indexOf('prefix');
        await caret(offset < 0 ? original.indexOf('No Results') : offset);
        await execute('editor.action.revealDefinition');
        expect(view().inputWindow.text, original);
        expect(
            find.textContaining(switch (mode) {
              'stale' => '匹配已过期',
              'invalid' => '无法定位搜索结果文件',
              _ => '未找到'
            }),
            findsWidgets);
        await execute('rerunSearchEditorSearch');
        await until(
            () =>
                view().inputWindow.text != original &&
                view().inputWindow.text.contains('prefix Needle😀'),
            'recover by rerun');
        expect(view().inputWindow.text, contains('$name:'));
        await execute('editor.undo');
        expect(view().inputWindow.text, original);
      }
      expect(saved.readAsBytesSync(), bytes);
      expect(searched.readAsStringSync(), source);
    });
  }
}
