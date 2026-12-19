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
  testWidgets('P05.451 Filter hands matched and empty results to the tree', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final caret = _editorState(tester).editingValue.selection;
    final input = find.byKey(_findInput);

    await _press(tester, LogicalKeyboardKey.home);
    expect(_focusedName(tester), 'outer');
    await _press(tester, LogicalKeyboardKey.f3);
    await tester.enterText(input, 'wanted');
    await tester.pumpAndSettle();
    expect(_inputFocused(tester), isTrue);
    expect(_focusedName(tester), 'wantedAlpha');
    expect(_labels(tester), ['outer', 'wantedAlpha', 'wantedBeta']);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(input, findsOneWidget);
    expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
    expect(_focusedName(tester), 'wantedAlpha');
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedName(tester), 'wantedBeta');
    await _press(tester, LogicalKeyboardKey.escape);
    expect(input, findsNothing);
    expect(_focusedName(tester), 'outer');

    await _press(tester, LogicalKeyboardKey.f3);
    final controller = tester.widget<TextField>(input).controller!;
    expect(controller.text, 'wanted');
    expect(
      controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 6),
    );
    await tester.enterText(input, 'other');
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.enter);
    expect(input, findsOneWidget);
    expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
    expect(_focusedName(tester), 'other');
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_focusedName(tester), 'outer');

    await _press(tester, LogicalKeyboardKey.f3);
    await tester.enterText(input, 'absentSymbol');
    await tester.pumpAndSettle();
    expect(_labels(tester), isEmpty);
    expect(_focusedName(tester), isNull);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(input, findsOneWidget);
    expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
    expect(_labels(tester), isEmpty);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(input, findsNothing);
    expect(_focusedName(tester), 'outer');
    expect(_editorState(tester).editingValue.selection, caret);
    await _finish(tester, fixture.file, fixture.bytes);
  });

  testWidgets(
    'P05.451 Highlight navigation skips nonmatches and retains focus',
    (tester) async {
      final fixture = await _mount(tester, _sample);
      final caret = _editorState(tester).editingValue.selection;
      final input = find.byKey(_findInput);
      final rows = ['outer', 'wantedAlpha', 'other', 'wantedBeta', 'unrelated'];

      expect(
        await fixture.commands.execute('outline.filterOnType'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.end);
      expect(_focusedName(tester), 'unrelated');
      await _press(tester, LogicalKeyboardKey.f3);
      await tester.enterText(input, 'wanted');
      await tester.pumpAndSettle();
      expect(_focusedName(tester), 'wantedAlpha');
      expect(_labels(tester), rows);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedName(tester), 'wantedBeta');
      await _press(tester, LogicalKeyboardKey.escape);
      expect(input, findsNothing);
      expect(_labels(tester), rows);
      expect(_focusedName(tester), 'wantedBeta');
      expect(_editorState(tester).editingValue.selection, caret);

      await fixture.commands.execute('outline.filterOnType');
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.home);
      await _press(tester, LogicalKeyboardKey.f3);
      final mode = find.byKey(const ValueKey('outline-find-filter'));
      expect(_focusedName(tester), 'wantedAlpha');
      await tester.tap(mode);
      await tester.pumpAndSettle();
      expect(_focusedName(tester), 'wantedAlpha');
      expect(_labels(tester), rows);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_focusedName(tester), 'wantedAlpha');

      await _press(tester, LogicalKeyboardKey.end);
      await _press(tester, LogicalKeyboardKey.f3);
      expect(_focusedName(tester), 'wantedAlpha');
      await tester.tap(mode);
      await tester.pumpAndSettle();
      expect(_focusedName(tester), 'wantedAlpha');
      expect(_labels(tester), ['outer', 'wantedAlpha', 'wantedBeta']);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_focusedName(tester), 'outer');
      expect(_labels(tester), rows);
      expect(_editorState(tester).editingValue.selection, caret);
      await _finish(tester, fixture.file, fixture.bytes);
    },
  );
}
