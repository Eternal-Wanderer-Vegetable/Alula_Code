import 'dart:async';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_language_snippets.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

String _withBomAndCrlf(String content) =>
    '\uFEFF${content.replaceAll('\n', '\r\n')}';

void main() {
  test('parity-cfg-13: language JSONC reads arrays, grouped snippets and BOM',
      () {
    final rows = parseUserLanguageSnippets(_withBomAndCrlf(r'''
{
  // UTF-16 and trailing comma boundaries
  "Rust example": {
    "prefix": ["clash", "rc", "rc"],
    "body": ["let ${1:value} = ${2:42};", "🔧$0"],
    "description": ["first", "second"],
  },
  "group": {
    "Without a prefix": {"body":"$0"}
  },
  "Invalid": {"prefix":"broken","body":42}
}
'''));
    expect(rows.map((row) => row.prefix), ['clash', 'rc', '']);
    expect(rows.first.body, r'let ${1:value} = ${2:42};' '\n' r'🔧$0');
    expect(rows.first.description, 'first\nsecond');
    expect(rows.last.name, 'Without a prefix');
    expect(() => parseUserLanguageSnippets('{"broken"'), throwsFormatException);
    expect(snippetLanguageId('sample.RS'), 'rust');
    expect(snippetLanguageId('sample.py'), 'python');
    expect(snippetLanguageId('sample.js'), 'javascript');
  });

  testWidgets(
      'parity-cfg-13: configure, choose, edit and invalidate language files',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-language-snippets');
    final workspace = Directory(p.join(temp.path, 'work'))..createSync();
    final user = Directory(p.join(temp.path, 'user'))..createSync();
    final rust = File(p.join(workspace.path, 'sample.rs'))
      ..writeAsStringSync('rust');
    final python = File(p.join(workspace.path, 'sample.py'))
      ..writeAsStringSync('python');
    final snippetDirectory = p.join(user.path, 'snippets');
    final rustFile = File(p.join(snippetDirectory, 'rust.json'));
    final pythonFile = File(p.join(snippetDirectory, 'python.json'));
    late CommandService commands;
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      temp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(user.path, 'keys.json')),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('quick-input'));
    final query = find.descendant(of: picker, matching: find.byType(TextField));
    final field = find.byKey(const ValueKey('rust-bounded-text-input'));
    final legacyTemplate = find.byKey(const ValueKey('snippet-template-input'));

    String text() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document
        .resync()
        .content;
    TextSelection selection() =>
        tester.widget<TextField>(field).controller!.selection;

    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        if (ready()) return;
      }
      fail('The language snippet action did not settle.');
    }

    Future<void> open(File file) async {
      await tester.tap(find.text(p.basename(file.path)).first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(field);
      await tester.pumpAndSettle();
    }

    Future<void> pick({bool hasCandidates = true}) async {
      unawaited(commands.execute('editor.action.insertSnippet'));
      await waitFor(() =>
          (hasCandidates ? picker : legacyTemplate).evaluate().isNotEmpty);
    }

    Future<void> undo() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await open(rust);
    await tester.tap(find.text('文件(F)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置片段'));
    await tester.pumpAndSettle();
    expect(find.text('选择片段语言'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('qi-Rust')));
    await waitFor(() =>
        rustFile.existsSync() &&
        field.evaluate().isNotEmpty &&
        text().startsWith('{'));
    expect(text(), '{\n}\n');

    rustFile.writeAsStringSync(_withBomAndCrlf(r'''
{
  // Rust's language file
  "Rust Counter": {
    "prefix": ["clash", "rc"],
    "body": ["let ${1:value} = ${2:42};", "$0"],
    "description": "Rust description",
  },
}
'''));
    await open(python);

    // Newly created language files take effect on the next picker invocation.
    pythonFile.writeAsStringSync(r'''
{
  "Python Counter": {
    "prefix": "clash",
    "body": "${1:item} = ${2:5}$0",
    "description": "Python description"
  }
}
''');
    tester.widget<TextField>(field).controller!.selection =
        const TextSelection(baseOffset: 0, extentOffset: 6);
    final originalSelection = selection();
    await pick();
    expect(find.text('clash (Python Counter)'), findsOneWidget);
    expect(find.text('clash (Rust Counter)'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(text(), 'python');
    expect(selection(), originalSelection);

    await pick();
    await tester.enterText(query, 'Python Counter');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('qi-clash (Python Counter)')));
    await tester.pumpAndSettle();
    expect(text(), 'item = 5');
    expect(selection().textInside(text()), 'item');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(selection().textInside(text()), '5');
    await undo();
    expect(text(), 'python');

    await open(rust);
    tester.widget<TextField>(field).controller!.selection =
        const TextSelection(baseOffset: 0, extentOffset: 4);
    await pick();
    await tester.enterText(query, 'clash');
    await tester.pumpAndSettle();
    expect(find.text('Rust description'), findsOneWidget);
    expect(find.text('clash (Python Counter)'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(text(), 'let value = 42;\n');
    expect(selection().textInside(text()), 'value');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(selection().textInside(text()), '42');
    await undo();
    expect(text(), 'rust');

    rustFile
        .writeAsStringSync(r'{"Changed":{"prefix":"fresh","body":"now$0"}}');
    await pick();
    expect(find.text('fresh (Changed)'), findsOneWidget);
    expect(find.text('clash (Rust Counter)'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    rustFile.writeAsStringSync('{invalid');
    await pick(hasCandidates: false);
    expect(find.text('fresh (Changed)'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(text(), 'rust');
    await open(python);
    await pick();
    expect(find.text('clash (Python Counter)'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    rustFile.deleteSync();
    await open(rust);
    await pick(hasCandidates: false);
    expect(find.text('fresh (Changed)'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(text(), 'rust');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
