import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _symbols = ValueKey('outline-symbols-focus');

Finder get _editor => find.byType(RustTextInputField);
FocusNode _treeFocus(WidgetTester tester) =>
    tester.widget<Focus>(find.byKey(_symbols)).focusNode!;

RustTextInputFieldState _editorState(WidgetTester tester) =>
    tester.state<RustTextInputFieldState>(_editor);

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
  final root = Directory.systemTemp.createTempSync('alula-outline-double-');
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
    '// 🦀 before nested symbol\r\n'
    'mod outer {\r\n'
    '    fn wantedAlpha() { let _ = "😀"; } fn other() {}\r\n'
    '    fn wantedBeta() { let _ = "β"; }\r\n'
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
  testWidgets('P05.457 Outline double click selects the exact provider range', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final buffer = _editorState(tester).editingValue.text;

    Future<void> doubleClick(String row) async {
      final tile = _rowNamed(row);
      await tester.tap(tile, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 65));
      await tester.tap(tile, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    void expectRange(String start, String end) {
      final first = buffer.indexOf(start);
      final last = buffer.indexOf(end, first) + end.length;
      expect(
        _editorState(tester).editingValue.selection,
        TextSelection(baseOffset: first, extentOffset: last),
      );
      expect(_treeFocus(tester).hasPrimaryFocus, isFalse);
      expect(
        tester.widget<RustTextInputField>(_editor).focusNode!.hasPrimaryFocus,
        isTrue,
      );
    }

    final startSelection = _editorState(tester).editingValue.selection;
    final toggle = find.descendant(
      of: _rowNamed('outer'),
      matching: find.byType(IconButton),
    );
    await tester.tap(toggle, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_rowNamed('wantedAlpha'), findsNothing);
    expect(_editorState(tester).editingValue.selection, startSelection);
    await tester.tap(toggle, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_rowNamed('wantedAlpha'), findsOneWidget);

    await doubleClick('wantedAlpha');
    expectRange('fn wantedAlpha', '"😀"; }');
    expect(_rowNamed('other'), findsOneWidget);

    await doubleClick('outer');
    expectRange('mod outer', '\n}');
    expect(_rowNamed('wantedBeta'), findsOneWidget);

    expect(
      await fixture.commands.execute('outline.focus'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.f3);
    final input = find.byKey(_findInput);
    await tester.enterText(input, 'wanted');
    await tester.pumpAndSettle();
    await doubleClick('wantedBeta');
    expectRange('fn wantedBeta', '"β"; }');
    expect(tester.widget<TextField>(input).controller?.text, 'wanted');
    await _finish(tester, fixture.file, fixture.bytes);
  });
}
