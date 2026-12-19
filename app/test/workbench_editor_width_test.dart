import 'dart:io';
import 'dart:math' as math;

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'P05.435 editor width follows the editor column and docked pane priorities',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp = Directory.systemTemp.createTempSync('alula-editor-width-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = temp.path.replaceAll(r'\', '/');
    final sample = File('$root/width.txt')
      ..writeAsStringSync('\uFEFFfirst 中文 🐙\r\nsecond line\r\n');
    final original = sample.readAsBytesSync();
    final layout = LayoutStore(path: '$root/layout.json');
    final session = SessionStore(path: '$root/session.json');
    final bindings = KeybindingsStore(path: '$root/keybindings.json');
    layout.save(defaultLayout());
    expect(
      session.save({
        'v': 1,
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': sample.path},
            ],
          },
        ],
      }),
      isTrue,
    );
    late CommandService commands;
    Future<void> mount() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          layoutStore: layout,
          sessionStore: session,
          keybindingsStore: bindings,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    const increase = 'workbench.action.increaseViewWidth';
    const decrease = 'workbench.action.decreaseViewWidth';
    const resizeStep = 60.0;
    const tolerance = .01;
    Finder region(String id) => find.byKey(ValueKey('wb-region-$id'));
    Size bounds(String id) => tester.getSize(region(id));
    double width(String id) => bounds(id).width;

    Future<void> invoke(String id) async {
      final result = commands.execute(id);
      await tester.pumpAndSettle();
      expect(await result, CommandExecutionStatus.executed, reason: id);
    }

    Future<void> fromPalette(String title) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final palette = find.byKey(const ValueKey('quick-input'));
      expect(palette, findsOneWidget);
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

    await mount();
    expect(commands.byId(increase)?.shortcut, isNull);
    expect(commands.byId(decrease)?.shortcut, isNull);
    expect(commands.byId(increase)?.id, increase);
    expect(commands.byId(decrease)?.id, decrease);
    const sidebar = 'sidebar';
    const secondary = 'secondarySidebar';
    const panel = 'panel';
    const editor = 'editor';
    const togglePrimary = 'workbench.action.toggleSidebarVisibility';
    const toggleSecondary = 'workbench.action.toggleAuxiliaryBar';

    Future<void> comparePair(String donor) async {
      final before = bounds(editor);
      final donorWidth = width(donor);
      await invoke(increase);
      expect(width(editor), closeTo(before.width + resizeStep, tolerance));
      expect(bounds(editor).height, closeTo(before.height, tolerance));
      expect(width(donor), closeTo(donorWidth - resizeStep, tolerance));
      await invoke(decrease);
      expect(width(editor), closeTo(before.width, tolerance));
      expect(width(donor), closeTo(donorWidth, tolerance));
    }

    await comparePair(sidebar);
    await invoke(togglePrimary);
    final unconstrained = bounds(editor);
    await invoke(increase);
    await invoke(decrease);
    expect(bounds(editor), unconstrained);
    await invoke(togglePrimary);

    await invoke(toggleSecondary);
    final rightWidth = width(secondary);
    await comparePair(sidebar);
    expect(width(secondary), closeTo(rightWidth, tolerance));
    await invoke('workbench.action.moveSideBarRight');
    final primaryWidth = width(sidebar);
    await comparePair(secondary);
    expect(width(sidebar), closeTo(primaryWidth, tolerance));
    await invoke('workbench.action.moveSideBarLeft');
    await invoke(toggleSecondary);

    await invoke('workbench.actions.view.problems');
    await invoke('workbench.action.focusPanel');
    await invoke('workbench.action.positionPanelRight');
    final panelFocus = FocusManager.instance.primaryFocus;
    expect(panelFocus, isNotNull);
    final beforeRight = width(editor);
    final beforeRightPanel = width(panel);
    final beforeRightSidebar = width(sidebar);
    final panelDonation = math.min(
        resizeStep, math.max(0.0, beforeRightPanel - panelMinimumWidth));
    await fromPalette('增加编辑器宽度');
    expect(width(editor), closeTo(beforeRight + resizeStep, tolerance));
    expect(width(panel), closeTo(beforeRightPanel - panelDonation, tolerance));
    expect(width(sidebar),
        closeTo(beforeRightSidebar - resizeStep + panelDonation, tolerance));
    expect(FocusManager.instance.primaryFocus, same(panelFocus));
    await fromPalette('减小编辑器宽度');
    expect(width(editor), closeTo(beforeRight, tolerance));
    expect(width(panel),
        closeTo(beforeRightPanel - panelDonation + resizeStep, tolerance));

    await invoke('workbench.action.positionPanelLeft');
    final beforeLeft = width(editor);
    await invoke(increase);
    expect(width(editor), closeTo(beforeLeft + resizeStep, tolerance));
    await invoke(decrease);
    expect(width(editor), closeTo(beforeLeft, tolerance));
    await invoke('workbench.action.toggleMaximizedPanel');
    final sidePanelMaximum = bounds(panel);
    expect(region(editor), findsNothing);
    await invoke(increase);
    expect(bounds(panel), sidePanelMaximum);
    await invoke('workbench.action.toggleMaximizedPanel');
    expect(width(editor), closeTo(beforeLeft, tolerance));

    await invoke('workbench.action.positionPanelBottom');
    await invoke(toggleSecondary);
    for (final (alignment, donor, panelFollows) in [
      ('Left', sidebar, false),
      ('Right', secondary, false),
      ('Justify', sidebar, false),
      ('Center', sidebar, true),
    ]) {
      await invoke('workbench.action.alignPanel$alignment');
      final panelBefore = width(panel);
      final donorWidth = width(donor);
      final editorWidth = width(editor);
      await invoke(increase);
      expect(width(editor), closeTo(editorWidth + resizeStep, tolerance));
      expect(width(donor), closeTo(donorWidth - resizeStep, tolerance));
      expect(width(panel),
          closeTo(panelBefore + (panelFollows ? resizeStep : 0), tolerance));
      await invoke(decrease);
      expect(width(editor), closeTo(editorWidth, tolerance));
      expect(width(panel), closeTo(panelBefore, tolerance));
    }

    await invoke('workbench.action.positionPanelTop');
    await invoke('workbench.action.toggleMaximizedPanel');
    expect(region(editor), findsNothing);
    final horizontalPanelMaximum = width(panel);
    final sidebarBefore = width(sidebar);
    await invoke(increase);
    expect(region(editor), findsNothing);
    expect(
        width(panel), closeTo(horizontalPanelMaximum + resizeStep, tolerance));
    expect(width(sidebar), closeTo(sidebarBefore - resizeStep, tolerance));
    await invoke(decrease);
    expect(width(panel), closeTo(horizontalPanelMaximum, tolerance));
    await invoke('workbench.action.toggleMaximizedPanel');

    await invoke(toggleSecondary);
    await invoke('workbench.action.splitEditorDown');
    final editorBefore = width(editor);
    await invoke(increase);
    expect(width(editor), closeTo(editorBefore + resizeStep, tolerance));
    expect(width('editor-2'), closeTo(editorBefore + resizeStep, tolerance));
    await invoke(decrease);
    expect(width(editor), closeTo(editorBefore, tolerance));
    await invoke('workbench.action.splitEditorRight');
    final outerBefore = bounds(editor);
    final initialGroup = width('editor-3');
    final initialPeer = width('editor-2');
    await invoke(increase);
    expect(width('editor-3'), closeTo(initialGroup + resizeStep, tolerance));
    expect(width('editor-2'), closeTo(initialPeer - resizeStep, tolerance));
    expect(bounds(editor), outerBefore);
    await invoke(decrease);
    expect(width('editor-3'), closeTo(initialGroup, tolerance));

    await invoke('workbench.action.splitEditorRight');
    final lastWidth = width('editor-4');
    await invoke(increase);
    expect(width('editor-4'), closeTo(lastWidth + resizeStep, tolerance));
    await invoke(decrease);
    expect(width('editor-4'), closeTo(lastWidth, tolerance));

    await invoke('workbench.action.toggleMaximizeEditorGroup');
    expect(region('editor-2'), findsNothing);
    await invoke(increase);
    expect(width('editor-2'), closeTo(editorGroupMinimumWidth, tolerance));
    expect(width('editor-3'), closeTo(editorGroupMinimumWidth, tolerance));
    final groupWidthBeforeRestart = width('editor-4');

    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount();
    expect(width('editor-4'), closeTo(groupWidthBeforeRestart, tolerance));
    expect(sample.readAsBytesSync(), orderedEquals(original));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
