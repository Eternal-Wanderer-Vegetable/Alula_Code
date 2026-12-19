import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('P05.416 Focus Panel reveals and focuses the selected panel',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-panel-focus-');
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

    const command = 'workbench.action.focusPanel';
    const toggle = 'workbench.action.togglePanel';
    const zen = 'workbench.action.toggleZenMode';
    final pane = find.byKey(const ValueKey('wb-region-panel'));
    final palette = find.byKey(const ValueKey('quick-input'));
    final tabs = find.descendant(of: pane, matching: find.byType(TabBar));
    final results = find.byKey(const ValueKey('problems-results-focus'));

    Future<void> invoke(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> focusEditor() async {
      final field = tester.widget<RustTextInputField>(
        find.byType(RustTextInputField).first,
      );
      field.focusNode!.requestFocus();
      await tester.pump();
      expect(field.focusNode!.hasPrimaryFocus, isTrue);
    }

    Future<void> chooseFromPalette() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '将焦点移到面板',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qi-查看: 将焦点移到面板')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    void expectPanel(int index) {
      expect(tester.widget<TabBar>(tabs).controller!.index, index);
      final status = find.byType(AlulaStatusBar);
      if (status.evaluate().isNotEmpty) {
        expect(tester.widget<AlulaStatusBar>(status).panelCollapsed, isFalse);
      }
    }

    expect(commands.byId(command), isNotNull);
    expect(pane, findsNothing);
    await focusEditor();
    await chooseFromPalette();
    expectPanel(0);
    expect(tester.widget<Focus>(results).focusNode!.hasPrimaryFocus, isTrue);

    await invoke('view.panelCompletions');
    expectPanel(1);
    await invoke(toggle);
    expect(pane, findsNothing);
    await focusEditor();
    await chooseFromPalette();
    expectPanel(1);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'panel tabs');

    await invoke('workbench.action.positionPanelRight');
    await invoke(toggle);
    expect(pane, findsNothing);
    await invoke(zen);
    expect(pane, findsNothing);
    await focusEditor();
    await chooseFromPalette();
    expectPanel(1);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'panel tabs');
    await invoke(zen);
    expectPanel(1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    final searchLayout = LayoutStore(path: '${temp.path}/search-layout.json');
    final layout = WorkbenchLayout();
    expect(layout.moveSidebarView('search', panelSidebarViewLocation), isTrue);
    searchLayout.save(layout.root);
    expect(searchLayout.tryLoad(), isNotNull);
    layout.dispose();
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: searchLayout,
        sessionStore: SessionStore(path: '${temp.path}/search-session.json'),
        keybindingsStore:
            KeybindingsStore(path: '${temp.path}/search-keybindings.json'),
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pumpAndSettle();
    await invoke('view.search');
    final search = find.descendant(
      of: pane,
      matching: find.byKey(const ValueKey('search-input')),
    );
    final shownIndex = tester.widget<TabBar>(tabs).controller!.index;
    await invoke(toggle);
    expect(pane, findsNothing);
    await focusEditor();
    await chooseFromPalette();
    expectPanel(shownIndex);
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
