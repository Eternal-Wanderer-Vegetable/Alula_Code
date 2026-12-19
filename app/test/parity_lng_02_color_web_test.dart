import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  testWidgets('HTML script tokens follow a multiline edit and editor undo',
      (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1440, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = Directory.systemTemp.createTempSync('alula-lng-02-web');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(directory));
    });

    final fixture = jsonDecode(
      File('test/fixtures/parity_lng_02_colors.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final cases = fixture['cases'] as Map<String, Object?>;
    final html = cases['extensions/html/package.json#/contributes/grammars/1']
        as Map<String, Object?>;
    final raw = html['source']! as String;
    final edited =
        (html['edited']! as Map<String, Object?>)['source']! as String;
    // The decoded buffer uses LF and keeps BOM and CRLF as file options.
    String bufferText(String text) {
      final content = text.startsWith('\uFEFF') ? text.substring(1) : text;
      return content.replaceAll('\r\n', '\n');
    }

    final page = File(p.join(directory.path, 'page.html'))
      ..writeAsStringSync(raw);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: directory.path,
      layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
      sessionStore: SessionStore(path: p.join(directory.path, 'session.json')),
      keybindingsStore:
          KeybindingsStore(path: p.join(directory.path, 'keys.json')),
      recentHistoryPath: p.join(directory.path, 'recent.json'),
      onCommandServiceReady: (service) => commands = service,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('page.html').first);
    await tester.pumpAndSettle();

    final editor = find.byType(RustTextInputField).first;
    final field = find.descendant(of: editor, matching: find.byType(TextField));
    final document =
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    final initialText = document.resync().content;
    expect(initialText, bufferText(raw));

    Future<List<Map<String, Object?>>> tokens(String source) async {
      final request = (
        docId: document.id,
        version: document.version,
        language: 'html',
        startUtf16: 0,
        endUtf16: source.length,
      );
      final result = await tester.runAsync(() => readSyntaxView(request));
      return result!;
    }

    bool hasRegex(List<Map<String, Object?>> tokens) => tokens.any(
          (token) => (token['scopes']! as List).contains('string.regexp.js'),
        );

    final initial = await tokens(initialText);
    expect(hasRegex(initial), isFalse);
    final newText = bufferText(edited);
    await tester.enterText(field, newText);
    await tester.pumpAndSettle();
    expect(document.resync().content, newText);
    expect(hasRegex(await tokens(newText)), isTrue);

    expect(
        await commands.execute('editor.undo'), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(document.resync().content, initialText);
    expect(await tokens(initialText), initial);
    expect(page.readAsBytesSync(), utf8.encode(raw));
  });
}
