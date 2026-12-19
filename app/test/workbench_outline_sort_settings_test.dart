import 'dart:async';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/document_symbols.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _orderedChoices = {
  'outline.sortByPosition': '按位置排序',
  'outline.sortByName': '按名称排序',
  'outline.sortByKind': '按类别排序',
};
const _position = [
  'Record',
  'entry10',
  'mid',
  'nested10',
  'nested2',
  'entry2',
  'ANSWER',
];
const _byName = [
  'ANSWER',
  'entry2',
  'entry10',
  'mid',
  'nested2',
  'nested10',
  'Record',
];
const _byKind = [
  'mid',
  'nested2',
  'nested10',
  'entry2',
  'entry10',
  'ANSWER',
  'Record',
];
const _tree = ValueKey('outline-symbols-focus');
const _menu = ValueKey('outline-sort');

List<String> _rows(WidgetTester tester) {
  final tiles = find.descendant(
    of: find.byKey(_tree),
    matching: find.byType(ListTile),
  );
  return tester
      .widgetList<ListTile>(tiles)
      .map((tile) => (tile.title! as Text).data!)
      .toList();
}

Finder _choice(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(CheckedPopupMenuItem<DocumentSymbolSort>),
    );

Future<void> _checkMenu(WidgetTester tester, String selected) async {
  await tester.tap(find.byKey(_menu), kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
  for (final label in _orderedChoices.values) {
    expect(
      tester
          .widget<CheckedPopupMenuItem<DocumentSymbolSort>>(_choice(label))
          .checked,
      label == selected,
      reason: label,
    );
  }
}

void main() {
  testWidgets(
    'P05.447 Outline sort controls order and restore state per workspace',
    (tester) async {
      // Use desktop collation for the numeric symbol names in this test.
      await runZoned(() async {
        tester.view.physicalSize = const Size(1500, 980);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final home = Directory.systemTemp.createTempSync('alula-outline-sort-');
        addTearDown(() => home.deleteSync(recursive: true));
        final root = home.path;
        final store = LayoutStore(path: '$root/layout.json');
        final workspaces = [
          Directory('$root/one')..createSync(),
          Directory('$root/two')..createSync(),
        ];
        final rust = [
          for (final directory in workspaces)
            File('${directory.path}/main.rs')
              ..writeAsStringSync(
                'struct Record;\r\n'
                'fn entry10() {}\r\n'
                'mod mid {\r\n'
                '    fn nested10() {}\r\n'
                '    fn nested2() {}\r\n'
                '}\r\n'
                'fn entry2() {}\r\n'
                'const ANSWER: usize = 42;\r\n',
              ),
        ];
        final before = [for (final file in rust) file.readAsBytesSync()];
        late CommandService commands;

        Future<void> mount(int workspace) async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          final session = SessionStore(path: '$root/session-$workspace.json');
          expect(
            session.save({
              'v': 1,
              'workspace': workspaces[workspace].path,
              'focused': 'editor',
              'groups': [
                {
                  'region': 'editor',
                  'active': 20,
                  'docs': [
                    {'id': 20, 'path': rust[workspace].path},
                  ],
                },
              ],
            }),
            isTrue,
          );
          await tester.pumpWidget(
            MaterialApp(
              home: WorkbenchPage(
                layoutStore: store,
                sessionStore: session,
                keybindingsStore: KeybindingsStore(
                  path: '$root/keybindings.json',
                ),
                onCommandServiceReady: (value) => commands = value,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            await commands.execute('outline.focus'),
            CommandExecutionStatus.executed,
          );
          await tester.pumpAndSettle();
        }

        await mount(0);
        for (final id in _orderedChoices.keys) {
          expect(commands.byId(id)?.id, id);
          expect(commands.byId(id)?.shortcut, isNull);
        }
        expect(_rows(tester), _position);
        final editor = find.byType(RustTextInputField);
        await tester.tapAt(tester.getTopLeft(editor) + const Offset(65, 18),
            kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        final focus = tester.widget<RustTextInputField>(editor).focusNode!;
        final selection = tester
            .state<RustTextInputFieldState>(editor)
            .editingValue
            .selection;
        expect(focus.hasPrimaryFocus, isTrue);
        await _checkMenu(tester, '按位置排序');
        await tester.tap(_choice('按名称排序'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(_rows(tester), _byName);
        expect(focus.hasPrimaryFocus, isTrue);
        expect(
            tester
                .state<RustTextInputFieldState>(editor)
                .editingValue
                .selection,
            selection);

        expect(
          await commands.execute('outline.sortByKind'),
          CommandExecutionStatus.executed,
        );
        await tester.pumpAndSettle();
        expect(_rows(tester), _byKind);
        await _checkMenu(tester, '按类别排序');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        final palette = find.byKey(const ValueKey('quick-input'));
        expect(palette, findsOneWidget);
        for (final title in _orderedChoices.values) {
          await tester.enterText(
            find.descendant(of: palette, matching: find.byType(TextField)),
            title,
          );
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey('qi-大纲: $title')), findsNothing);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        await mount(1);
        expect(_rows(tester), _position);
        await _checkMenu(tester, '按位置排序');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await mount(0);
        expect(_rows(tester), _byKind);
        await _checkMenu(tester, '按类别排序');
        await tester.tap(_choice('按位置排序'));
        await tester.pumpAndSettle();
        expect(_rows(tester), _position);
        await mount(0);
        expect(_rows(tester), _position);
        for (int index = 0; index < rust.length; index++) {
          expect(rust[index].readAsBytesSync(), orderedEquals(before[index]));
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }, zoneValues: {#test.allowFormatting: true});
    },
  );
}
