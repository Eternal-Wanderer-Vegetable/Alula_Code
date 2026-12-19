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
const _sample = 'mod outer {\r\n'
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
    }).toList();

bool _inputFocused(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_findInput)).focusNode!.hasPrimaryFocus;

void main() {
  testWidgets(
    'P05.454 Outline typing moves row focus by a timed visible prefix',
    (tester) async {
      final fixture = await _mount(tester, _sample);
      final caret = _editorState(tester).editingValue.selection;
      const keys = {
        'w': LogicalKeyboardKey.keyW,
        'u': LogicalKeyboardKey.keyU,
        'n': LogicalKeyboardKey.keyN,
        'o': LogicalKeyboardKey.keyO,
        't': LogicalKeyboardKey.keyT,
        'h': LogicalKeyboardKey.keyH,
        'z': LogicalKeyboardKey.keyZ,
        'l': LogicalKeyboardKey.keyL,
        'p': LogicalKeyboardKey.keyP,
      };

      Future<void> typeLetters(String value) async {
        for (final letter in value.split('')) {
          await tester.sendKeyEvent(
            keys[letter.toLowerCase()]!,
            character: letter,
          );
        }
        await tester.pumpAndSettle();
      }

      Future<void> expire() async {
        await tester.pump(const Duration(milliseconds: 850));
      }

      void focusIs(String label) {
        expect(_focusedName(tester), label);
        expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
        expect(_editorState(tester).editingValue.selection, caret);
      }

      expect(_focusedName(tester), isNull);
      await typeLetters('o');
      focusIs('other');
      await expire();
      await _press(tester, LogicalKeyboardKey.home);
      await typeLetters('w');
      focusIs('wantedAlpha');
      await typeLetters('w');
      focusIs('wantedAlpha');
      await expire();
      await typeLetters('w');
      focusIs('wantedBeta');
      await expire();
      await typeLetters('un');
      focusIs('unrelated');
      await expire();
      await typeLetters('o');
      focusIs('outer');
      await expire();
      await typeLetters('z');
      focusIs('outer');
      await expire();
      await typeLetters('oth');
      focusIs('other');
      await expire();

      await _press(tester, LogicalKeyboardKey.end);
      await typeLetters('lp');
      focusIs('unrelated');
      await expire();
      await _press(tester, LogicalKeyboardKey.home);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await typeLetters('W');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      focusIs('wantedAlpha');
      await expire();

      await _press(tester, LogicalKeyboardKey.home);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_labels(tester), ['outer', 'unrelated']);
      await typeLetters('w');
      focusIs('outer');
      expect(_labels(tester), ['outer', 'unrelated']);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await expire();
      await typeLetters('w');
      focusIs('wantedAlpha');
      await expire();

      await _press(tester, LogicalKeyboardKey.f3);
      final field = find.byKey(_findInput);
      expect(_inputFocused(tester), isTrue);
      await tester.enterText(field, 'wanted');
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.enter);
      focusIs('wantedAlpha');
      await typeLetters('w');
      focusIs('wantedBeta');
      expect(tester.widget<TextField>(field).controller?.text, 'wanted');
      await _press(tester, LogicalKeyboardKey.escape);
      focusIs('wantedAlpha');
      expect(field, findsNothing);
      await _finish(tester, fixture.file, fixture.bytes);
    },
  );
}
