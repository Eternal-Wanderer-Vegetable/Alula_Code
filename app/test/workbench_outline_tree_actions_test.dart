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
import 'helpers/material_tooltip.dart';

const _collapse = 'outline.collapse';
const _expand = 'outline.expand';
const _collapseTitle = '折叠全部符号';
const _expandTitle = '展开全部符号';
const _filter = ValueKey('outline-filter');
const _symbols = ValueKey('outline-symbols-focus');
const _toolbarButton = ValueKey('outline-tree-toggle');

Finder _row(String name) =>
    find.descendant(of: find.byKey(_symbols), matching: find.text(name));

void _expectAction(WidgetTester tester, String title) {
  expect(find.byKey(_toolbarButton), findsOneWidget);
  expect(tester.widget<IconButton>(find.byKey(_toolbarButton)).tooltip, title);
}

void main() {
  testWidgets('P05.446 cold Outline preserves the empty workbench',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-empty-outline-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final path = temp.path;
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: LayoutStore(path: '$path/layout.json'),
        sessionStore: SessionStore(path: '$path/session.json'),
        keybindingsStore: KeybindingsStore(path: '$path/keybindings.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    expect(await commands.execute('workbench.action.closeAllEditors'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(await commands.execute('outline.focus'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(find.byType(RustTextInputField), findsNothing);
    _expectAction(tester, _collapseTitle);
    await tester.tap(find.byKey(_toolbarButton), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    _expectAction(tester, _collapseTitle);
    expect(find.byKey(_symbols), findsNothing);
    expect(find.byType(RustTextInputField), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('P05.446 Outline title actions collapse and expand every branch',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-outline-actions-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final path = temp.path;
    final workspace = Directory('${temp.path}/workspace')..createSync();
    final tree = File('${workspace.path}/lib.rs')
      ..writeAsStringSync(
        'mod outer {\r\n'
        '    mod nested {\r\n'
        '        fn inner() {}\r\n'
        '    }\r\n'
        '}\r\n'
        'mod second {\r\n'
        '    fn sibling() {}\r\n'
        '}\r\n',
      );
    final leaf = File('${workspace.path}/leaf.rs')
      ..writeAsStringSync('fn lone() {}\r\n');
    final plain = File('${workspace.path}/plain.txt')
      ..writeAsStringSync('plain\r\n');
    final before = {
      for (final file in [tree, leaf, plain]) file: file.readAsBytesSync()
    };
    final session = SessionStore(path: '$path/session.json');
    expect(
        session.save({
          'v': 1,
          'workspace': workspace.path,
          'focused': 'editor',
          'groups': [
            {
              'region': 'editor',
              'active': 20,
              'docs': [
                {'id': 20, 'path': tree.path},
                {'id': 21, 'path': leaf.path},
                {'id': 22, 'path': plain.path},
              ],
            },
          ],
        }),
        isTrue);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: LayoutStore(path: '$path/layout.json'),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '$path/keybindings.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    for (final id in [_collapse, _expand]) {
      expect(commands.byId(id)?.id, id);
      expect(commands.byId(id)?.shortcut, isNull);
    }
    final editor = find.byType(RustTextInputField);
    await tester.tapAt(tester.getTopLeft(editor) + const Offset(67, 18));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final source = tester.widget<RustTextInputField>(editor).focusNode!;
    final selection =
        tester.state<RustTextInputFieldState>(editor).editingValue.selection;

    expect(await commands.execute('outline.focus'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    _expectAction(tester, _collapseTitle);
    expect(_row('inner'), findsOneWidget);
    expect(_row('sibling'), findsOneWidget);
    expect(source.hasPrimaryFocus, isTrue);
    await tester.tap(find.byKey(_toolbarButton), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    _expectAction(tester, _expandTitle);
    expect(_row('outer'), findsOneWidget);
    expect(_row('second'), findsOneWidget);
    expect(_row('nested'), findsNothing);
    expect(_row('sibling'), findsNothing);
    expect(source.hasPrimaryFocus, isTrue);

    await tester.tap(find.byKey(_toolbarButton), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    _expectAction(tester, _collapseTitle);
    expect(_row('inner'), findsOneWidget);
    expect(_row('sibling'), findsOneWidget);
    expect(tester.state<RustTextInputFieldState>(editor).editingValue.selection,
        selection);

    final nested =
        find.ancestor(of: _row('nested'), matching: find.byType(ListTile));
    await tester
        .tap(find.descendant(of: nested, matching: find.byMaterialTooltip('折叠符号')));
    await tester.pumpAndSettle();
    _expectAction(tester, _collapseTitle);
    expect(_row('inner'), findsNothing);
    expect(_row('sibling'), findsOneWidget);
    expect(await commands.execute(_collapse), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    _expectAction(tester, _expandTitle);
    expect(await commands.execute(_expand), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    _expectAction(tester, _collapseTitle);
    expect(_row('inner'), findsOneWidget);

    expect(
      await commands.execute('workbench.action.toggleSidebarVisibility'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_toolbarButton), findsNothing);
    expect(await commands.execute(_collapse), CommandExecutionStatus.executed);
    expect(
      await commands.execute('outline.focus'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    _expectAction(tester, _collapseTitle);
    expect(_row('inner'), findsOneWidget);

    expect(await commands.execute('outline.focus'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(_filter), 'inner');
    await tester.pumpAndSettle();
    expect(await commands.execute(_collapse), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(_row('inner'), findsOneWidget);
    // The previous mouse interaction can leave a Material tooltip visible.
    // Escape goes to that overlay before the focused Outline filter.
    Tooltip.dismissAllToolTips();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(_filter), findsNothing);
    expect(_row('inner'), findsNothing);
    _expectAction(tester, _expandTitle);

    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final palette = find.byKey(const ValueKey('quick-input'));
    expect(palette, findsOneWidget);
    for (final title in [_collapseTitle, _expandTitle]) {
      await tester.enterText(
          find.descendant(of: palette, matching: find.byType(TextField)),
          title);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-大纲: $title')), findsNothing);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tab-21')).first);
    await tester.pumpAndSettle();
    _expectAction(tester, _expandTitle);
    expect(_row('lone'), findsOneWidget);
    await tester.tap(find.byKey(_toolbarButton), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    _expectAction(tester, _expandTitle);
    expect(_row('lone'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-22')).first);
    await tester.pumpAndSettle();
    _expectAction(tester, _expandTitle);
    expect(find.byKey(_symbols), findsNothing);
    expect(await commands.execute('workbench.action.closeAllEditors'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    _expectAction(tester, _expandTitle);
    expect(editor, findsNothing);
    for (final entry in before.entries) {
      expect(entry.key.readAsBytesSync(), orderedEquals(entry.value));
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
