import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/material_tooltip.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  late Directory temp;
  late SessionStore session;
  Finder keyed(String key) => find.byKey(ValueKey(key));

  Future<void> mount(WidgetTester tester, {String? folder}) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: folder,
      sessionStore: session,
      layoutStore: LayoutStore(path: '${temp.path}/layout.json'),
      keybindingsStore: KeybindingsStore(path: '${temp.path}/keybindings.json'),
      recentHistoryPath: '${temp.path}/recent.json',
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 550));
  }

  void prepare(WidgetTester tester) {
    temp = Directory.systemTemp.createTempSync('alula-explorer-panes-');
    session = SessionStore(path: '${temp.path}/session.json');
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await unmount(tester);
      await temp.delete(recursive: true);
    });
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(keyed(key));
    await tester.pumpAndSettle();
  }

  testWidgets('More Actions toggles Open Editors across fresh app mounts',
      (tester) async {
    prepare(tester);
    await mount(tester);
    final section = keyed('open-editors-section');
    final toggle = keyed('explorer-toggle-open-editors');
    expect(section, findsNothing);
    for (final visible in [true, false]) {
      await tap(tester, 'explorer-more-actions');
      expect(tester.widget<CheckedPopupMenuItem<String>>(toggle).checked,
          !visible);
      await tap(tester, 'explorer-toggle-open-editors');
      expect(toggle, findsNothing);
      final expected = visible ? findsOneWidget : findsNothing;
      expect(section, expected);
      await tester.pump(const Duration(milliseconds: 700));
      expect(session.tryLoad()?['openEditorsVisible'], visible);
      await unmount(tester);
      await mount(tester);
      expect(section, expected);
    }
  });

  for (final collapsed in [true, false]) {
    testWidgets('Legacy Open Editors restores collapsed=$collapsed',
        (tester) async {
      prepare(tester);
      expect(
          session.save({
            'v': 1,
            'openEditorsCollapsed': collapsed,
            'groups': [
              {'region': 'editor', 'docs': []},
            ],
          }),
          isTrue);
      await mount(tester);
      expect(keyed('open-editors-header'), findsOneWidget);
      expect(keyed('open-editors-list-focus'),
          collapsed ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('Ctrl+K E reveals and focuses a hidden or collapsed Open Editors',
      (tester) async {
    prepare(tester);
    await mount(tester);
    final list = keyed('open-editors-list-focus');
    expect(keyed('open-editors-header'), findsNothing);
    for (final collapse in [false, true]) {
      if (collapse) await tap(tester, 'open-editors-header');
      expect(list, findsNothing);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      await tester.pumpAndSettle();
      expect(tester.widget<Focus>(list).focusNode!.hasFocus, isTrue);
      await tester.pump(const Duration(milliseconds: 700));
      final saved = session.tryLoad();
      expect(saved?['openEditorsVisible'], isTrue);
      expect(saved?['openEditorsCollapsed'], isFalse);
    }
  });

  testWidgets('Folder collapse and inline Outline keep a single Outline view',
      (tester) async {
    prepare(tester);
    final workspace = Directory('${temp.path}/folder')..createSync();
    File('${workspace.path}/sample.txt').writeAsStringSync('sample');
    await mount(tester, folder: workspace.path);
    final tree = keyed('explorer-tree-focus');
    final inline = keyed('explorer-outline-header');
    final outline = keyed('outline-view');
    expect(tree, findsOneWidget);
    expect(inline, findsOneWidget);
    expect(outline, findsNothing);

    for (final collapsed in [true, false]) {
      final heading = tester.getRect(keyed('explorer-folder-heading'));
      await tester.tapAt(Offset(heading.left + 16, heading.center.dy));
      await tester.pumpAndSettle();
      expect(tree, collapsed ? findsNothing : findsOneWidget);
      expect(inline, findsOneWidget);
    }

    await tap(tester, 'explorer-outline-header');
    expect(outline, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    expect(session.tryLoad()?['explorerOutlineExpanded'], isTrue);
    await tap(tester, 'activity-bar-item-menu-anchor-outline');
    expect(inline, findsNothing);
    expect(outline, findsOneWidget);
    await tap(tester, 'activity-bar-item-menu-anchor-explorer');
    expect(inline, findsOneWidget);
    expect(outline, findsOneWidget);
    await tap(tester, 'explorer-outline-header');
    expect(outline, findsNothing);
    expect(tree, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Folder actions follow keyboard focus and the header setting',
      (tester) async {
    prepare(tester);
    final workspace = Directory('${temp.path}/folder')..createSync();
    await mount(tester, folder: workspace.path);
    final action = find.byMaterialTooltip('新建文件');
    expect(action.hitTestable(), findsNothing);
    final icon = find.descendant(of: action, matching: find.byType(Icon));
    final focus = Focus.of(tester.element(icon.first));
    focus.requestFocus();
    await tester.pumpAndSettle();
    expect(focus.hasPrimaryFocus, isTrue);
    expect(action.hitTestable(), findsOneWidget);
    focus.unfocus();
    await tester.pumpAndSettle();
    expect(action.hitTestable(), findsNothing);
    await unmount(tester);
    File('${temp.path}/settings.json').writeAsStringSync(
      '{"workbench.view.alwaysShowHeaderActions":true}',
    );
    await mount(tester, folder: workspace.path);
    expect(action.hitTestable(), findsOneWidget);
  });

  testWidgets('Grouped views share one Outline even with a saved expansion',
      (tester) async {
    prepare(tester);
    final layout = WorkbenchLayout();
    for (final view in ['explorer', 'outline']) {
      layout.moveSidebarView(view, panelSidebarViewLocation);
      layout
          .moveSidebarView(view, primarySidebarViewLocation, sidebarPlacement: (
        container: 'search',
        before: view == 'explorer',
      ));
    }
    layout.selectSidebarView('search');
    LayoutStore(path: '${temp.path}/layout.json').save(layout.root);
    layout.dispose();
    session.save({'explorerOutlineExpanded': true});
    await mount(tester);
    expect(keyed('explorer-header'), findsOneWidget);
    expect(keyed('explorer-outline-header'), findsNothing);
    expect(keyed('outline-view'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A compact window keeps expanded views usable at 125% scale',
      (tester) async {
    prepare(tester);
    tester.view.physicalSize = const Size(850, 750);
    tester.view.devicePixelRatio = 1.25;
    final workspace = Directory('${temp.path}/folder')..createSync();
    session.save({'openEditorsVisible': true});
    await mount(tester, folder: workspace.path);
    final heading = keyed('explorer-folder-heading');
    final action = find.byMaterialTooltip('新建文件');
    expect(action, findsOneWidget);
    expect(action.hitTestable(), findsNothing);
    await tester.tapAt(tester.getCenter(action));
    await tester.pumpAndSettle();
    expect(keyed('explorer-tree-focus'), findsNothing);
    await tap(tester, 'explorer-outline-header');
    final outline = keyed('outline-view');
    final full = tester.getSize(outline).height;
    await tester.tapAt(tester.getTopLeft(heading) + const Offset(15, 14));
    await tester.pumpAndSettle();
    expect(tester.getSize(outline).height, lessThan(full));
    await tester.ensureVisible(keyed('timeline-section'));
    await tester.tap(find.text('时间线'));
    await tester.pumpAndSettle();
    expect(keyed('timeline-refresh'), findsOneWidget);
    expect(tester.getSize(outline).height, greaterThan(64));
    expect(tester.takeException(), isNull);
  });
}
