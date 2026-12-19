import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _command = 'outline.focus';
const _focusLabel = '将焦点移到大纲视图';
const _outline = ValueKey('outline-view');
const _symbols = ValueKey('outline-symbols-focus');

Future<void> _chooseOutline(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
  await tester.pumpAndSettle();
  final palette = find.byKey(const ValueKey('quick-input'));
  expect(palette, findsOneWidget);
  await tester.enterText(
    find.descendant(of: palette, matching: find.byType(TextField)),
    _focusLabel,
  );
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('qi-资源管理器: $_focusLabel')), findsOneWidget);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(palette, findsNothing);
}

void _expectOutlineFocused(WidgetTester tester) {
  final tree = tester.widget<Focus>(find.byKey(_symbols));
  expect(tree.focusNode?.hasPrimaryFocus, isTrue);
  expect(
    find.descendant(of: find.byKey(_symbols), matching: find.text('outer')),
    findsOneWidget,
  );
  expect(
    find.descendant(of: find.byKey(_symbols), matching: find.text('inner')),
    findsOneWidget,
  );
}

void main() {
  testWidgets(
    'P05.445 Outline focus reveals, reopens and restores the existing tree',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('alula-outline-focus-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = temp.path;
      final workspace = Directory('$path/workspace')..createSync();
      final rust = File('${workspace.path}/lib.rs')
        ..writeAsStringSync('mod outer {\r\n    fn inner() {}\r\n}\r\n');
      final text = File('${workspace.path}/plain.txt')
        ..writeAsStringSync('plain text\r\n');
      final rustBytes = rust.readAsBytesSync();
      final plainBytes = text.readAsBytesSync();
      final session = SessionStore(path: '$path/session.json');
      expect(
        session.save({
          'v': 1,
          'workspace': workspace.path,
          'focused': 'editor',
          'groups': [
            {
              'region': 'editor',
              'active': 20,
              'docs': [
                {'id': 20, 'path': rust.path},
                {'id': 21, 'path': text.path},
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
            layoutStore: LayoutStore(path: '$path/layout.json'),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: '$path/keybindings.json'),
            onCommandServiceReady: (value) => commands = value,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(commands.byId(_command)?.id, _command);
      expect(commands.byId(_command)?.shortcut, isNull);
      final editor = find.byType(RustTextInputField);
      expect(editor, findsOneWidget);
      await tester.tapAt(tester.getTopLeft(editor) + const Offset(67, 18));
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final source = tester.widget<RustTextInputField>(editor);
      final selection = tester
          .state<RustTextInputFieldState>(editor)
          .editingValue
          .selection;
      expect(source.focusNode?.hasPrimaryFocus, isTrue);

      await _chooseOutline(tester);
      expect(find.byKey(_outline), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(_symbols), matching: find.text('outer')),
        findsOneWidget,
      );
      expect(source.focusNode?.hasPrimaryFocus, isTrue);
      await _chooseOutline(tester);
      _expectOutlineFocused(tester);
      expect(
        tester.state<RustTextInputFieldState>(editor).editingValue.selection,
        selection,
      );
      expect(
        await commands.execute('workbench.action.toggleSidebarVisibility'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_outline), findsNothing);
      await _chooseOutline(tester);
      _expectOutlineFocused(tester);

      await tester.tap(find.byKey(const ValueKey('tab-21')).first);
      await tester.pumpAndSettle();
      final plain = tester.widget<RustTextInputField>(editor);
      expect(plain.focusNode?.hasPrimaryFocus, isTrue);
      await _chooseOutline(tester);
      expect(find.byKey(_outline), findsOneWidget);
      expect(find.byKey(_symbols), findsNothing);
      expect(plain.focusNode?.hasPrimaryFocus, isTrue);
      expect(
        await commands.execute('view.outline'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_outline), findsNothing);
      expect(rust.readAsBytesSync(), orderedEquals(rustBytes));
      expect(text.readAsBytesSync(), orderedEquals(plainBytes));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
