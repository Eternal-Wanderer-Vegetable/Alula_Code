import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/editor_signature_help.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  test('parameter offsets are UTF-16 and repeated names keep their occurrence',
      () {
    final ranged = SignatureInformation.fromJson({
      'label': 'f(x: 😀, x?: i32)',
      'parameters': [
        {
          'label': [5, 7]
        },
        {
          'label': [9, 16]
        },
        {
          'label': [5, 6]
        },
      ],
      'activeParameter': 1,
    });
    expect(signatureParameterIndex(ranged, 0), 1);
    expect(signatureHighlight(ranged, 0), const TextRange(start: 5, end: 7));
    expect(signatureHighlight(ranged, 1), const TextRange(start: 9, end: 16));
    expect(signatureHighlight(ranged, 2), isNull);
    final textual = SignatureInformation.fromJson({
      'label': 'f(x, x)',
      'parameters': [
        {'label': 'x'},
        {'label': 'x'},
      ],
    });
    expect(signatureHighlight(textual, 1), const TextRange(start: 5, end: 6));
  });

  for (final enabled in [true, false]) {
    testWidgets(
        enabled
            ? 'Signature Help updates overloads, nesting, close, and undo'
            : 'Signature Help disable stops typing triggers but keeps the command',
        (tester) async {
      final scratch =
          Directory.systemTemp.createTempSync('alula-lng-07-signature');
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final workspace = Directory(p.join(scratch.path, 'workspace'))
        ..createSync();
      final source = File(p.join(workspace.path, 'source.rs'))
        ..writeAsStringSync('// header\n😀outer');
      File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
        'editor.parameterHints.enabled': enabled,
        'editor.quickSuggestions': false,
        'editor.autoClosingBrackets': 'never',
      }));
      final trace = File(p.join(scratch.path, 'signature.log'));
      final release = File(p.join(scratch.path, 'signature.signature-release'));
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester
          .runAsync(() => trust.setTrust(workspace.path, trusted: true));
      final binary = Platform.isWindows
          ? 'async_completion_fake_lsp.exe'
          : 'async_completion_fake_lsp';
      final fixture = File.fromUri(
          Directory.current.parent.uri.resolve('target/debug/$binary'));
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
      tester.view.physicalSize = const Size(1050, 700);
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
          autoLsp: true,
          languageServerCommand: [
            fixture.path,
            trace.path,
            '0',
            'signature-list'
          ],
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

      List<String> events() =>
          trace.existsSync() ? trace.readAsLinesSync() : [];
      List<Map<String, dynamic>> requests() => [
            for (final line in events())
              if (line.startsWith('textDocument/signatureHelp {'))
                jsonDecode(line.substring('textDocument/signatureHelp '.length))
                    as Map<String, dynamic>,
          ];
      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 180 && !ready(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(ready(), isTrue, reason: events().join('\n'));
      }

      final tree = explorerFileNode(source.path);
      await until(() => tree.evaluate().isNotEmpty);
      await tester.tap(tree);
      final input = find.byType(RustTextInputField);
      final editable =
          find.descendant(of: input, matching: find.byType(EditableText));
      await until(() =>
          editable.evaluate().isNotEmpty &&
          commands.context['editorHasSignatureHelpProvider'] == true &&
          events().contains('textDocument/didOpen'));
      final editor = tester.state<RustTextInputFieldState>(input);
      final focus = tester.widget<EditableText>(editable).focusNode;
      final rust =
          tester.widget<RustTextInputField>(input).inputWindow.document;
      final popup = find.byKey(const ValueKey('editor-signature-help'));
      final label = find.byKey(const ValueKey('signature-label'));
      final overload = find.byKey(const ValueKey('signature-overload'));
      final sourceText = source.readAsStringSync();
      var text = sourceText;
      editor.setSelection(TextSelection.collapsed(offset: text.length));
      editor.requestFocus();
      await tester.pumpAndSettle();

      Future<void> type(String suffix) async {
        text += suffix;
        tester.testTextInput.updateEditingValue(TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ));
        await tester.pump(const Duration(milliseconds: 50));
      }

      String highlight() {
        final span = tester.widget<Text>(label).textSpan! as TextSpan;
        return span.children!
            .cast<TextSpan>()
            .firstWhere(
              (child) => child.style?.fontWeight == FontWeight.bold,
            )
            .text!;
      }

      await type('(');
      if (!enabled) {
        await tester.pump(const Duration(milliseconds: 300));
        expect(popup, findsNothing);
        expect(requests(), isEmpty);
        final modifier = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(modifier);
        await until(() => popup.evaluate().isNotEmpty);
        expect(requests().single['context']['triggerKind'], 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(popup, findsNothing);
        expect(focus.hasFocus, isTrue);
        return;
      }
      await until(() => popup.evaluate().isNotEmpty);
      expect(highlight(), 'arg: 😀');
      expect(requests().first['position'], {'line': 1, 'character': 10});
      expect(requests().first['context'], {
        'triggerKind': 2,
        'triggerCharacter': '(',
        'isRetrigger': false,
      });
      expect(tester.widget<Text>(overload).data, '1/2');
      expect(find.text('Required argument'), findsOneWidget);
      expect(find.text('Outer docs'), findsOneWidget);
      expect(find.byKey(const ValueKey('hover-documentation-code')),
          findsOneWidget);
      final bounds = tester.getRect(popup);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(1050));
      expect(bounds.bottom, lessThanOrEqualTo(700));
      expect(focus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(tester.widget<Text>(overload).data, '2/2');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(tester.widget<Text>(overload).data, '1/2');
      await tester.tap(find.byKey(const ValueKey('signature-next')));
      await tester.pump();
      expect(tester.widget<Text>(overload).data, '2/2');

      await type(',');
      await until(() => popup.evaluate().isNotEmpty && requests().length >= 2);
      final comma = requests().last['context'] as Map<String, dynamic>;
      expect(comma['triggerCharacter'], ',');
      expect(comma['isRetrigger'], isTrue);
      expect(comma['activeSignatureHelp']['activeSignature'], 1);
      expect(tester.widget<Text>(overload).data, '2/2');
      expect(highlight(), 'arg?: bool');
      expect(find.text('Optional argument'), findsOneWidget);

      await type('inner');
      await type('(');
      await until(() =>
          requests().any((request) => request['position']['character'] == 17));
      await type(')');
      await until(() => popup.evaluate().isNotEmpty);
      release.createSync();
      await until(() => events().contains('signature inner sent'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<Text>(label).textSpan!.toPlainText(),
          startsWith('outer('));
      expect(events(), contains(r'$/cancelRequest'));

      await type(',inner');
      await type('(');
      bool shows(String function) =>
          label.evaluate().isNotEmpty &&
          tester
              .widget<Text>(label)
              .textSpan!
              .toPlainText()
              .startsWith(function);
      await until(() => shows('inner('));
      expect(highlight(), 'x: i32');
      await type(')');
      await until(() => shows('outer('));

      await type(')');
      await until(() =>
          popup.evaluate().isEmpty &&
          requests().last['context']['triggerCharacter'] == ')');
      await tester.pump(const Duration(milliseconds: 160));
      expect(popup, findsNothing);
      expect(rust.resync().content, text);

      await type('\nouter');
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 440)));
      await type('(');
      await until(() => popup.evaluate().isNotEmpty);
      final beforeUndo = requests().length;
      await commands.execute('editor.undo');
      await until(() => requests().length > beforeUndo);
      expect(requests().last['context']['triggerKind'], 3);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(popup, findsNothing);
      expect(rust.resync().content, text.substring(0, text.length - 1));
      expect(source.readAsStringSync(), sourceText);
    });
  }
}
