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
  final root = Directory.systemTemp.createTempSync(
    'alula-outline-row-density-',
  );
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
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        platform: TargetPlatform.windows,
      ),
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
const _sample = 'mod outer {\r\n'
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
  testWidgets('P05.458 default Outline rows use one 22 pixel line', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final caret = _editorState(tester).editingValue.selection;

    void expectRows(List<String> labels) {
      Rect? previous;
      for (final label in labels) {
        final row = _rowNamed(label);
        final bounds = tester.getRect(row);
        expect(bounds.height, closeTo(22, .01), reason: label);
        if (previous != null) {
          expect(bounds.top, closeTo(previous.bottom, .01), reason: label);
        }
        previous = bounds;
        final tile = tester.widget<ListTile>(row);
        final title = tile.title! as Text;
        expect(title.style?.fontSize, 13, reason: label);
        expect(tile.subtitle, isNull, reason: label);
      }
      expect(_editorState(tester).editingValue.selection, caret);
    }

    expectRows(['outer', 'wantedAlpha', 'other', 'wantedBeta', 'unrelated']);
    await _press(tester, LogicalKeyboardKey.home);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expectRows(['outer', 'unrelated']);
    expect(_rowNamed('wantedAlpha'), findsNothing);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.f3);
    final input = find.byKey(_findInput);
    await tester.enterText(input, 'wanted');
    await tester.pumpAndSettle();
    expectRows(['outer', 'wantedAlpha', 'wantedBeta']);
    await _press(tester, LogicalKeyboardKey.escape);
    expectRows(['outer', 'wantedAlpha', 'other', 'wantedBeta', 'unrelated']);
    await _finish(tester, fixture.file, fixture.bytes);
  });
}
