import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/secondary_sidebar_layout.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'P05.417 Focus Secondary Side Bar preserves the active view and focus',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-secondary-focus-');
    addTearDown(() => temp.deleteSync(recursive: true));
    late CommandService commands;

    const command = 'workbench.action.focusAuxiliaryBar';
    const toggle = 'workbench.action.toggleAuxiliaryBar';
    const zen = 'workbench.action.toggleZenMode';
    final sidebar = find.byKey(const ValueKey('wb-region-secondarySidebar'));
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final palette = find.byKey(const ValueKey('quick-input'));
    final search = find.descendant(
      of: sidebar,
      matching: find.byKey(const ValueKey('search-input')),
    );

    Future<void> mount({required bool withSearch}) async {
      final tag = withSearch ? 'search' : 'empty';
      final store = LayoutStore(path: '${temp.path}/layout-$tag.json');
      final layout = WorkbenchLayout();
      if (withSearch) {
        expect(layout.moveSidebarView('search', secondarySidebarViewLocation),
            isTrue);
      }
      layout.setRegionCollapsed(secondarySidebarRegion, true);
      store.save(layout.root);
      expect(store.tryLoad(), isNotNull);
      layout.dispose();

      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          layoutStore: store,
          sessionStore: SessionStore(path: '${temp.path}/session-$tag.json'),
          keybindingsStore:
              KeybindingsStore(path: '${temp.path}/keybindings-$tag.json'),
          onCommandServiceReady: (value) => commands = value,
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> invoke(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    FocusNode editorFocus() => tester
        .widget<RustTextInputField>(
          find.byType(RustTextInputField).first,
        )
        .focusNode!;

    Future<void> focusEditor() async {
      editorFocus().requestFocus();
      await tester.pump();
      expect(editorFocus().hasPrimaryFocus, isTrue);
    }

    Future<void> chooseFromPalette() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '将焦点移到次侧栏',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qi-查看: 将焦点移到次侧栏')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    await mount(withSearch: false);
    expect(commands.byId(command), isNotNull);
    expect(sidebar, findsNothing);
    await focusEditor();
    await chooseFromPalette();
    expect(sidebar, findsOneWidget);
    expect(search, findsNothing);
    expect(editorFocus().hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await mount(withSearch: true);
    expect(sidebar, findsNothing);
    await focusEditor();
    await chooseFromPalette();
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);
    expect(
        tester.getRect(sidebar).left, greaterThan(tester.getRect(editor).left));
    await tester.enterText(search, 'sample query');
    await invoke(toggle);
    expect(sidebar, findsNothing);
    await invoke('workbench.action.moveSideBarRight');
    await focusEditor();
    await chooseFromPalette();
    expect(tester.getRect(sidebar).left, lessThan(tester.getRect(editor).left));
    expect(tester.widget<TextField>(search).controller!.text, 'sample query');
    await invoke(toggle);
    await invoke(zen);
    expect(sidebar, findsNothing);
    await focusEditor();
    await chooseFromPalette();
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);
    await invoke(zen);
    expect(sidebar, findsOneWidget);
    expect(tester.widget<TextField>(search).controller!.text, 'sample query');
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
