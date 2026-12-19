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
  testWidgets('P05.419 the main workbench cycles focus across visible regions',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-region-focus-');
    addTearDown(() => temp.deleteSync(recursive: true));
    late CommandService commands;
    final store = LayoutStore(path: '${temp.path}/layout.json');
    final layout = WorkbenchLayout();
    expect(
        layout.moveSidebarView('search', secondarySidebarViewLocation), isTrue);
    layout.setRegionCollapsed('panel', false);
    layout.setRegionCollapsed(secondarySidebarRegion, false);
    store.save(layout.root);
    layout.dispose();
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: store,
        sessionStore: SessionStore(path: '${temp.path}/session.json'),
        keybindingsStore:
            KeybindingsStore(path: '${temp.path}/keybindings.json'),
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pumpAndSettle();

    const next = 'workbench.action.focusNextPart';
    const previous = 'workbench.action.focusPreviousPart';
    const togglePanel = 'workbench.action.togglePanel';
    const toggleSecondary = 'workbench.action.toggleAuxiliaryBar';
    const zen = 'workbench.action.toggleZenMode';
    final palette = find.byKey(const ValueKey('quick-input'));

    String? focusedPart() {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context?.widget.key == const ValueKey('status-bar-keyboard-focus')) {
        return 'statusBar';
      }
      String? result;
      context?.visitAncestorElements((element) {
        final key = element.widget.key;
        if (key == const ValueKey('status-bar-keyboard-focus')) {
          result = 'statusBar';
          return false;
        }
        if (key is ValueKey<String> && key.value.startsWith('wb-region-')) {
          result = key.value.substring('wb-region-'.length);
          return false;
        }
        return true;
      });
      return result;
    }

    Future<void> focusEditor() async {
      tester
          .widget<RustTextInputField>(find.byType(RustTextInputField).first)
          .focusNode!
          .requestFocus();
      await tester.pumpAndSettle();
      expect(focusedPart(), 'editor');
    }

    Future<void> step({required bool reverse}) async {
      if (reverse) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      if (reverse) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    Future<void> cycle(List<String> expected, {bool reverse = false}) async {
      await focusEditor();
      for (final part in expected) {
        await step(reverse: reverse);
        expect(focusedPart(), part);
      }
    }

    Future<void> invoke(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> chooseFromPalette(String title) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        title,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-查看: $title')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    expect(commands.byId(next), isNotNull);
    expect(commands.byId(previous), isNotNull);
    await cycle([
      'panel',
      'secondarySidebar',
      'statusBar',
      'activity',
      'sidebar',
      'editor'
    ]);
    await cycle([
      'sidebar',
      'activity',
      'statusBar',
      'secondarySidebar',
      'panel',
      'editor'
    ], reverse: true);

    await invoke(togglePanel);
    await invoke(toggleSecondary);
    await cycle(['statusBar', 'activity', 'sidebar', 'editor']);
    await cycle(['sidebar', 'activity', 'statusBar', 'editor'], reverse: true);

    for (final location in ['top', 'bottom']) {
      await invoke('workbench.action.activityBarLocation.$location');
      await cycle(['statusBar', 'sidebar', 'editor']);
      await cycle(['sidebar', 'statusBar', 'editor'], reverse: true);
    }

    await invoke('workbench.action.activityBarLocation.default');
    await focusEditor();
    await chooseFromPalette('将焦点移到下一区域');
    expect(focusedPart(), 'statusBar');
    await chooseFromPalette('将焦点移到上一区域');
    expect(focusedPart(), 'editor');

    await invoke(zen);
    await cycle(['editor', 'editor']);
    await cycle(['editor', 'editor'], reverse: true);
    await invoke(zen);
    await cycle(['statusBar', 'activity', 'sidebar', 'editor']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
