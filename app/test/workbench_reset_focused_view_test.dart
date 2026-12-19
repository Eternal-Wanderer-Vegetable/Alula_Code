import 'dart:convert';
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
  testWidgets('P05.425 reset applies only to the currently focused view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-focused-reset-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File('${temp.path}/one.txt')
      ..writeAsStringSync('\uFEFFfirst 🐙\r\nsecond\r\n');
    final original = file.readAsBytesSync();

    const id = 'workbench.action.resetFocusedViewLocation';
    const label = '重置聚焦的视图位置';
    final search = find.byKey(const ValueKey('search-input'));
    final palette = find.byKey(const ValueKey('quick-input'));
    late CommandService commands;

    for (final mode in [
      'default',
      'independent-secondary',
      'grouped-secondary',
      'independent-panel',
      'grouped-panel',
      'grouped-primary',
      'group-owner',
    ]) {
      final profile = Directory('${temp.path}/$mode')..createSync();
      final layoutStore = LayoutStore(path: '${profile.path}/layout.json');
      final session = SessionStore(path: '${profile.path}/session.json');
      final keybindings = KeybindingsStore(
        path: '${profile.path}/keybindings.json',
      );
      File(keybindings.resolvePath()).writeAsStringSync(
        jsonEncode([
          {'key': 'f9', 'command': id, 'when': 'focusedView != ""'},
        ]),
      );
      expect(
        session.save({
          'v': 1,
          'workspace': temp.path,
          'groups': [
            {
              'region': 'editor',
              'active': 10,
              'docs': [
                {'id': 10, 'path': file.path},
              ],
            },
          ],
        }),
        isTrue,
      );

      final layout = WorkbenchLayout();
      if (mode != 'group-owner') {
        expect(
          layout.moveSidebarView('outline', secondarySidebarViewLocation),
          isTrue,
        );
      }
      switch (mode) {
        case 'independent-secondary':
          expect(
            layout.moveSidebarView('search', secondarySidebarViewLocation),
            isTrue,
          );
        case 'grouped-secondary':
          expect(
            layout.moveSidebarView(
              'search',
              secondarySidebarViewLocation,
              sidebarPlacement: (container: 'outline', before: false),
            ),
            isTrue,
          );
        case 'independent-panel':
          expect(
            layout.moveSidebarView('search', panelSidebarViewLocation),
            isTrue,
          );
        case 'grouped-panel':
          expect(
            layout.moveSidebarView(
              'search',
              panelSidebarViewLocation,
              panelPlacement: (tab: PanelViewTab.diagnostics, before: false),
            ),
            isTrue,
          );
        case 'grouped-primary':
          expect(
            layout.moveSidebarView('search', secondarySidebarViewLocation),
            isTrue,
          );
          expect(
            layout.moveSidebarView(
              'search',
              primarySidebarViewLocation,
              sidebarPlacement: (container: 'explorer', before: false),
            ),
            isTrue,
          );
        case 'group-owner':
          expect(
            layout.moveSidebarView('search', secondarySidebarViewLocation),
            isTrue,
          );
          expect(
            layout.moveSidebarView(
              'outline',
              secondarySidebarViewLocation,
              sidebarPlacement: (container: 'search', before: false),
            ),
            isTrue,
          );
          expect(
            layout.moveSidebarView(
              'git',
              secondarySidebarViewLocation,
              sidebarPlacement: (container: 'search', before: false),
            ),
            isTrue,
          );
          layout.setSidebarGroupPaneWeights('search', {
            'search': .5,
            'outline': .3,
            'git': .2,
          });
          expect(layout.setSidebarGroupPaneCollapsed('git', true), isTrue);
      }
      final initialLocation = layout.sidebarViewLocation('search');
      layoutStore.save(layout.root);
      layout.dispose();
      final before = layoutStore.tryLoad()!;

      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            layoutStore: layoutStore,
            sessionStore: session,
            keybindingsStore: keybindings,
            onCommandServiceReady: (value) => commands = value,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(commands.byId(id), isNotNull);
      expect(commands.byId(id)!.shortcut, isNull);

      expect(
        await commands.execute('view.search'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      await tester.enterText(search, 'second');
      await tester.pumpAndSettle();
      expect(commands.context['focusedView'], 'search');
      expect(commands.isEnabled(id), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        label,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qi-查看: $label')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      final input = find.byType(RustTextInputField).first;
      tester.widget<RustTextInputField>(input).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      expect(commands.context['focusedView'], '');
      expect(await commands.execute(id), CommandExecutionStatus.hidden);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      final afterEditor = layoutStore.tryLoad()!;
      expect(
        normalizeSidebarViewLocations(
          afterEditor.sidebarViewLocations,
        )['search'],
        initialLocation,
      );
      expect(afterEditor.sidebarViewPlacements, before.sidebarViewPlacements);
      expect(afterEditor.panelViewPlacements, before.panelViewPlacements);

      tester.widget<TextField>(search).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      final primarySearch = find.descendant(
        of: find.byKey(const ValueKey('wb-region-sidebar')),
        matching: search,
      );
      final field = tester.widget<TextField>(primarySearch);
      expect(field.focusNode!.hasPrimaryFocus, isTrue, reason: mode);
      expect(field.controller!.text, 'second', reason: mode);
      final after = layoutStore.tryLoad()!;
      final locations = normalizeSidebarViewLocations(
        after.sidebarViewLocations,
      );
      expect(locations['search'], primarySidebarViewLocation);
      expect(locations['outline'], secondarySidebarViewLocation);
      expect(after.sidebarViewPlacements.containsKey('search'), isFalse);
      expect(after.panelViewPlacements.containsKey('search'), isFalse);
      if (mode == 'group-owner') {
        expect(after.secondarySidebarView, 'outline');
        expect(after.sidebarViewPlacements['git'], (
          container: 'outline',
          before: false,
        ));
        expect(after.sidebarGroupCollapsedPanes, {'git'});
        expect(
          after.sidebarGroupPaneWeights['outline'],
          before.sidebarGroupPaneWeights['outline'],
        );
        expect(
          after.sidebarGroupPaneWeights['git'],
          before.sidebarGroupPaneWeights['git'],
        );
      }
      expect(file.readAsBytesSync(), original);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
