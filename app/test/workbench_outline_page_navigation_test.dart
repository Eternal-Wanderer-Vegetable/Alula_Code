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
  final text = tester.widget<ListTile>(finder).title! as Text;
  return text.data ?? text.textSpan!.toPlainText();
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

void main() {
  testWidgets('P05.453 Outline pages use the live viewport edges', (
    tester,
  ) async {
    final fixture = await _mount(
      tester,
      [
        'mod root {',
        for (var index = 0; index < 100; index++)
          '    fn item${index.toString().padLeft(3, '0')}() {}',
        '}',
        'fn last_item() {}',
        '',
      ].join('\r\n'),
    );
    final viewport = find.descendant(
      of: find.byKey(_symbols),
      matching: find.byType(Scrollable),
    );
    ScrollPosition position() =>
        tester.state<ScrollableState>(viewport).position;
    final caret = _editorState(tester).editingValue.selection;

    List<String> fullyVisibleRows() {
      final bounds = tester.getRect(viewport);
      final overlays = find.descendant(
        of: find.byKey(_symbols),
        matching: find.byWidgetPredicate((widget) {
          final key = widget.key;
          return widget is ListTile &&
              key is ValueKey<String> &&
              key.value.startsWith('outline-sticky-');
        }),
      );
      var visibleTop = bounds.top;
      for (final element in overlays.evaluate()) {
        final bottom = tester.getBottomLeft(find.byWidget(element.widget)).dy;
        if (bottom > visibleTop) visibleTop = bottom;
      }
      final tiles = find.descendant(
        of: viewport,
        matching: find.byType(ListTile),
      );
      return [
        for (final element in tiles.evaluate())
          if (tester.getTopLeft(find.byWidget(element.widget)).dy >=
                  visibleTop - .5 &&
              tester.getBottomLeft(find.byWidget(element.widget)).dy <=
                  bounds.bottom + .5)
            (element.widget as ListTile).title! as Text,
      ].map((text) => text.data ?? text.textSpan!.toPlainText()).toList();
    }

    void checkFocused(String row) {
      expect(_focusedName(tester), row);
      expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
      expect(_editorState(tester).editingValue.selection, caret);
    }

    expect(fullyVisibleRows().length, greaterThan(3));
    final start = position().pixels;
    final lastOnFirstPage = fullyVisibleRows().last;
    await _press(tester, LogicalKeyboardKey.pageDown);
    checkFocused(lastOnFirstPage);
    expect(position().pixels, closeTo(start, .5));

    await _press(tester, LogicalKeyboardKey.pageDown);
    checkFocused(fullyVisibleRows().last);
    final secondPage = position().pixels;
    expect(secondPage, greaterThan(start));
    expect(secondPage - start, closeTo(position().viewportDimension, .5));

    final firstOnSecondPage = fullyVisibleRows().first;
    await _press(tester, LogicalKeyboardKey.pageUp);
    checkFocused(firstOnSecondPage);
    expect(position().pixels, closeTo(secondPage, .5));
    await _press(tester, LogicalKeyboardKey.pageUp);
    checkFocused('root');
    expect(position().pixels, closeTo(start, .5));

    await _press(tester, LogicalKeyboardKey.end);
    checkFocused('last_item');
    final end = position().pixels;
    await _press(tester, LogicalKeyboardKey.pageDown);
    checkFocused('last_item');
    expect(position().pixels, closeTo(end, .5));
    await _press(tester, LogicalKeyboardKey.home);
    await _press(tester, LogicalKeyboardKey.pageUp);
    checkFocused('root');
    expect(position().pixels, closeTo(start, .5));

    await _press(tester, LogicalKeyboardKey.f3);
    final input = find.byKey(const ValueKey('outline-filter'));
    await tester.enterText(input, 'item0');
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.enter);
    checkFocused('item000');
    final currentLast = fullyVisibleRows().last;
    await _press(tester, LogicalKeyboardKey.pageDown);
    checkFocused(currentLast);
    expect(input, findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    checkFocused('root');
    expect(input, findsNothing);
    await _finish(tester, fixture.file, fixture.bytes);
  });
}
