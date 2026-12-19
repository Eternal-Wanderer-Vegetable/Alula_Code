import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'P05.423 explicit hide commands preserve editors and Zen layout',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('alula-hide-layout-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final document = File('${temp.path}/one.txt')
        ..writeAsStringSync('first line 🐙\r\nsecond line\r\n');
      final layoutStore = LayoutStore(path: '${temp.path}/layout.json');
      final sessionStore = SessionStore(path: '${temp.path}/session.json');
      final keybindingsStore = KeybindingsStore(
        path: '${temp.path}/keybindings.json',
      );
      late CommandService commands;

      const zen = 'workbench.action.toggleZenMode';
      const regions = [
        (
          name: 'sidebar',
          hide: 'workbench.action.closeSidebar',
          focus: 'workbench.action.focusSideBar',
          label: '关闭主侧栏',
        ),
        (
          name: 'secondarySidebar',
          hide: 'workbench.action.closeAuxiliaryBar',
          focus: 'workbench.action.focusAuxiliaryBar',
          label: '隐藏次侧栏',
        ),
        (
          name: 'panel',
          hide: 'workbench.action.closePanel',
          focus: 'workbench.action.focusPanel',
          label: '隐藏面板',
        ),
      ];
      final layout = WorkbenchLayout();
      expect(
        layout.moveSidebarView('search', secondarySidebarViewLocation),
        isTrue,
      );
      for (final part in regions) {
        layout.setRegionCollapsed(part.name, false);
      }
      layoutStore.save(layout.root);
      layout.dispose();
      expect(
        sessionStore.save({
          'v': 1,
          'workspace': temp.path,
          'groups': [
            {
              'region': 'editor',
              'active': 10,
              'docs': [
                {'id': 10, 'path': document.path},
              ],
            },
          ],
        }),
        isTrue,
      );

      Future<void> mount() async {
        await tester.pumpWidget(
          MaterialApp(
            home: WorkbenchPage(
              layoutStore: layoutStore,
              sessionStore: sessionStore,
              keybindingsStore: keybindingsStore,
              onCommandServiceReady: (value) => commands = value,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> invoke(String id) async {
        expect(await commands.execute(id), CommandExecutionStatus.executed);
        await tester.pumpAndSettle();
      }

      final palette = find.byKey(const ValueKey('quick-input'));
      final search = find.byKey(const ValueKey('search-input'));
      final editor = find.byType(RustTextInputField).first;
      Finder region(String name) => find.byKey(ValueKey('wb-region-$name'));
      FocusNode editorFocus() =>
          tester.widget<RustTextInputField>(editor).focusNode!;
      TextSelection editorSelection() =>
          tester.state<RustTextInputFieldState>(editor).editingValue.selection;

      void expectVisible(String name, String id, bool visible) {
        expect(commands.byId(id), isNotNull);
        expect(commands.isVisible(id), visible, reason: id);
        expect(region(name), visible ? findsOneWidget : findsNothing);
      }

      Future<void> hideThroughPalette(
        String label, {
        required bool visible,
      }) async {
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(of: palette, matching: find.byType(TextField)),
          label,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('qi-查看: $label')),
          visible ? findsOneWidget : findsNothing,
        );
        await tester.sendKeyEvent(
          visible ? LogicalKeyboardKey.enter : LogicalKeyboardKey.escape,
        );
        await tester.pumpAndSettle();
        expect(palette, findsNothing);
      }

      await mount();
      await invoke('view.search');
      await tester.enterText(search, 'second');
      editorFocus().requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final selection = editorSelection();
      expect(selection.baseOffset, greaterThan(0));

      for (final part in regions) {
        expectVisible(part.name, part.hide, true);
        await invoke('workbench.action.focusStatusBar');
        await hideThroughPalette(part.label, visible: true);
        expectVisible(part.name, part.hide, false);
        expect(editorFocus().hasPrimaryFocus, isTrue);
        expect(editorSelection(), selection);
        expect(
          await commands.execute(part.hide),
          CommandExecutionStatus.hidden,
        );
        await hideThroughPalette(part.label, visible: false);
        await invoke(part.focus);
        expectVisible(part.name, part.hide, true);
      }
      expect(tester.widget<TextField>(search).controller!.text, 'second');

      await invoke(zen);
      for (final part in regions) {
        expectVisible(part.name, part.hide, false);
        await invoke(part.focus);
        await hideThroughPalette(part.label, visible: true);
      }
      await invoke(zen);
      for (final part in regions) {
        expectVisible(part.name, part.hide, true);
        await invoke(part.hide);
      }

      await invoke(zen);
      for (final part in regions) {
        await invoke(part.focus);
        expectVisible(part.name, part.hide, true);
      }
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await mount();
      for (final part in regions) {
        expectVisible(part.name, part.hide, true);
        await invoke(part.hide);
      }
      await invoke(zen);
      for (final part in regions) {
        expectVisible(part.name, part.hide, false);
      }

      await invoke(zen);
      await invoke(regions[1].focus);
      await invoke(zen);
      expectVisible(regions[1].name, regions[1].hide, true);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
