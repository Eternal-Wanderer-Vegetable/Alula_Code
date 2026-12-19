import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/find_replace.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/editor_suggest_words.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart'
    show kMiddleMouseButton, PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() {
  setUp(mockNativeDragDrop);

  test('word snapshots are bounded, versioned, and pruned', () {
    final core = AlulaCore.load();
    var id = 82700;
    AlulaDoc document(String text) {
      final doc = core.openDoc(id++, text);
      addTearDown(doc.close);
      return doc;
    }

    final first = document('﻿🌱 sample\r\n12 0x10 duplicate ${'a' * 65}');
    final second = document('duplicate current kept');
    final huge =
        document('oversize\n${'x' * SuggestWordIndex.maxDocumentUtf16}');
    final index = SuggestWordIndex();
    List<String> collect(List<AlulaDoc> sources, {String? excluding}) =>
        index.collect(sources, defaultFindWordPattern, excluding: excluding);
    final words = collect([first, second, huge], excluding: 'current');
    expect(words, containsAll(['sample', 'duplicate', 'kept']));
    expect(words.where((word) => word == 'duplicate'), hasLength(1));
    expect(words,
        isNot(contains(anyOf('oversize', '12', '0x10', 'current', 'a' * 65))));
    second
        .apply([const TextOp.delete(0, 22), const TextOp.insert(0, 'updated')]);
    expect(collect([first, second]), contains('updated'));
    expect(collect([first]), isNot(contains('updated')));
    final exceeding = List.generate(
      SuggestWordIndex.maxDocuments + 1,
      (index) => document('source$index'),
    );
    expect(collect(exceeding), hasLength(SuggestWordIndex.maxDocuments));
    final dense =
        document(List.generate(600, (index) => 'term$index').join('\n'));
    expect(collect([dense]), hasLength(SuggestWordIndex.maxWords));
    expect(
      suggestWordAtCaret('😀\r\nfoo-bar', 8, RegExp(r'[\w-]+')),
      (start: 4, prefix: 'foo-', text: 'foo-bar'),
    );
    expect(suggestWordAtCaret('😀', 1, RegExp('.')), isNull);
  });

  testWidgets('local words and snippets share Suggest without a server',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-06-words');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final config = Directory(p.join(workspace.path, '.vscode'))..createSync();
    const draft = 'signalBudget signalLocal\n😀 sig';
    const other = 'signalBudget signalNeighbor sig 123\n';
    const replaced = 'signalBudget signalReplacement\n';
    const different = 'signalForeign\n';
    File(p.join(workspace.path, 'main.rs')).writeAsStringSync(draft);
    final sourceFile = File(p.join(workspace.path, 'neighbor.rs'))
      ..writeAsStringSync(other);
    File(p.join(workspace.path, 'source.py')).writeAsStringSync(different);
    File(p.join(config.path, 'fixture.code-snippets')).writeAsStringSync(
      jsonEncode({
        'Signal snippet': {
          'prefix': 'signalBudget',
          'body': r'${1:name} = ${2:value}$0',
        },
      }),
    );
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.wordBasedSuggestions': 'matchingDocuments',
      'editor.snippetSuggestions': 'top',
      '[python]': {'editor.wordBasedSuggestions': 'currentDocument'},
      '[plaintext]': {'editor.wordBasedSuggestions': 'off'},
      '[markdown]': {
        'editor.wordBasedSuggestions': 'allDocuments',
        'editor.snippetSuggestions': 'bottom',
      },
    }));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: false,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));

    final input = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: input, matching: find.byType(EditableText));
    Future<void> until(bool Function() ready) async {
      for (var attempt = 0; attempt < 150 && !ready(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(ready(), isTrue);
    }

    void focusAtEnd() {
      final text = tester.widget<EditableText>(editable);
      text.focusNode.requestFocus();
      tester.state<RustTextInputFieldState>(input).setSelection(
            TextSelection.collapsed(offset: text.controller.text.length),
          );
    }

    Future<void> open(String file, String text) async {
      final node = explorerFileNode(p.join(workspace.path, file));
      await until(() => node.evaluate().isNotEmpty);
      final point = tester.getCenter(node);
      final first = await tester.startGesture(point);
      await first.up();
      final second = await tester.startGesture(point);
      await second.up();
      await until(() =>
          editable.evaluate().length == 1 &&
          tester.widget<EditableText>(editable).controller.text == text);
      focusAtEnd();
      await tester.pumpAndSettle();
    }

    void edit(String text) {
      tester.state<RustTextInputFieldState>(input).setEditingValue(
            TextEditingValue(
                text: text,
                selection: TextSelection.collapsed(offset: text.length)),
          );
    }

    Finder row(String label, String source) => find.ancestor(
          of: find.text(source),
          matching: find.widgetWithText(ListTile, label),
        );
    Finder word(String label) => row(label, '文档单词');
    final snippet = row('signalBudget', '工作区片段');
    Future<void> suggest(Finder expected) async {
      final invoked = commands.execute('editor.completion');
      await until(() => expected.evaluate().isNotEmpty);
      await invoked;
    }

    await open('source.py', different);
    await open('neighbor.rs', other);
    final sourceId =
        tester.widget<RustTextInputField>(input).inputWindow.document.id;
    await open('main.rs', draft);
    expect(commands.context['lspReady'], isNot(true));
    edit(draft.substring(0, draft.length - 1));
    await tester.pump(const Duration(milliseconds: 250));
    edit(draft);
    await until(() => word('signalNeighbor').evaluate().isNotEmpty);
    expect(word('signalBudget'), findsOneWidget);
    expect(word('sig'), findsNothing);
    expect(word('signalForeign'), findsNothing);
    expect(tester.getTopLeft(snippet).dy,
        lessThan(tester.getTopLeft(word('signalBudget')).dy));

    await open('neighbor.rs', other);
    edit(replaced);
    await sendDefaultSaveChord(tester);
    await until(() => sourceFile.readAsStringSync() == replaced);
    await open('main.rs', draft);
    await suggest(word('signalReplacement'));
    expect(word('signalNeighbor'), findsNothing);
    sourceFile.writeAsStringSync('signalBudget signalDiskUpdate\n');
    await until(() => word('signalDiskUpdate').evaluate().isNotEmpty);
    expect(word('signalReplacement'), findsNothing);

    final sourceTab = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> &&
          key.value.startsWith('editor-tab-label-') &&
          key.value.endsWith('-$sourceId');
    });
    final middle = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    await middle.down(tester.getCenter(sourceTab));
    await middle.up();
    await until(() =>
        sourceTab.evaluate().isEmpty &&
        word('signalDiskUpdate').evaluate().isEmpty);
    expect(word('signalLocal'), findsOneWidget);
    expect(snippet, findsOneWidget);
    await tester.tap(word('signalLocal'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<RustTextInputField>(input)
          .inputWindow
          .document
          .resync()
          .content,
      'signalBudget signalLocal\n😀 signalLocal',
    );
    edit(draft);
    await tester.pump(const Duration(milliseconds: 250));

    Future<void> changeLanguage(String language) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await commands.execute('workbench.action.editor.changeLanguageMode',
          arguments: language);
      await tester.pumpAndSettle();
      focusAtEnd();
      await tester.pump();
    }

    await changeLanguage('python');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await until(() => word('signalLocal').evaluate().isNotEmpty);
    expect(word('signalForeign'), findsNothing);

    await changeLanguage('markdown');
    await suggest(word('signalForeign'));
    expect(tester.getTopLeft(snippet).dy,
        greaterThan(tester.getTopLeft(word('signalBudget')).dy));

    await changeLanguage('plaintext');
    await suggest(snippet);
    expect(find.text('文档单词'), findsNothing);
    await tester.tap(snippet);
    await tester.pumpAndSettle();
    final controller = tester.widget<EditableText>(editable).controller;
    expect(controller.text, 'signalBudget signalLocal\n😀 name = value');
    expect(controller.selection.textInside(controller.text), 'name');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(controller.selection.textInside(controller.text), 'value');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(controller.selection.isCollapsed, isTrue);
    expect(controller.selection.extentOffset, controller.text.length);
    expect(
        tester
            .widget<RustTextInputField>(input)
            .inputWindow
            .document
            .resync()
            .content,
        controller.text);
  });
}
