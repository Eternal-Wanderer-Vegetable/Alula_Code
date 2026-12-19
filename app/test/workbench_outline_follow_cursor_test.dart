import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _command = 'outline.followCursor';
const _toggle = ValueKey('outline-follow-cursor');
const _fold = ValueKey('outline-tree-toggle');
const _symbols = ValueKey('outline-symbols-focus');
const _picker = ValueKey('quick-input');

Finder _row(String name) => find.descendant(
  of: find.byKey(_symbols),
  matching: find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
);

bool? _following(WidgetTester tester) =>
    tester.widget<IconButton>(find.byKey(_toggle)).isSelected;

Finder _viewport() => find.descendant(
  of: find.byKey(_symbols),
  matching: find.byType(Scrollable),
);

void _expectVisibleSelected(WidgetTester tester, String name) {
  final match = _row(name);
  expect(match, findsOneWidget);
  expect(tester.widget<ListTile>(match).selected, isTrue);
  final row = tester.getRect(match);
  final viewport = tester.getRect(_viewport());
  expect(row.top, greaterThanOrEqualTo(viewport.top - .5));
  expect(row.bottom, lessThanOrEqualTo(viewport.bottom + .5));
}

Future<void> _gotoItem(
  WidgetTester tester,
  CommandService commands,
  int item,
) async {
  // The module declaration is line 1 and item000 begins on line 2.
  final navigating = commands.execute('workbench.action.gotoLine');
  await tester.pumpAndSettle();
  final input = find.descendant(
    of: find.byKey(_picker),
    matching: find.byType(TextField),
  );
  await tester.enterText(input, ':${item + 2}:8');
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(await navigating, CommandExecutionStatus.executed);
  expect(find.byKey(_picker), findsNothing);
}

void main() {
  testWidgets(
    'P05.448 Outline follows a real caret and keeps per-workspace state',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 940);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('alula-outline-follow-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final root = temp.path;
      final store = LayoutStore(path: '$root/layout.json');
      final text = [
        'mod root {',
        for (var i = 0; i < 100; i++)
          '    fn item${i.toString().padLeft(3, '0')}() {}',
        '}',
        '',
      ].join('\r\n');
      final workspaces = [
        Directory('$root/scope-a')..createSync(),
        Directory('$root/scope-b')..createSync(),
      ];
      final files = [
        for (final workspace in workspaces)
          File('${workspace.path}/lib.rs')..writeAsStringSync(text),
      ];
      final bytes = [for (final file in files) file.readAsBytesSync()];
      late CommandService commands;
      Future<void> mount(int scope) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        final session = SessionStore(path: '$root/session-$scope.json');
        expect(
          session.save({
            'v': 1,
            'workspace': workspaces[scope].path,
            'focused': 'editor',
            'groups': [
              {
                'region': 'editor',
                'active': 99,
                'docs': [
                  {'id': 99, 'path': files[scope].path},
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
      expect(commands.byId(_command)?.id, _command);
      expect(commands.byId(_command)?.shortcut, isNull);
      expect(_following(tester), isFalse);
      await _gotoItem(tester, commands, 76);
      expect(_row('item076'), findsNothing);
      final input = find.byType(RustTextInputField);
      final editorState = tester.state<RustTextInputFieldState>(input);
      final selection = editorState.editingValue.selection;
      await tester.tap(find.byKey(_toggle), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_following(tester), isTrue);
      _expectVisibleSelected(tester, 'item076');
      expect(
        tester.widget<RustTextInputField>(input).focusNode?.hasPrimaryFocus,
        isTrue,
      );
      expect(editorState.editingValue.selection, selection);

      await _gotoItem(tester, commands, 82);
      _expectVisibleSelected(tester, 'item082');
      await tester.tap(find.byKey(_fold), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_row('item082'), findsNothing);
      expect(_row('root'), findsOneWidget);
      await _gotoItem(tester, commands, 96);
      _expectVisibleSelected(tester, 'item096');

      expect(await commands.execute(_command), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      expect(_following(tester), isFalse);
      final list = tester.state<ScrollableState>(_viewport());
      final pixels = list.position.pixels;
      await _gotoItem(tester, commands, 3);
      _expectVisibleSelected(tester, 'item096');
      expect(list.position.pixels, pixels);

      expect(await commands.execute(_command), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      _expectVisibleSelected(tester, 'item003');
      await mount(0);
      expect(_following(tester), isTrue);
      await mount(1);
      expect(_following(tester), isFalse);
      expect(
        await commands.execute('workbench.action.closeAllEditors'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      expect(find.byType(RustTextInputField), findsNothing);
      expect(await commands.execute(_command), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      expect(_following(tester), isTrue);
      await mount(1);
      expect(_following(tester), isFalse);
      for (var i = 0; i < files.length; i++) {
        expect(files[i].readAsBytesSync(), orderedEquals(bytes[i]));
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
