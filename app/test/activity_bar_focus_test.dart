import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/activity_bar.dart';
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
      'P05.413 focuses the current Activity Bar view in its available placement',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp = Directory.systemTemp.createTempSync('alula-activity-focus-');
    addTearDown(() => temp.deleteSync(recursive: true));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: LayoutStore(path: '${temp.path}/layout.json'),
        sessionStore: SessionStore(path: '${temp.path}/session.json'),
        keybindingsStore:
            KeybindingsStore(path: '${temp.path}/keybindings.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    final activity = find.byType(ActivityBar);
    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    final palette = find.byKey(const ValueKey('quick-input'));
    const focusId = 'workbench.action.focusActivityBar';
    const locationId = 'workbench.action.activityBarLocation.';
    const toggleSidebar = 'view.toggleSidebar';
    const toggleZen = 'workbench.action.toggleZenMode';

    FocusNode editorFocus() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .focusNode!;
    Future<void> focusEditor() async {
      editorFocus().requestFocus();
      await tester.pump();
      expect(editorFocus().hasFocus, isTrue);
    }

    Future<void> invoke(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> acceptFocusFromPalette() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      expect(palette, findsOneWidget);
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '将焦点移到活动栏',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qi-查看: 将焦点移到活动栏')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    void expectFocus(String view, Axis axis, {bool sideBarVisible = true}) {
      final bar = tester.widget<ActivityBar>(activity);
      expect(bar.activeView, view);
      expect(bar.axis, axis);
      expect(
          FocusManager.instance.primaryFocus?.debugLabel, 'Activity Bar $view');
      expect(sidebar, sideBarVisible ? findsOneWidget : findsNothing);
    }

    await focusEditor();
    expect(commands.byId(focusId), isNotNull);
    await acceptFocusFromPalette();
    expectFocus('explorer', Axis.vertical);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
        FocusManager.instance.primaryFocus?.debugLabel, 'Activity Bar search');
    expect(tester.widget<ActivityBar>(activity).activeView, 'explorer');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await acceptFocusFromPalette();
    expectFocus('search', Axis.vertical);

    for (final placement in ['default', 'top', 'bottom']) {
      final axis = placement == 'default' ? Axis.vertical : Axis.horizontal;
      await invoke('$locationId$placement');
      final beforeHide = tester.getRect(activity);
      await invoke('${locationId}hide');
      expect(activity, findsNothing);
      await acceptFocusFromPalette();
      expectFocus('search', axis);
      expect(tester.getRect(activity), beforeHide);
    }

    await invoke(toggleSidebar);
    await focusEditor();
    await acceptFocusFromPalette();
    expect(sidebar, findsNothing);
    expect(editorFocus().hasFocus, isTrue);
    await invoke('${locationId}default');
    await invoke(focusId);
    expectFocus('search', Axis.vertical, sideBarVisible: false);
    await invoke(toggleSidebar);

    for (final placement in ['top', 'bottom', 'default', 'hide']) {
      await invoke('$locationId$placement');
      await invoke(toggleZen);
      expect(activity, findsNothing);
      expect(sidebar, findsNothing);
      await focusEditor();
      await acceptFocusFromPalette();
      final horizontal = placement == 'top' || placement == 'bottom';
      if (horizontal) {
        expect(activity, findsNothing);
        expect(sidebar, findsNothing);
        expect(editorFocus().hasFocus, isTrue);
      } else {
        expectFocus('search', Axis.vertical, sideBarVisible: false);
      }
      await invoke(toggleZen);
      expect(sidebar, findsOneWidget);
      expect(tester.widget<ActivityBar>(activity).axis,
          horizontal ? Axis.horizontal : Axis.vertical);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
