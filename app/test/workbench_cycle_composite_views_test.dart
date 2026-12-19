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
  testWidgets('P05.424 the palette cycles mounted panel and secondary views', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = Directory.systemTemp.createTempSync('alula-cycle-views-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final document = File('${dir.path}/one.txt')
      ..writeAsStringSync('first 🐙\r\nsecond\r\n');
    late LayoutStore layoutStore;
    late CommandService commands;

    const previousPanel = 'workbench.action.previousPanelView';
    const nextPanel = 'workbench.action.nextPanelView';
    const previousSecondary = 'workbench.action.previousAuxiliaryBarView';
    const nextSecondary = 'workbench.action.nextAuxiliaryBarView';
    const labels = {
      previousPanel: '上一个面板视图',
      nextPanel: '下一个面板视图',
      previousSecondary: '上一个次侧栏视图',
      nextSecondary: '下一个次侧栏视图',
    };
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final secondary = find.byKey(const ValueKey('wb-region-secondarySidebar'));
    final tabBar = find.descendant(of: panel, matching: find.byType(TabBar));
    final palette = find.byKey(const ValueKey('quick-input'));
    final editor = find.byType(RustTextInputField).first;
    final search = find.byKey(const ValueKey('search-input'));
    final explorer = find.byKey(const ValueKey('explorer-tree-focus'));
    final problems = find.byKey(const ValueKey('problems-results-focus'));

    int panelIndex() => tester.widget<TabBar>(tabBar).controller!.index;
    FocusNode editorFocus() =>
        tester.widget<RustTextInputField>(editor).focusNode!;
    TextSelection selection() =>
        tester.state<RustTextInputFieldState>(editor).editingValue.selection;

    Future<void> mount(String mode) async {
      final profile = Directory('${dir.path}/$mode')..createSync();
      layoutStore = LayoutStore(path: '${profile.path}/layout.json');
      final layout = WorkbenchLayout();
      if (mode == 'empty') {
        expect(
          layout.moveSidebarView('outline', panelSidebarViewLocation),
          isTrue,
        );
      } else {
        expect(
          layout.moveSidebarView('search', secondarySidebarViewLocation),
          isTrue,
        );
        if (mode == 'grouped') {
          expect(
            layout.moveSidebarView(
              'outline',
              secondarySidebarViewLocation,
              sidebarPlacement: (container: 'search', before: false),
            ),
            isTrue,
          );
          expect(
            layout.moveSidebarView('explorer', secondarySidebarViewLocation),
            isTrue,
          );
          layout.selectSidebarView('search');
          expect(layout.setSidebarGroupPaneCollapsed('search', true), isTrue);
        }
      }
      layout.setRegionCollapsed('panel', false);
      layout.setRegionCollapsed(secondarySidebarRegion, false);
      layoutStore.save(layout.root);
      layout.dispose();
      final session = SessionStore(path: '${profile.path}/session.json');
      expect(
        session.save({
          'v': 1,
          'workspace': dir.path,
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
      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            layoutStore: layoutStore,
            sessionStore: session,
            keybindingsStore: KeybindingsStore(
              path: '${profile.path}/keybindings.json',
            ),
            onCommandServiceReady: (value) => commands = value,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> disposePage() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    Future<void> invoke(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> choose(String id) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final label = labels[id]!;
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        label,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-查看: $label')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    await mount('empty');
    expect(panelIndex(), 0);
    for (final id in labels.keys) {
      expect(commands.byId(id), isNotNull, reason: id);
      expect(commands.byId(id)!.shortcut, isNull, reason: id);
    }
    editorFocus().requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final oldSelection = selection();
    for (final id in [nextSecondary, previousSecondary]) {
      await choose(id);
      expect(secondary, findsOneWidget);
      expect(editorFocus().hasPrimaryFocus, isTrue);
      expect(selection(), oldSelection);
    }
    final length = tester.widget<TabBar>(tabBar).controller!.length;
    expect(length, PanelViewTab.values.length + 1);
    await choose(previousPanel);
    expect(panelIndex(), length - 1);
    for (var index = 0; index < length; index++) {
      await choose(nextPanel);
      expect(panelIndex(), index);
      expect(editorFocus().hasPrimaryFocus, isFalse);
    }
    await choose(nextPanel);
    expect(panelIndex(), 0);
    await choose(nextPanel);
    expect(panelIndex(), 1);
    await choose(previousPanel);
    expect(panelIndex(), 0);
    expect(tester.widget<Focus>(problems).focusNode!.hasPrimaryFocus, isTrue);
    await invoke('workbench.action.closePanel');
    await invoke('workbench.action.closeAuxiliaryBar');
    for (final id in labels.keys) {
      await choose(id);
      expect(panel, findsNothing);
      expect(secondary, findsNothing);
      expect(editorFocus().hasPrimaryFocus, isTrue);
      expect(selection(), oldSelection);
    }
    await disposePage();

    await mount('single');
    await invoke('workbench.action.focusAuxiliaryBar');
    await tester.enterText(search, 'second');
    for (final id in [previousSecondary, nextSecondary]) {
      await choose(id);
      expect(secondary, findsOneWidget);
      final field = tester.widget<TextField>(search);
      expect(field.focusNode!.hasPrimaryFocus, isTrue);
      expect(field.controller!.text, 'second');
    }
    await disposePage();

    await mount('grouped');
    expect(
      find.byKey(const ValueKey('secondary-sidebar-entry-outline')),
      findsNothing,
    );
    final entryList = find.byKey(
      const ValueKey('secondary-sidebar-entry-search'),
    );
    final explorerEntry = find.byKey(
      const ValueKey('secondary-sidebar-entry-explorer'),
    );
    expect(entryList, findsOneWidget);
    expect(explorerEntry, findsOneWidget);
    await choose(nextSecondary);
    expect(tester.widget<Focus>(explorer).focusNode!.hasPrimaryFocus, isTrue);
    await choose(previousSecondary);
    expect(search, findsNothing);
    final expandedPane =
        find.byKey(const ValueKey('builtin-view-focus-outline'));
    expect(
        tester.widget<Focus>(expandedPane).focusNode?.hasPrimaryFocus, isTrue);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    final saved = layoutStore.tryLoad()!;
    expect(saved.secondarySidebarView, 'search');
    expect(saved.sidebarGroupCollapsedPanes, {'search'});
    expect(saved.sidebarViewPlacements['outline']!.container, 'search');
    await disposePage();
  });
}
