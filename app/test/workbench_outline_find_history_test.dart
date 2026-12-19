import 'dart:convert';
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

const _symbols = ValueKey('outline-symbols-focus');
const _keyboardRow = ValueKey('outline-keyboard-focused-row');

Finder get _editor => find.byType(RustTextInputField);
FocusNode _treeFocus(WidgetTester tester) =>
    tester.widget<Focus>(find.byKey(_symbols)).focusNode!;

RustTextInputFieldState _editorState(WidgetTester tester) =>
    tester.state<RustTextInputFieldState>(_editor);

String? _focusedName(WidgetTester tester) {
  final finder = find.descendant(
    of: find.byKey(_keyboardRow),
    matching: find.byType(ListTile),
  );
  if (finder.evaluate().isEmpty) return null;
  final title = tester.widget<ListTile>(finder).title! as Text;
  return title.data ?? title.textSpan!.toPlainText();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<({CommandService commands, File file, List<int> bytes})> _mount(
  WidgetTester tester,
  String source,
) async {
  tester.view.physicalSize = const Size(1440, 940);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final root = Directory.systemTemp.createTempSync('alula-outline-keyboard-');
  addTearDown(() => root.deleteSync(recursive: true));
  final workspace = Directory('${root.path}/workspace')..createSync();
  final file = File('${workspace.path}/lib.rs')
    ..writeAsBytesSync([0xef, 0xbb, 0xbf, ...utf8.encode(source)]);
  final bytes = file.readAsBytesSync();
  final session = SessionStore(path: '${root.path}/session.json');
  expect(
    session.save({
      'v': 1,
      'workspace': workspace.path,
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 25,
          'docs': [
            {'id': 25, 'path': file.path},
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
        layoutStore: LayoutStore(path: '${root.path}/layout.json'),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '${root.path}/keys.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ),
  );
  await tester.pumpAndSettle();
  for (var i = 0; i < 2; i++) {
    expect(
      await commands.execute('outline.focus'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
  }
  expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
  return (commands: commands, file: file, bytes: bytes);
}

Future<void> _finish(WidgetTester tester, File file, List<int> bytes) async {
  expect(file.readAsBytesSync(), orderedEquals(bytes));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

const _findInput = ValueKey('outline-filter');
const _sample =
    'mod outer {\r\n'
    '    fn wantedAlpha() {}\r\n'
    '    fn other() {}\r\n'
    '    fn wantedBeta() {}\r\n'
    '}\r\n'
    'fn unrelated() {}\r\n';

List<String> _labels(WidgetTester tester) => tester
    .widgetList<ListTile>(
      find.descendant(
        of: find.byKey(_symbols),
        matching: find.byType(ListTile),
      ),
    )
    .map((tile) {
      final title = tile.title! as Text;
      return title.data ?? title.textSpan!.toPlainText();
    })
    .toList();

bool _inputFocused(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_findInput)).focusNode!.hasPrimaryFocus;

void main() {
  testWidgets(
    'P05.452 Outline Find history keeps drafts and hands off at newest',
    (tester) async {
      final fixture = await _mount(tester, _sample);
      final sourceCaret = _editorState(tester).editingValue.selection;
      final field = find.byKey(_findInput);
      TextEditingController controller() =>
          tester.widget<TextField>(field).controller!;

      void query(
        String value, {
        bool inputFocused = true,
        bool selected = false,
      }) {
        expect(controller().text, value);
        expect(_inputFocused(tester), inputFocused);
        expect(_treeFocus(tester).hasPrimaryFocus, !inputFocused);
        if (selected) {
          expect(
            controller().selection,
            TextSelection(baseOffset: 0, extentOffset: value.length),
          );
        }
        expect(_editorState(tester).editingValue.selection, sourceCaret);
      }

      Future<void> typeQuery(String value) async {
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      await _press(tester, LogicalKeyboardKey.home);
      await _press(tester, LogicalKeyboardKey.f3);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      query('');
      await typeQuery('wanted');
      await _press(tester, LogicalKeyboardKey.enter);
      query('wanted', inputFocused: false);
      await _press(tester, LogicalKeyboardKey.escape);
      await _press(tester, LogicalKeyboardKey.f3);
      query('wanted', selected: true);
      await typeQuery('other');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      query('other', inputFocused: false);
      await _press(tester, LogicalKeyboardKey.escape);
      await _press(tester, LogicalKeyboardKey.f3);
      query('other', selected: true);

      await _press(tester, LogicalKeyboardKey.arrowUp);
      query('wanted');
      expect(_focusedName(tester), 'wantedAlpha');
      await _press(tester, LogicalKeyboardKey.arrowUp);
      query('wanted');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      query('other');
      expect(_focusedName(tester), 'other');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      query('other', inputFocused: false);
      await _press(tester, LogicalKeyboardKey.escape);

      await _press(tester, LogicalKeyboardKey.f3);
      await typeQuery('draftNoMatch');
      expect(_labels(tester), isEmpty);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      query('other');
      await _press(tester, LogicalKeyboardKey.arrowUp);
      query('wanted');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      query('other');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      query('draftNoMatch');
      expect(_labels(tester), isEmpty);
      await _press(tester, LogicalKeyboardKey.enter);
      query('draftNoMatch', inputFocused: false);
      await _press(tester, LogicalKeyboardKey.escape);
      await _press(tester, LogicalKeyboardKey.f3);
      query('draftNoMatch', selected: true);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      query('other');
      await _press(tester, LogicalKeyboardKey.f3);
      query('other', selected: true);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      query('draftNoMatch');
      await _press(tester, LogicalKeyboardKey.escape);
      expect(field, findsNothing);
      expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
      expect(_focusedName(tester), 'outer');
      await _finish(tester, fixture.file, fixture.bytes);
    },
  );
}
