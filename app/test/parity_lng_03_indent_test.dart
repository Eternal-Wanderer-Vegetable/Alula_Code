import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/bundled_language_editing.dart';
import 'package:alula_app/editor/language_document_rules.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const indentation = (tabSize: 2, indentSize: 2, insertSpaces: true);

Future<(TextEditingController, CommandService)> openFixture(
  WidgetTester tester,
  String filename,
  String source,
) async {
  mockNativeDragDrop();
  final temp = Directory.systemTemp.createTempSync('alula-lng-03-indent');
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(() => deleteWatchedFixture(temp));
  });
  final workspace = Directory('${temp.path}/workspace')..createSync();
  File('${workspace.path}/$filename').writeAsStringSync(source);
  File('${temp.path}/settings.json').writeAsStringSync(
    '{"editor.detectIndentation":false,"editor.tabSize":2}',
  );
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
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
  final field = find.descendant(
    of: find.byType(RustTextInputField),
    matching: find.byType(TextField),
  );
  await tester.showKeyboard(field);
  await tester.pumpAndSettle();
  return (tester.widget<TextField>(field).controller!, commands);
}

Future<void> execute(WidgetTester tester, CommandService commands, String id,
    [Object? argument]) async {
  expect(await commands.execute(id, arguments: argument),
      CommandExecutionStatus.executed);
  await tester.pumpAndSettle();
}

