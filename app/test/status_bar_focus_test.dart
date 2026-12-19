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

void main() {
  testWidgets(
      'P05.418 Focus Status Bar, navigate actions and return to the editor',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-status-focus-');
    addTearDown(() => temp.deleteSync(recursive: true));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: LayoutStore(path: '${temp.path}/layout.json'),
        sessionStore: SessionStore(path: '${temp.path}/session.json'),
        keybindingsStore:
            KeybindingsStore(path: '${temp.path}/keybindings.json'),
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pumpAndSettle();

    const command = 'workbench.action.focusStatusBar';
    const toggle = 'workbench.action.toggleStatusbarVisibility';
    const zen = 'workbench.action.toggleZenMode';
    final bar = find.byKey(const ValueKey('status-bar-keyboard-focus'));
    final problems = find.byKey(const ValueKey('status-problems'));
    final panelToggle = find.byKey(const ValueKey('status-panel'));
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final palette = find.byKey(const ValueKey('quick-input'));

    Future<void> invoke(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> key(LogicalKeyboardKey logicalKey) async {
      await tester.sendKeyEvent(logicalKey);
      await tester.pumpAndSettle();
    }

    Future<void> chooseFromPalette() async {
      await key(LogicalKeyboardKey.f1);
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '将焦点移到状态栏',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qi-查看: 将焦点移到状态栏')), findsOneWidget);
      await key(LogicalKeyboardKey.enter);
      expect(palette, findsNothing);
    }

    FocusNode getEditor() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .focusNode!;

    FocusNode root() => tester.widget<Focus>(bar).focusNode!;
    FocusNode entry(Finder finder) => tester.widget<InkWell>(finder).focusNode!;

    Future<void> focusEditor() async {
      getEditor().requestFocus();
      await tester.pumpAndSettle();
      expect(getEditor().hasPrimaryFocus, isTrue);
    }

    expect(commands.byId(command), isNotNull);
    await focusEditor();
    await chooseFromPalette();
    expect(root().hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.arrowRight);
    expect(entry(problems).hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.end);
    expect(entry(panelToggle).hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.arrowDown);
    expect(entry(problems).hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.arrowUp);
    expect(entry(panelToggle).hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.home);
    expect(entry(problems).hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.escape);
    expect(root().hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.escape);
    expect(getEditor().hasPrimaryFocus, isTrue);
    await chooseFromPalette();
    expect(entry(problems).hasPrimaryFocus, isTrue);
    expect(panel, findsNothing);
    await key(LogicalKeyboardKey.enter);
    expect(panel, findsOneWidget);

    await focusEditor();
    await invoke(toggle);
    expect(bar, findsNothing);
    await chooseFromPalette();
    expect(bar, findsNothing);
    expect(getEditor().hasPrimaryFocus, isTrue);

    await invoke(toggle);
    await chooseFromPalette();
    expect(entry(problems).hasPrimaryFocus, isTrue);
    await focusEditor();
    await invoke(zen);
    expect(bar, findsNothing);
    await chooseFromPalette();
    expect(bar, findsNothing);
    expect(getEditor().hasPrimaryFocus, isTrue);
    await invoke(zen);
    expect(bar, findsOneWidget);
    await chooseFromPalette();
    expect(entry(problems).hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
