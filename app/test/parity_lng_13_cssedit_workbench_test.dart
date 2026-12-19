import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_document_colors.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _formatDocument = 'editor.action.formatDocument';
const _formatSelection = 'editor.action.formatSelection';
const _picker = ValueKey('editor-color-picker');
const _presentation = ValueKey('editor-color-format');
const _applyColor = ValueKey('editor-color-apply');

void main() {
  setUp(mockNativeDragDrop);
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();
  final dialects = ValueVariant({'css', 'scss', 'less'});

  testWidgets('native stylesheet format and color edits preserve editor state',
      (tester) async {
    final dialect = dialects.currentValue!;
    final literal = dialect == 'scss' ? '#1234' : 'rgba(34,51,68,.5)';
    final hex = dialect == 'scss' ? '#11223344' : '#22334480';
    const before = '.before{margin:0;}\n';
    const after = '\n.after{padding:0;}\n';
    final selected = dialect == 'css'
        ? '/*😀*/.card{color:$literal;}'
        : '/*😀*/.card{.nested{color:$literal;}}';
    final original = '$before$selected$after';
    final scratch = Directory.systemTemp.createTempSync('alula-cssedit-');
    final root = Directory(p.join(scratch.path, 'root'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final input = File(p.join(root.path, 'theme.$dialect'));
    String disk(String text) => '\uFEFF${text.replaceAll('\n', '\r\n')}';
    input.writeAsStringSync(disk(original));
    final settings = File(p.join(root.path, '.vscode', 'settings.json'))
      ..parent.createSync();
    void writeSettings(bool enable, String braceStyle) {
      settings.writeAsStringSync(jsonEncode({
        '$dialect.format.enable': enable,
        '$dialect.format.braceStyle': braceStyle,
        'editor.defaultFormatter': 'vscode.css-language-features',
        'editor.colorDecoratorsActivatedOn': 'click',
        'editor.defaultColorDecorators': 'never',
        'editor.detectIndentation': false,
        'editor.indentSize': 2,
        'editor.tabSize': 2,
        'editor.insertSpaces': true,
        'editor.quickSuggestions': false,
      }));
    }

    writeSettings(true, 'collapse');
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspace': root.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 443001,
            'docs': [
              {'id': 443001, 'path': input.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1500, 1080);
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
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() predicate, String reason) async {
      for (var count = 0; count < 320 && !predicate(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(predicate(), isTrue, reason: reason);
    }

    Future<CommandExecutionStatus> finish(
      Future<CommandExecutionStatus> pending,
      String reason,
    ) async {
      CommandExecutionStatus? result;
      final future = pending.then((value) => result = value);
      await until(() => result != null, reason);
      return future;
    }

    Future<void> execute(String command) async {
      expect(await finish(commands.execute(command), command),
          CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final editable = find
        .descendant(of: fields.first, matching: find.byType(EditableText))
        .first;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(fields.first).inputWindow.document;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    String text() => document().resync().content;

    final core = AlulaCore.load();
    final swatches = find.byType(EditorColorSwatch);
    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            core.lsp.formattingProvider(document().id).document &&
            swatches.evaluate().length == 1,
        'native capabilities and semi-transparent color');
    final swatch = tester.widget<EditorColorSwatch>(swatches.first);
    expect(swatch.item.fromServer, isTrue);
    expect(
        swatch.item.value.a, closeTo(dialect == 'scss' ? 68 / 255 : .5, 1e-7));
    expect(text(), original);

    Future<void> select(int base, [int? extent]) async {
      await tester.showKeyboard(editable);
      tester.testTextInput.updateEditingValue(controller().value.copyWith(
            selection:
                TextSelection(baseOffset: base, extentOffset: extent ?? base),
          ));
      await tester.pump();
    }

    await select(before.length, before.length + selected.length);
    await execute(_formatSelection);
    final formatted = text();
    expect(formatted, startsWith('$before/*😀*/\n.card {\n'));
    expect(formatted, endsWith(after));
    if (dialect != 'css') {
      expect(formatted, contains('\n  .nested {\n    color: '));
    }
    expect(controller().selection.start, before.length);
    expect(controller().selection.end, formatted.length - after.length);
    expect(input.readAsBytesSync(), utf8.encode(disk(original)));
    await execute('editor.undo');
    await until(() => text() == original, 'undo only the selected format');

    await until(() => swatches.evaluate().length == 1, 'color after undo');
    await tester.tap(swatches.first);
    await until(
        () => find.byKey(_picker).evaluate().length == 1, 'picker opened');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(
        () => find.byKey(_picker).evaluate().isEmpty, 'picker cancelled');
    expect(text(), original);

    await tester.tap(swatches.first);
    final presentation = find.byKey(_presentation);
    await until(
      () =>
          presentation.evaluate().length == 1 &&
          tester.widget<TextButton>(presentation).enabled,
      'provider returns selectable color presentations',
    );
    if (find.text(hex).evaluate().isEmpty) {
      await tester.tap(presentation);
      await tester.pump();
    }
    expect(find.text(hex), findsOneWidget);
    await tester.tap(find.byKey(_applyColor));
    await until(() => text() == original.replaceFirst(literal, hex),
        'only the selected color literal changes');
    await execute('editor.undo');
    await until(() => text() == original, 'undo the color replacement');

    writeSettings(false, 'expand');
    await until(
        () => commands.context['editorHasDocumentFormattingProvider'] != true,
        'resource disables the provider');
    await execute(_formatDocument);
    expect(text(), original);
    writeSettings(true, 'expand');
    await until(
        () => commands.context['editorHasDocumentFormattingProvider'] == true,
        'resource re-enables the provider');

    await select(original.length);
    final stale = commands.execute(_formatDocument);
    const typed = '/* kept during formatting */\n';
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: original + typed,
      selection:
          TextSelection.collapsed(offset: original.length + typed.length),
    ));
    await tester.pump();
    await finish(stale, 'formatter returns after the edit');
    expect(text(), original + typed);
    expect(controller().selection.extentOffset, original.length + typed.length);
    await execute('editor.undo');
    await until(() => text() == original, 'undo the intervening edit');

    await execute(_formatDocument);
    final whole = text();
    expect(whole, startsWith('.before\n{\n  margin: 0;\n}'));
    expect(whole, contains('/*😀*/'));
    expect(whole, contains('.after\n{\n  padding: 0;\n}'));
    await execute(saveFileCommandId);
    await until(
        () =>
            base64Encode(input.readAsBytesSync()) ==
            base64Encode(utf8.encode(disk(whole))),
        'save preserves BOM and CRLF');
  }, variant: dialects, skip: !native);
}
