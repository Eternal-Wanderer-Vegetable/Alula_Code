import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/editor_completion_edit.dart';
import 'package:alula_app/workbench/editor_suggest.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() {
  setUp(mockNativeDragDrop);

  test('completion ranges, preflight, and inverse operations use UTF-16', () {
    const original = '\ufeff😀\r\nkeep\r\ncall_tail\r\nend';
    final core = AlulaCore.load();
    final doc = core.openDoc(82800, original);
    addTearDown(doc.close);
    final readOnly = core.openDoc(82801, original, readOnly: true);
    addTearDown(readOnly.close);

    Map<String, Object?> range(int line, int start, int end) => {
          'start': {'line': line, 'character': start},
          'end': {'line': line, 'character': end},
        };
    const label = 'callable';
    final candidate = SuggestCandidate(
      label: label,
      insertText: label,
      source: 'LSP',
      metadata: {
        'textEdit': {
          'insert': range(2, 0, 4),
          'replace': range(2, 0, 9),
          'newText': label,
        },
        'additionalTextEdits': [
          {'range': range(1, 0, 0), 'newText': 'use demo;\r\n'},
          {'range': range(3, 0, 3), 'newText': 'ending'},
        ],
      },
    );
    final caret = original.indexOf('call') + 4;
    CompletionEdit resolve(bool replace, {int version = 1}) => completionEdit(
          candidate,
          doc,
          version: version,
          fallback: (start: caret - 4, end: caret),
          caret: caret,
          replace: replace,
        );
    expect(resolve(false).main.range, (start: caret - 4, end: caret));
    expect(resolve(true).main.range, (start: caret - 4, end: caret + 5));
    final edit = resolve(true);
    final plan = planCompletionEdit(
      edit,
      label,
      (range) => original.substring(range.start, range.end),
      documentLength: original.length,
    );
    expect(
        plan.insertionStart, original.indexOf('call') + 'use demo;\r\n'.length);
    expect(() => readOnly.applyWith(1, plan.forward),
        throwsA(isA<AlulaException>()));
    expect(readOnly.resync().content, original);
    doc.applyWith(1, plan.forward);
    expect(doc.resync().content,
        '\ufeff😀\r\nuse demo;\r\nkeep\r\ncallable\r\nending');
    doc.applyWith(doc.version, plan.inverse);
    expect(doc.resync().content, original);
    expect(() => resolve(true), throwsA(isA<CompletionApplyException>()));
    final overlap = CompletionEdit(edit.main, [edit.main], null);
    expect(
      () => planCompletionEdit(
        overlap,
        label,
        (_) => throw StateError('read before validation'),
        documentLength: original.length,
      ),
      throwsA(isA<CompletionApplyException>()),
    );
    expect(
      () => completionEdit(
        SuggestCandidate(
            label: label,
            insertText: label,
            source: 'LSP',
            metadata: {
              'textEdit': {'range': range(0, 2, 3), 'newText': label},
            }),
        doc,
        version: doc.version,
        fallback: (start: 1, end: 3),
        caret: 3,
        replace: false,
      ),
      throwsA(isA<CompletionApplyException>()),
    );
  });

  testWidgets(
      'LNG-06 applies edits, commit character, snippet, and command atomically',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-06-apply');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    const original = '// 🦀\n// imports\n😀call_tail\n';
    const expected =
        '// 🦀\nuse sample::call;\n// imports\n😀callable(arg, other);\n';
    String diskText(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final source = File(p.join(workspace.path, 'apply.rs'))
      ..writeAsStringSync(diskText(original));
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.suggest.insertMode': 'replace',
      'editor.quickSuggestions': false,
      'editor.acceptSuggestionOnCommitCharacter': true,
    }));
    final trace = File(p.join(scratch.path, 'completion.log'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final fixture = File.fromUri(
        Directory.current.parent.uri.resolve('target/debug/$binary'));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await flushLocalHistory(tester, profile);
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [fixture.path, trace.path, '20', 'apply-list'],
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));

    Future<void> until(bool Function() condition) async {
      for (var attempt = 0; attempt < 180 && !condition(); attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(condition(), isTrue,
          reason: trace.existsSync() ? trace.readAsStringSync() : 'no trace');
    }

    final treeNode = explorerFileNode(source.path);
    await until(() => treeNode.evaluate().isNotEmpty);
    await tester.tap(treeNode);
    final input = find.byType(RustTextInputField);
    final editField =
        find.descendant(of: input, matching: find.byType(EditableText));
    await until(() =>
        commands.context['lspReady'] == true &&
        editField.evaluate().isNotEmpty);
    final state = tester.state<RustTextInputFieldState>(input);
    final rust = tester.widget<RustTextInputField>(input).inputWindow.document;
    final controller = tester.widget<EditableText>(editField).controller;
    final caret = original.indexOf('call') + 4;
    tester.widget<EditableText>(editField).focusNode.requestFocus();
    state.setSelection(TextSelection.collapsed(offset: caret));
    await tester.pump();
    expect(rust.resync().content, original);

    final primary = find.widgetWithText(ListTile, 'callable');
    final conflicting = find.widgetWithText(ListTile, 'callConflict');
    List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];
    final startRequest = commands.execute('editor.completion');
    await until(() => conflicting.evaluate().isNotEmpty);
    await startRequest;

    await tester.tap(conflicting);
    await tester.pumpAndSettle();
    expect(rust.resync().content, original);
    expect(
        events().where((event) => event.startsWith('workspace/executeCommand')),
        isEmpty);
    expect(primary, findsOneWidget);

    final typed = controller.value;
    tester.testTextInput.updateEditingValue(typed.copyWith(
      text: typed.text.replaceRange(caret, caret, ';'),
      selection: TextSelection.collapsed(offset: caret + 1),
    ));
    await until(() => rust.resync().content == expected);
    await until(() =>
        events().any((event) => event.startsWith('workspace/executeCommand ')));
    final recorded = events();
    final change = recorded.lastIndexOf('textDocument/didChange');
    final command = recorded
        .indexWhere((event) => event.startsWith('workspace/executeCommand '));
    expect(change, greaterThanOrEqualTo(0));
    expect(command, greaterThan(change));
    expect(
        jsonDecode(
            recorded[command].substring('workspace/executeCommand '.length)),
        {
          'command': 'alula.fixture.acceptCompletion',
          'arguments': ['receipt', 7],
        });
    expect(controller.selection.textInside(controller.text), 'arg');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(controller.selection.textInside(controller.text), 'arg');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(controller.selection.textInside(controller.text), 'other');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(controller.selection.isCollapsed, isTrue);
    expect(controller.selection.extentOffset, expected.length - 1);

    await sendDefaultSaveChord(tester);
    await until(() =>
        listEquals(source.readAsBytesSync(), utf8.encode(diskText(expected))));
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(modifier);
    await until(() => rust.resync().content == original);
    await tester.pumpAndSettle();
    expect(controller.selection.extentOffset, caret);
    expect(
        events().where((event) => event.startsWith('workspace/executeCommand')),
        hasLength(1));

    Future<void> showSuggestions() async {
      final request = commands.execute('editor.completion');
      await until(() => primary.evaluate().isNotEmpty);
      await request;
    }

    await showSuggestions();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final plain = find.widgetWithText(ListTile, 'callPlain');
    expect(tester.widget<ListTile>(plain).selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.semicolon, character: ';');
    await until(() =>
        rust.resync().content ==
        original.replaceFirst('call_tail', 'callPlain;'));
    expect(
        events().where((event) => event.startsWith('workspace/executeCommand')),
        hasLength(1));
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(modifier);
    await until(() => rust.resync().content == original);
    await tester.pumpAndSettle();

    await showSuggestions();
    final earlierVersion = tester.widget<ListTile>(primary).onTap!;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(tester.widget<ListTile>(conflicting).selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.semicolon, character: ';');
    final literalInput = original.replaceRange(caret, caret, ';');
    await until(() => rust.resync().content == literalInput);
    earlierVersion();
    await tester.pumpAndSettle();
    expect(rust.resync().content, literalInput);
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(modifier);
    await until(() => rust.resync().content == original);
    await tester.pumpAndSettle();

    await showSuggestions();
    final outdatedClick = tester.widget<ListTile>(primary).onTap!;
    await commands.execute('editor.addCursorAbove');
    await tester.pumpAndSettle();
    expect(tester.widget<RustTextInputField>(input).additionalSelections,
        hasLength(1));
    outdatedClick();
    await tester.pumpAndSettle();
    expect(rust.resync().content, original);
    expect(
        events().where((event) => event.startsWith('workspace/executeCommand')),
        hasLength(1));
  });
}
