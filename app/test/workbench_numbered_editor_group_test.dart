import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _secondId = 'workbench.action.focusSecondEditorGroup';
const _thirdId = 'workbench.action.focusThirdEditorGroup';
const _eighthId = 'workbench.action.focusEighthEditorGroup';
final _originalRegion = find.byKey(const ValueKey('wb-region-editor'));
final _originalEditor = find.descendant(
  of: _originalRegion,
  matching: find.byType(RustTextInputField),
);

Future<({CommandService commands, File file, SessionStore session})> _mount(
  WidgetTester tester,
) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final temp = Directory.systemTemp.createTempSync(
    'alula-numbered-editor-group-',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  final path = temp.path;
  final file = File('$path/document.txt')
    ..writeAsStringSync('\uFEFFgroup fixture 😀 中文\r\nsecond line\r\n');
  final layout = LayoutStore(path: '$path/layout.json');
  layout.save(defaultLayout());
  final session = SessionStore(path: '$path/session.json');
  expect(
    session.save({
      'v': 1,
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 20,
          'docs': [
            {'id': 20, 'path': file.path},
          ],
        },
      ],
    }),
    isTrue,
  );
  late CommandService commands;
  await tester.pumpWidget(
    MaterialApp(
      home: WorkbenchPage(
        layoutStore: layout,
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '$path/keybindings.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    commands: commands,
    file: file,
    session: SessionStore(path: '$path/session.json'),
  );
}

Future<void> _pressNumber(WidgetTester tester, LogicalKeyboardKey digit) async {
  final modifier = defaultTargetPlatform == TargetPlatform.macOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  try {
    await tester.sendKeyEvent(digit);
  } finally {
    await tester.sendKeyUpEvent(modifier);
  }
  await tester.pumpAndSettle();
}

Future<void> _invoke(
  WidgetTester tester,
  CommandService commands,
  String id,
) async {
  final result = commands.execute(id);
  await tester.pumpAndSettle();
  expect(await result, CommandExecutionStatus.executed, reason: id);
}

Future<void> _focusDocument(WidgetTester tester) async {
  final text = find.descendant(
    of: _originalEditor,
    matching: find.byType(EditableText),
  );
  await tester.tap(text);
  await tester.pumpAndSettle();
  final editor = tester.widget<RustTextInputField>(_originalEditor);
  expect(editor.focusNode!.hasPrimaryFocus, isTrue);
}

void _expectEmptyFocus([String? region]) {
  final actual = FocusManager.instance.primaryFocus?.debugLabel;
  expect(
    actual,
    region == null
        ? startsWith('empty editor group')
        : 'empty editor group $region',
  );
}

void main() {
  testWidgets(
    'P05.442 numbered defaults focus current groups and create only the next group',
    (tester) async {
      final (:commands, :file, :session) = await _mount(tester);
      expect(commands.byId(_secondId)?.id, _secondId);
      final before = file.readAsBytesSync();
      await _focusDocument(tester);
      final codeFocus = FocusManager.instance.primaryFocus;
      final document = tester
          .widget<RustTextInputField>(_originalEditor)
          .inputWindow
          .document;
      await _pressNumber(tester, LogicalKeyboardKey.digit8);
      expect(find.byKey(const ValueKey('wb-region-editor-2')), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(codeFocus));

      await _invoke(tester, commands, 'workbench.action.focusSideBar');
      await _pressNumber(tester, LogicalKeyboardKey.digit2);
      _expectEmptyFocus('editor-2');
      final second = find.byKey(const ValueKey('wb-region-editor-2'));
      expect(second, findsOneWidget);
      expect(
        tester.getRect(second).left,
        greaterThan(tester.getRect(_originalRegion).left),
      );

      await _pressNumber(tester, LogicalKeyboardKey.digit1);
      expect(FocusManager.instance.primaryFocus, same(codeFocus));
      await _pressNumber(tester, LogicalKeyboardKey.digit4);
      expect(find.byKey(const ValueKey('wb-region-editor-3')), findsNothing);
      expect(FocusManager.instance.primaryFocus, same(codeFocus));

      await _pressNumber(tester, LogicalKeyboardKey.digit3);
      _expectEmptyFocus('editor-3');
      await tester.pump(const Duration(milliseconds: 560));
      expect(session.tryLoad()?['focused'], 'editor-3');
      await _pressNumber(tester, LogicalKeyboardKey.digit2);
      _expectEmptyFocus('editor-2');

      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final palette = find.byKey(const ValueKey('quick-input'));
      expect(palette, findsOneWidget);
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        commands.byId(_secondId)!.title,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('qi-${commands.byId(_secondId)!.label}')),
        findsNothing,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(commands.byId(_eighthId)?.id, _eighthId);
      expect(document.isDirty, isFalse);
      expect(file.readAsBytesSync(), orderedEquals(before));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'P05.442 numbered routes retain panel focus when the editor area is hidden',
    (tester) async {
      final (:commands, :file, :session) = await _mount(tester);
      expect(commands.byId(_thirdId)?.id, _thirdId);
      final before = file.readAsBytesSync();
      await _focusDocument(tester);
      await _pressNumber(tester, LogicalKeyboardKey.digit2);
      _expectEmptyFocus('editor-2');
      await _pressNumber(tester, LogicalKeyboardKey.digit1);
      await _invoke(tester, commands, 'workbench.actions.view.problems');
      await _invoke(tester, commands, 'workbench.action.focusPanel');
      final panel = FocusManager.instance.primaryFocus;
      await _invoke(
        tester,
        commands,
        'workbench.action.toggleEditorVisibility',
      );
      expect(_originalEditor, findsNothing);

      await _pressNumber(tester, LogicalKeyboardKey.digit2);
      expect(_originalEditor, findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(panel));
      await tester.pump(const Duration(milliseconds: 560));
      expect(session.tryLoad()?['focused'], 'editor-2');

      await _invoke(
        tester,
        commands,
        'workbench.action.toggleEditorVisibility',
      );
      await _pressNumber(tester, LogicalKeyboardKey.digit3);
      expect(_originalEditor, findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(panel));
      await tester.pump(const Duration(milliseconds: 560));
      expect(session.tryLoad()?['focused'], 'editor-3');

      await _invoke(tester, commands, 'workbench.action.positionPanelTop');
      await _invoke(tester, commands, 'workbench.action.alignPanelLeft');
      await _invoke(tester, commands, 'workbench.action.focusPanel');
      final topPanel = FocusManager.instance.primaryFocus;
      await _invoke(
        tester,
        commands,
        'workbench.action.toggleEditorVisibility',
      );
      expect(_originalEditor, findsNothing);
      await _pressNumber(tester, LogicalKeyboardKey.digit4);
      expect(_originalEditor, findsNothing);
      expect(FocusManager.instance.primaryFocus, same(topPanel));
      await tester.pump(const Duration(milliseconds: 560));
      expect(session.tryLoad()?['focused'], 'editor-4');
      await _invoke(
        tester,
        commands,
        'workbench.action.toggleEditorVisibility',
      );
      expect(_originalEditor, findsOneWidget);
      expect(file.readAsBytesSync(), orderedEquals(before));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
