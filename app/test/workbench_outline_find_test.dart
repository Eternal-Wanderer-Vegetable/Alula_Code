import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/tree_find.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _find = ValueKey('outline-filter');
const _filterButton = ValueKey('outline-find-filter');
const _symbols = ValueKey('outline-symbols-focus');
const _filterCommand = 'outline.filterOnType';

List<ListTile> _tiles(WidgetTester tester) => tester
    .widgetList<ListTile>(
      find.descendant(
        of: find.byKey(_symbols),
        matching: find.byType(ListTile),
      ),
    )
    .toList();

String _label(ListTile tile) {
  final text = tile.title! as Text;
  return text.data ?? text.textSpan!.toPlainText();
}

List<String> _names(WidgetTester tester) => _tiles(tester).map(_label).toList();

Focus _symbolFocus(WidgetTester tester) =>
    tester.widget<Focus>(find.byKey(_symbols));

Future<void> _sendFindChord(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void main() {
  test('fuzzy labels preserve UTF-16 source ranges across case expansion', () {
    final expanded = treeFindLabel('b', 'İbX', fuzzy: true);
    expect(expanded.toPlainText(), 'İbX');
    expect(
      expanded.children
          ?.whereType<TextSpan>()
          .where(
            (part) => part.style?.fontWeight == FontWeight.bold,
          )
          .map((part) => part.text),
      ['b'],
    );
    expect(treeFindLabel('😀', 'a😀b', fuzzy: true).toPlainText(), 'a😀b');
  });

  testWidgets('P05.449 Outline Find restores focus, branches, query and mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = Directory.systemTemp.createTempSync('alula-outline-find-');
    addTearDown(() => root.deleteSync(recursive: true));
    final workspace = Directory('${root.path}/workspace')..createSync();
    final file = File('${workspace.path}/lib.rs')
      ..writeAsStringSync(
        'mod outer {\r\n'
        '    fn wanted() {}\r\n'
        '    fn other() {}\r\n'
        '}\r\n'
        'fn unrelated() {}\r\n',
      );
    final before = file.readAsBytesSync();
    final store = LayoutStore(path: '${root.path}/layout.json');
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
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: KeybindingsStore(
            path: '${root.path}/keybindings.json',
          ),
          onCommandServiceReady: (value) => commands = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(commands.byId(_filterCommand)?.id, _filterCommand);
    expect(commands.byId(_filterCommand)?.shortcut, isNull);
    expect(
      await commands.execute('outline.focus'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_find), findsNothing);
    expect(_names(tester), ['outer', 'wanted', 'other', 'unrelated']);
    expect(
      await commands.execute('outline.collapse'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    expect(_names(tester), ['outer', 'unrelated']);
    expect(
      await commands.execute('outline.focus'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    expect(_symbolFocus(tester).focusNode?.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();

    final field = find.byKey(_find);
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).focusNode?.hasPrimaryFocus, isTrue);
    expect(
      tester.widget<IconButton>(find.byKey(_filterButton)).isSelected,
      isTrue,
    );
    await tester.enterText(field, 'wanted');
    await tester.pumpAndSettle();
    expect(_names(tester), ['outer', 'wanted']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(_names(tester), ['outer', 'unrelated']);
    expect(_symbolFocus(tester).focusNode?.hasPrimaryFocus, isTrue);

    await _sendFindChord(tester);
    expect(field, findsOneWidget);
    final input = tester.widget<TextField>(field).controller!;
    expect(input.text, 'wanted');
    expect(
      input.selection,
      const TextSelection(baseOffset: 0, extentOffset: 6),
    );
    expect(_names(tester), ['outer', 'wanted']);
    expect(
      await commands.execute(_filterCommand),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<IconButton>(find.byKey(_filterButton)).isSelected,
      isFalse,
    );
    expect(_names(tester), ['outer', 'unrelated']);

    expect(
      await commands.execute('outline.expand'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    await tester.enterText(field, 'wtd');
    await tester.pumpAndSettle();
    expect(_names(tester), ['outer', 'wanted', 'other', 'unrelated']);
    final highlighted =
        _tiles(tester).firstWhere((tile) => _label(tile) == 'wanted');
    final span = (highlighted.title! as Text).textSpan as TextSpan;
    expect(
      span.children?.whereType<TextSpan>().any(
            (part) => part.style?.fontWeight == FontWeight.bold,
          ),
      isTrue,
    );

    await tester.tap(find.byKey(_filterButton));
    await tester.pumpAndSettle();
    expect(_names(tester), ['outer', 'wanted']);
    await tester.enterText(field, 'absentSymbol');
    await tester.pumpAndSettle();
    expect(_names(tester), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(_names(tester), ['outer', 'wanted', 'other', 'unrelated']);
    expect(_symbolFocus(tester).focusNode?.hasPrimaryFocus, isTrue);

    final editor = find.byType(RustTextInputField);
    await tester.tapAt(tester.getTopLeft(editor) + const Offset(75, 18));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(file.readAsBytesSync(), orderedEquals(before));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
