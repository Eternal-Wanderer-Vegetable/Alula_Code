import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/search/search_editor_document.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/local_history.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/src-12/search-editor.json')
          .readAsStringSync()) as Map<String, dynamic>;
  final query = fixture['query'] as String;
  final include = fixture['include'] as String;
  final exclude = fixture['exclude'] as String;
  final name = fixture['relative'] as String;
  final body = fixture['body'] as String;

  test('SRC-12 round-trips the pinned query header and result lines', () {
    final config = SearchEditorSettings(
      query: query,
      include: include,
      exclude: exclude,
      contextLines: 1,
      caseSensitive: true,
      isRegExp: true,
      useExcludes: false,
    );
    final disk = config.serialize(body);
    final reopened = SearchEditorDocument.parse(disk.replaceAll('\n', '\r\n'));
    expect(reopened.settings.query, query);
    expect(reopened.settings.include, include);
    expect(reopened.settings.exclude, exclude);
    expect(reopened.settings.contextLines, 1);
    expect(reopened.settings.isRegExp, isTrue);
    expect(reopened.settings.caseSensitive, isTrue);
    expect(reopened.settings.useExcludes, isFalse);
    expect(reopened.body, body);
    expect(reopened.resultLines.values.map((entry) => entry.path),
        List.filled(4, name));
    expect(reopened.resultLines.values.map((entry) => entry.isMatch),
        [false, true, true, false]);
    expect(() => SearchEditorDocument.parse('# Query: bad\\q\n\n'),
        throwsFormatException);
  });

  testWidgets(
      'SRC-12 creates, cancels saving, reopens and navigates .code-search',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-src12-test-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    File(p.join(root.path, name))
        .writeAsStringSync(fixture['source'] as String);
    final saved = File(p.join(root.path, 'saved.code-search'));
    final invalid = File(p.join(root.path, 'invalid.code-search'))
      ..writeAsStringSync('# Query: bad\\q\n\nno valid results');
    tester.view.physicalSize = const Size(1360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await flushLocalHistory(tester, temp);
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
    await tester.pump(const Duration(milliseconds: 600));

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 200 && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    final queryLabel = find.byKey(const ValueKey('search-editor-query'));
    final locations = find.byKey(const ValueKey('search-editor-locations'));
    final saveField = find.byKey(const ValueKey('save-as-path'));
    final editor = find.byType(RustTextInputField);
    RustTextInputField view() => tester.widget<RustTextInputField>(editor);
    final panel = find.byKey(const ValueKey('quick-input'));
    Future<void> open(File file) async {
      await commands.execute('workbench.action.quickOpen',
          arguments: file.path);
      final item = find.byKey(ValueKey('qi-${p.basename(file.path)}'));
      await waitFor(() => item.evaluate().isNotEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await waitFor(
          () => panel.evaluate().isEmpty && editor.evaluate().isNotEmpty);
    }

    await commands.execute('view.search');
    await tester.pumpAndSettle();
    await tester.tap(find.byMaterialTooltip('使用正则表达式'));
    await tester.tap(find.byMaterialTooltip('区分大小写'));
    await tester.tap(find.byKey(const ValueKey('search-path-filters')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('search-include')), include);
    await tester.enterText(
        find.byKey(const ValueKey('search-exclude')), exclude);
    await tester.tap(
        find.byKey(const ValueKey('search-use-excludes-and-ignore-files')));
    await tester.tap(find.byMaterialTooltip('上下文行数'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 行'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('search-input')), query);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final create = find.byKey(const ValueKey('search-open-editor'));
    await waitFor(() => create.evaluate().isNotEmpty);
    await tester.tap(create);
    await waitFor(() => queryLabel.evaluate().isNotEmpty);
    final generated = view().inputWindow.text;
    expect(SearchEditorDocument.parse(generated).body, body);

    Future<void> showSave() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await waitFor(() => saveField.evaluate().isNotEmpty);
    }

    await showSave();
    expect(tester.widget<TextFormField>(saveField).initialValue,
        endsWith('.code-search'));
    await tester.enterText(saveField, saved.path);
    await tester.tap(find.text('取消').last);
    await waitFor(() => saveField.evaluate().isEmpty);
    expect(saved.existsSync(), isFalse);
    expect(view().inputWindow.text, generated);

    await showSave();
    await tester.enterText(saveField, saved.path);
    await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
    await waitFor(() => saved.existsSync() && saveField.evaluate().isEmpty);
    expect(saved.readAsStringSync(), generated);
    await commands.execute('workbench.action.closeActiveEditor');
    await tester.pumpAndSettle();
    expect(queryLabel, findsNothing);

    await open(saved);
    await waitFor(() => queryLabel.evaluate().isNotEmpty);
    final reopened = SearchEditorDocument.parse(view().inputWindow.text);
    expect(reopened.settings.query, query);
    expect(reopened.settings.contextLines, 1);
    expect(reopened.settings.include, include);
    expect(reopened.settings.exclude, exclude);
    expect(reopened.settings.useExcludes, isFalse);
    expect(reopened.body, body);
    expect(view().languageId, 'search-result');
    expect(view().showLineNumbers, isFalse);
    await waitFor(() => view().syntaxTokens.isNotEmpty);
    final tokens = view().syntaxTokens;
    expect((tokens.first['scopes'] as List).first, 'text.searchResult');
    for (final prefix in ['matchLinePrefix', 'contextLinePrefix']) {
      final token = tokens.firstWhere((token) => (token['scopes'] as List)
          .contains('meta.resultLinePrefix.$prefix.search'));
      expect(view().syntaxTokenStyle!(token)?.fontWeight, FontWeight.bold);
    }
    final header = generated.indexOf('$name:');
    final link = view().documentLinkAt!(header)!;
    expect([link.startUtf16, link.endUtf16], [header, header + name.length + 1]);
    expect(Uri.parse(link.uri).toFilePath(), p.join(root.path, name));
    expect(view().documentLinkAt!(generated.indexOf('prefix Needle')), isNull);
    await tester.tap(locations);
    await waitFor(() => panel.evaluate().isNotEmpty);
    final first = find.byKey(const ValueKey('qi-prefix Needle😀'));
    await waitFor(() => first.evaluate().isNotEmpty);
    await tester.tap(first);
    await waitFor(() =>
        queryLabel.evaluate().isEmpty &&
        view().inputWindow.text.contains('next suffix'));
    expect(view().inputWindow.initialValue.selection.baseOffset, 14);
    expect(view().inputWindow.initialValue.selection.extentOffset, 27);

    await open(invalid);
    expect(find.byKey(const ValueKey('search-editor-invalid')), findsOneWidget);
    expect(locations, findsNothing);
  }, skip: !_hasRipgrep());
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
