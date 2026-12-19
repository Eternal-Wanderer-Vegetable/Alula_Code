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
  final root = Directory.systemTemp.createTempSync('alula-outline-sticky-');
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
  testWidgets('P05.455 Outline pins and reveals visible ancestor rows', (
    tester,
  ) async {
    final fixture = await _mount(
      tester,
      [
        'mod outer {',
        '    fn intro() {}',
        '    mod inner {',
        for (var index = 0; index < 95; index++)
          '        fn item${index.toString().padLeft(3, '0')}() {}',
        '    }',
        for (var index = 0; index < 40; index++)
          '    fn after${index.toString().padLeft(3, '0')}() {}',
        '}',
        'mod later {',
        for (var index = 0; index < 90; index++)
          '    fn next${index.toString().padLeft(3, '0')}() {}',
        '}',
        'fn last_item() {}',
        '',
      ].join('\r\n'),
    );
    final viewport = find.descendant(
      of: find.byKey(_symbols),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(viewport).position;
    final caret = _editorState(tester).editingValue.selection;
    final rowHeight =
        tester.getSize(find.byKey(const ValueKey('outline-0'))).height;
    final tree = find.byKey(_symbols);
    Finder stickyRow(int index) =>
        find.byKey(ValueKey('outline-sticky-$index'));
    Finder getStickyRows() => find.descendant(
          of: tree,
          matching: find.byWidgetPredicate((widget) {
            final key = widget.key;
            return widget is ListTile &&
                key is ValueKey<String> &&
                key.value.startsWith('outline-sticky-');
          }),
        );
    String title(Finder row) =>
        (tester.widget<ListTile>(row).title! as Text).data!;

    Future<void> positionInRows(double rows) async {
      position.jumpTo(rows * rowHeight);
      await tester.pumpAndSettle();
    }

    expect(getStickyRows(), findsNothing);
    expect(position.viewportDimension * .4, greaterThan(rowHeight * 2));
    await positionInRows(25.0);
    expect(getStickyRows(), findsNWidgets(2));
    expect(title(stickyRow(0)), 'outer');
    expect(title(stickyRow(2)), 'inner');
    final top = tester.getTopLeft(viewport).dy;
    expect(tester.getTopLeft(stickyRow(0)).dy, closeTo(top, .5));
    expect(tester.getTopLeft(stickyRow(2)).dy, closeTo(top + rowHeight, .5));

    final pointer = TestPointer(4, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(stickyRow(0))),
    );
    final beforeWheel = position.pixels;
    await tester.sendEventToBinding(pointer.scroll(Offset(0, rowHeight)));
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(beforeWheel + rowHeight, .5));
    expect(getStickyRows(), findsNWidgets(2));

    await tester.tap(stickyRow(2));
    await tester.pumpAndSettle();
    expect(_focusedName(tester), 'inner');
    expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
    expect(
      tester.widget<ListTile>(find.byKey(const ValueKey('outline-2'))).selected,
      isTrue,
    );
    expect(_editorState(tester).editingValue.selection, caret);
    expect(position.pixels, closeTo(rowHeight, .5));
    expect(getStickyRows(), findsOneWidget);

    await positionInRows(96.5);
    expect(getStickyRows(), findsNWidgets(2));
    expect(
      tester.getTopLeft(stickyRow(2)).dy,
      closeTo(top + rowHeight * .5, .5),
    );

    await positionInRows(100);
    expect(getStickyRows(), findsOneWidget);
    expect(title(stickyRow(0)), 'outer');

    await positionInRows(144);
    expect(getStickyRows(), findsOneWidget);
    expect(title(getStickyRows()), 'later');

    await _press(tester, LogicalKeyboardKey.home);
    expect(_focusedName(tester), 'outer');
    expect(position.pixels, closeTo(0, .5));
    expect(getStickyRows(), findsNothing);
    await _press(tester, LogicalKeyboardKey.f3);
    final findInput = find.byKey(const ValueKey('outline-filter'));
    await tester.enterText(findInput, 'item094');
    await tester.pumpAndSettle();
    expect(getStickyRows(), findsNothing);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_editorState(tester).editingValue.selection, caret);
    await _finish(tester, fixture.file, fixture.bytes);
  });
}
