import 'dart:io';

import 'package:alula_app/editor/bundled_language_editing.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/native_drag_drop.dart';
import 'helpers/file_paths.dart';

Future<(TextEditingController, CommandService)> openFixture(
  WidgetTester tester,
  String filename,
  String source,
) async {
  mockNativeDragDrop();
  final temp = Directory.systemTemp.createTempSync('alula-lng-03-comments');
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(() => deleteWatchedFixture(temp));
  });
  final workspace = Directory('${temp.path}/workspace')..createSync();
  File('${workspace.path}/$filename').writeAsStringSync(source);
  File('${temp.path}/settings.json').writeAsStringSync('{}');
  late CommandService commands;
  await tester.pumpWidget(MaterialApp(
    home: WorkbenchPage(
      autoFolder: workspace.path,
      layoutStore: LayoutStore(path: '${temp.path}/layout.json'),
      sessionStore: SessionStore(path: '${temp.path}/session.json'),
      keybindingsStore: KeybindingsStore(path: '${temp.path}/keys.json'),
      recentHistoryPath: '${temp.path}/recent.json',
      onCommandServiceReady: (service) => commands = service,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.tap(find.text(filename).first);
  await tester.pump(const Duration(milliseconds: 300));
  final field = find.descendant(
    of: find.byType(RustTextInputField),
    matching: find.byType(TextField),
  );
  await tester.showKeyboard(field);
  await tester.pump();
  return (tester.widget<TextField>(field).controller!, commands);
}

Future<void> execute(WidgetTester tester, CommandService commands, String id,
    [Object? argument]) async {
  expect(await commands.execute(id, arguments: argument),
      CommandExecutionStatus.executed);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, TextEditingController controller,
    String character) async {
  final selection = controller.selection;
  final text = controller.text.replaceRange(
    selection.start,
    selection.end,
    character,
  );
  final handled = await tester.sendKeyDownEvent(
    LogicalKeyboardKey.keyA,
    character: character,
  );
  if (!handled) {
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: selection.start + character.length,
      ),
    ));
  }
  await tester.pump();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
  await tester.pump();
}

void main() {
  test('all declared configurations and effective default rules are present',
      () {
    expect(bundledLanguageEditingRules, hasLength(75));
    expect(
        bundledLanguageEditingRules.values.where(
          (rules) => rules.source?.startsWith('extensions/') ?? false,
        ),
        hasLength(69));
    expect(LanguageEditingRules.forLanguage('bat').lineComment, '@REM ');
    expect(
        LanguageEditingRules.forLanguage('makefile').lineCommentNoIndent, true);
    final plain = LanguageEditingRules.forLanguage('plaintext');
    expect(plain.lineComment, isNull);
    expect(plain.blockComment, isNull);
    expect(plain.brackets, hasLength(3));
    expect(plain.autoClosing, hasLength(3));
    expect(plain.surrounding, contains((open: '"', close: '"')));
    expect(LanguageEditingRules.forLanguage('bibtex').autoClosing, isEmpty);
  });

  testWidgets('HTML line command wraps the whole line and restores text',
      (tester) async {
    final (controller, commands) =
        await openFixture(tester, 'sample.html', '  🦊value\r\nnext');
    controller.selection = const TextSelection.collapsed(offset: 5);
    await tester.pump();
    await execute(tester, commands, 'editor.action.commentLine');
    expect(controller.text, '  <!-- 🦊value -->\nnext');
    expect(controller.selection, const TextSelection.collapsed(offset: 10));
    await execute(tester, commands, 'editor.undo');
    expect(controller.text, '  🦊value\nnext');
    expect(controller.selection, const TextSelection.collapsed(offset: 5));
  });

  testWidgets('HTML pairs and skips multi-character comment closers',
      (tester) async {
    final (controller, _) = await openFixture(tester, 'sample.html', '');
    for (final character in ['<', '!', '-', '-']) {
      await type(tester, controller, character);
    }
    expect(controller.text, '<!---->');
    expect(controller.selection, const TextSelection.collapsed(offset: 4));
    for (final character in ['-', '-', '>']) {
      await type(tester, controller, character);
    }
    expect(controller.text, '<!---->');
    expect(controller.selection, const TextSelection.collapsed(offset: 7));
  });

  testWidgets('jump and select use matching JS brackets outside quoted text',
      (tester) async {
    final (controller, commands) =
        await openFixture(tester, 'sample.js', '("🦊)")');
    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    await execute(tester, commands, 'editor.action.jumpToBracket');
    expect(controller.selection, const TextSelection.collapsed(offset: 6));
    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    await execute(tester, commands, 'editor.action.selectToBracket');
    expect(controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 7));
  });

  testWidgets('Make comments apply before recipe indentation', (tester) async {
    final (controller, commands) =
        await openFixture(tester, 'Makefile', '\techo');
    controller.selection = const TextSelection.collapsed(offset: 1);
    await tester.pump();
    await execute(tester, commands, 'editor.action.commentLine');
    expect(controller.text, '# \techo');
    await execute(tester, commands, 'editor.action.commentLine');
    expect(controller.text, '\techo');
  });

  testWidgets('Python quote rules distinguish strings, comments and code',
      (tester) async {
    final (controller, commands) =
        await openFixture(tester, 'sample.py', '# r\n"two words"\nr');
    controller.selection = const TextSelection.collapsed(offset: 3);
    await tester.pump();
    await type(tester, controller, '"');
    expect(controller.text, '# r"\n"two words"\nr');

    controller.selection = TextSelection.collapsed(
      offset: controller.text.indexOf(' ', 5),
    );
    await tester.pump();
    await type(tester, controller, '"');
    expect(controller.text, '# r"\n"two" words"\nr');
    await execute(tester, commands, 'editor.undo');

    controller.selection =
        TextSelection.collapsed(offset: controller.text.length);
    await tester.pump();
    await type(tester, controller, '"');
    expect(controller.text, '# r"\n"two words"\nr""');
  });

  testWidgets('mode switching and settings update the active edit rules',
      (tester) async {
    final (controller, commands) =
        await openFixture(tester, 'sample.txt', '🦊');
    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    await execute(tester, commands, 'editor.action.commentLine');
    expect(controller.text, '🦊');
    await execute(tester, commands,
        'workbench.action.editor.changeLanguageMode', 'python');
    await execute(tester, commands, 'editor.action.commentLine');
    expect(controller.text, '# 🦊');
    await execute(tester, commands, 'editor.undo');
    expect(controller.text, '🦊');

    controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();
    await type(tester, controller, '(');
    expect(controller.text, '🦊()');
    await execute(
        tester,
        commands,
        writeSettingsJsonCommandId,
        const SettingsJsonWrite(
          SettingsJsonScope.user,
          JsoncPropertyEdit.set(['editor.autoClosingBrackets'], 'never'),
        ));
    await tester.pump(const Duration(milliseconds: 450));
    await type(tester, controller, '[');
    expect(controller.text, '🦊([)');
  });
}
