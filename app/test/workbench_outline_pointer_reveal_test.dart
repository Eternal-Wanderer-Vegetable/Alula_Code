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
  final root = Directory.systemTemp.createTempSync('alula-outline-pointer-');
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

Finder _rowNamed(String name) => find.descendant(
  of: find.byKey(_symbols),
  matching: find.byWidgetPredicate((widget) {
    if (widget is! ListTile || widget.title is! Text) return false;
    final title = widget.title! as Text;
    return (title.data ?? title.textSpan?.toPlainText()) == name;
  }),
);

void main() {
  testWidgets(
    'P05.456 Outline single click selects and reveals from the tree',
    (tester) async {
      final fixture = await _mount(tester, _sample);
      final source = _editorState(tester).editingValue.text;
      final input = find.byKey(_findInput);

      int caret() => _editorState(tester).editingValue.selection.extentOffset;
      bool selected(String label) =>
          tester.widget<ListTile>(_rowNamed(label)).selected;
      void expectTree(String row, String sourceText) {
        expect(caret(), source.indexOf(sourceText));
        expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
        expect(_focusedName(tester), row);
        expect(selected(row), isTrue);
      }

      Future<void> open(String row) async {
        await tester.tap(_rowNamed(row));
        await tester.pumpAndSettle();
      }

      await open('wantedAlpha');
      expectTree('wantedAlpha', 'fn wantedAlpha');
      final atAlpha = caret();

      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedName(tester), 'other');
      expect(caret(), atAlpha);
      expect(selected('wantedAlpha'), isTrue);
      expect(selected('other'), isFalse);

      await open('wantedBeta');
      expectTree('wantedBeta', 'fn wantedBeta');
      await open('outer');
      expectTree('outer', 'mod outer');
      expect(_rowNamed('wantedAlpha'), findsOneWidget);

      await _press(tester, LogicalKeyboardKey.f3);
      await tester.enterText(input, 'wanted');
      await tester.pumpAndSettle();
      await open('wantedBeta');
      expectTree('wantedBeta', 'fn wantedBeta');
      expect(tester.widget<TextField>(input).controller?.text, 'wanted');
      final atBeta = caret();

      await _press(tester, LogicalKeyboardKey.escape);
      expect(input, findsNothing);
      expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
      expect(_focusedName(tester), 'outer');
      expect(selected('outer'), isTrue);
      expect(selected('wantedBeta'), isFalse);
      expect(caret(), atBeta);
      await _finish(tester, fixture.file, fixture.bytes);
    },
  );
}
