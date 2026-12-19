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

Finder _row(String name) => find.descendant(
  of: find.byKey(_symbols),
  matching: find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
);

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
  return (tester.widget<ListTile>(finder).title! as Text).data;
}

bool _selected(WidgetTester tester, String name) =>
    tester.widget<ListTile>(_row(name)).selected;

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

void main() {
  testWidgets(
    'P05.450 Outline tree keys separate focus, selection and reveal',
    (tester) async {
      const source =
          'mod outer {\r\n    fn wanted() {}\r\n    fn other() {}\r\n}\r\n'
          'fn unrelated() {}\r\n';
      final fixture = await _mount(tester, source);
      final initialCaret = _editorState(tester)
          .editingValue
          .selection
          .extentOffset;
      expect(_focusedName(tester), isNull);

      await _press(tester, LogicalKeyboardKey.home);
      expect(_focusedName(tester), 'outer');
      expect(_selected(tester, 'outer'), isFalse);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedName(tester), 'wanted');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedName(tester), 'other');
      expect(
        _editorState(tester).editingValue.selection.extentOffset,
        initialCaret,
      );
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusedName(tester), 'outer');
      expect(_row('wanted'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusedName(tester), 'outer');
      expect(_row('wanted'), findsNothing);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedName(tester), 'unrelated');
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusedName(tester), 'outer');
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedName(tester), 'outer');
      expect(_row('wanted'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.end);
      expect(_focusedName(tester), 'unrelated');
      await _press(tester, LogicalKeyboardKey.home);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focusedName(tester), 'outer');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.space);

      expect(_focusedName(tester), 'wanted');
      expect(_selected(tester, 'wanted'), isTrue);
      expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
      expect(
        tester.widget<RustTextInputField>(_editor).focusNode?.hasFocus,
        isFalse,
      );
      final editor = tester.widget<RustTextInputField>(_editor);
      final text = editor.inputWindow.text;
      expect(
        _editorState(tester).editingValue.selection.extentOffset,
        text.indexOf('fn wanted'),
      );

      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedName(tester), 'other');
      expect(_selected(tester, 'wanted'), isTrue);
      expect(_selected(tester, 'other'), isFalse);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_selected(tester, 'other'), isTrue);
      expect(
        tester.widget<RustTextInputField>(_editor).focusNode?.hasFocus,
        isTrue,
      );
      expect(
        _editorState(tester).editingValue.selection.extentOffset,
        text.indexOf('fn other'),
      );
      expect(
        await fixture.commands.execute('outline.focus'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      expect(_focusedName(tester), 'other');
      await _finish(tester, fixture.file, fixture.bytes);
    },
  );

  testWidgets('P05.450 End and Home reveal long Outline rows without editing', (
    tester,
  ) async {
    final fixture = await _mount(
      tester,
      [
        'mod root {',
        for (var i = 0; i < 100; i++)
          '    fn item${i.toString().padLeft(3, '0')}() {}',
        '}',
        'fn last_item() {}',
        '',
      ].join('\r\n'),
    );
    final viewport = find.descendant(
      of: find.byKey(_symbols),
      matching: find.byType(Scrollable),
    );
    final selection = _editorState(tester).editingValue.selection;
    expect(_row('last_item'), findsNothing);

    void expectVisible(String label) {
      expect(_focusedName(tester), label);
      final row = tester.getRect(_row(label));
      final view = tester.getRect(viewport);
      expect(row.top, greaterThanOrEqualTo(view.top - .5));
      expect(row.bottom, lessThanOrEqualTo(view.bottom + .5));
      expect(_selected(tester, label), isFalse);
      expect(_editorState(tester).editingValue.selection, selection);
    }

    await _press(tester, LogicalKeyboardKey.end);
    expectVisible('last_item');
    await _press(tester, LogicalKeyboardKey.home);
    expectVisible('root');
    await _finish(tester, fixture.file, fixture.bytes);
  });
}