void main() {
  void platformTest(
    String name,
    Future<void> Function(WidgetTester) test,
  ) {
    testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await test(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/lng-03/language-document-rules.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;

  test('fixed word and Enter fixtures match the bundled configuration', () {
    for (final row in fixture['word'] as List) {
      final language = row['language'] as String;
      final rules = language == 'invalid'
          ? const LanguageEditingRules(wordPattern: LanguagePattern('['))
          : LanguageEditingRules.forLanguage(language);
      final match = configuredWordMatch(rules, row['text'], row['caret']);
      expect(match == null ? null : [match.start, match.end], row['range'],
          reason: '$language ${row['text']}');
    }
    const strategies = ['none', 'keep', 'brackets', 'advanced', 'full'];
    for (final row in fixture['enter'] as List) {
      final language = row['language'] as String;
      final result = configuredEnter(
        LanguageEditingRules.forLanguage(language),
        indentation,
        strategies[row['strategy'] as int],
        before: row['before'],
        after: row['after'],
        previous: row['previous'],
      );
      expect(result.text, row['text'], reason: '$language ${row['before']}');
      expect(result.caret, row['caret'], reason: '$language ${row['before']}');
    }
  });

  test('Rust matching plans reproduce fixed folds and reindent through ABI',
      () {
    final core = AlulaCore.load();
    for (final row in fixture['folding'] as List) {
      final language = row['language'] as String;
      final rules = LanguageEditingRules.forLanguage(language).folding;
      final lines = (row['lines'] as List).cast<String>();
      final plan = core.configuredLinePlan(
        [for (final text in lines) classifyFolding(text, rules, 2)],
        offSide: rules.offSide,
      );
      expect([
        for (final (start, end) in plan) [start, end]
      ], row['ranges'], reason: language);
    }
    for (final row in fixture['reindent'] as List) {
      final language = row['language'] as String;
      final lines = (row['lines'] as List).cast<String>();
      final rules = LanguageEditingRules.forLanguage(language).indentation;
      if (rules != null) {
        final plan = core.configuredLinePlan(
          [
            for (final text in lines)
              classifyIndentation(
                text,
                rules,
                2,
                startsInString: false,
              )
          ],
          indentSize: 2,
        );
        for (final (line, columns) in plan) {
          lines[line] = ' ' * columns + lines[line].trimLeft();
        }
      }
      expect(lines, row['expectedLines'], reason: language);
    }

    const invalid = LanguageFoldingRules(
      start: LanguagePattern('['),
      end: LanguagePattern('^END'),
    );
    expect(classifyFolding('END', invalid, 2), (0, 0));
    expect(() => core.configuredLinePlan(List.filled(8193, (0, 0))),
        throwsA(isA<AlulaException>()));
    expect(
        () => core.configuredLinePlan(List.filled(4097, (0, 0)), indentSize: 2),
        throwsA(isA<AlulaException>()));
  });

  platformTest('desktop double click uses HTML word boundaries and UTF-16',
      (tester) async {
    const source = '<div data-cafe\u0301="value"></div>';
    final (controller, _) = await openFixture(tester, 'sample.html', source);
    final editable = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    final caret = editable
        .getLocalRectForCaret(TextPosition(offset: source.indexOf('cafe') + 2));
    final click =
        editable.localToGlobal(Offset(caret.left + .1, caret.center.dy));
    await tester.tapAt(click, kind: PointerDeviceKind.mouse);
    await tester.tapAt(click, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(controller.selection.textInside(controller.text), 'data-cafe\u0301');
  });

  platformTest('HTML Enter honors live settings and preserves undo boundaries',
      (tester) async {
    const source = '<main></main>';
    final (controller, commands) =
        await openFixture(tester, 'sample.html', source);
    const original = TextSelection.collapsed(offset: 6);
    controller.selection = original;
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, '<main>\n  \n</main>');
    expect(controller.selection, const TextSelection.collapsed(offset: 9));
    await execute(tester, commands, 'editor.undo');
    expect(controller.text, source);
    expect(controller.selection, original);
    await execute(
        tester,
        commands,
        writeSettingsJsonCommandId,
        const SettingsJsonWrite(SettingsJsonScope.user,
            JsoncPropertyEdit.set(['editor.autoIndent'], 'none')));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, '<main>\n</main>');
    expect(controller.selection, const TextSelection.collapsed(offset: 7));
  });

  platformTest('reindent applies to selected lines, then all lines, with undo',
      (tester) async {
    const source = '<main>\n<div>\ncafe\u0301\n</div>\n</main>';
    final (controller, commands) =
        await openFixture(tester, 'sample.html', source);
    final caret = source.indexOf('cafe') + 2;
    controller.selection = TextSelection.collapsed(offset: caret);
    await tester.pump();
    await execute(tester, commands, 'editor.action.reindentselectedlines');
    const selected = '<main>\n<div>\n  cafe\u0301\n</div>\n</main>';
    expect(controller.text, selected);
    expect(controller.selection.extentOffset, caret + 2);
    await execute(tester, commands, 'editor.action.reindentlines');
    expect(
        controller.text, '<main>\n  <div>\n    cafe\u0301\n  </div>\n</main>');
    await execute(tester, commands, 'editor.undo');
    expect(controller.text, selected);
    await execute(tester, commands, 'editor.undo');
    expect(controller.text, source);
    expect(controller.selection.extentOffset, caret);
  });

  platformTest('Enter inherits the preceding block across blank lines',
      (tester) async {
    final test = fixture['inherit'];
    final source = (test['lines'] as List).join('\n');
    final (controller, _) = await openFixture(tester, 'sample.rs', source);
    controller.selection = TextSelection.collapsed(offset: source.length);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, '$source${test['text']}');
    expect(controller.selection.extentOffset, controller.text.length);
  });

  platformTest('switching languages clears collapsed configured regions',
      (tester) async {
    const source = '<!-- #region card -->\nbody\n<!-- #endregion -->\nnext';
    final semantics = tester.ensureSemantics();
    try {
      final (controller, commands) =
          await openFixture(tester, 'sample.html', source);
      final fold = find.bySemanticsLabel('折叠 <!-- #region card --> 区域');
      expect(fold, findsOneWidget);
      tester.semantics
          .tap(find.semantics.byLabel('折叠 <!-- #region card --> 区域'));
      await tester.pumpAndSettle();
      final expand = find.bySemanticsLabel('展开 <!-- #region card --> 区域');
      expect(expand, findsOneWidget);
      expect(controller.text, source);
      await execute(tester, commands,
          'workbench.action.editor.changeLanguageMode', 'plaintext');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(fold, findsNothing);
      expect(expand, findsNothing);
      expect(controller.text, source);
    } finally {
      semantics.dispose();
    }
  });

  platformTest('structural folds take priority until indentation is selected',
      (tester) async {
    const source = '// #region main\nfn host() {\n  body();\n}\n// #endregion';
    final semantics = tester.ensureSemantics();
    try {
      final (_, commands) = await openFixture(tester, 'sample.rs', source);
      final structural = find.bySemanticsLabel('折叠 host 区域');
      final marker = find.bySemanticsLabel('折叠 // #region main 区域');
      expect(structural, findsOneWidget);
      expect(marker, findsNothing);
      await execute(
          tester,
          commands,
          writeSettingsJsonCommandId,
          const SettingsJsonWrite(
            SettingsJsonScope.user,
            JsoncPropertyEdit.set(['editor.foldingStrategy'], 'indentation'),
          ));
      await tester.pump(const Duration(milliseconds: 850));
      await tester.pumpAndSettle();
      expect(structural, findsNothing);
      expect(marker, findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });
}
