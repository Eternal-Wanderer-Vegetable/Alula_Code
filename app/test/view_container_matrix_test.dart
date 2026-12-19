import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/secondary_sidebar_layout.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';

const primary = primarySidebarViewLocation;
const secondary = secondarySidebarViewLocation;
const panel = panelSidebarViewLocation;
const query = 'container query 😀';

Finder keyed(String id) => find.byKey(ValueKey(id));

Future<TestGesture> dragTo(
  WidgetTester tester,
  Finder source,
  Offset target,
) async {
  final gesture = await tester.startGesture(
    tester.getCenter(source),
    kind: PointerDeviceKind.mouse,
  );
  await gesture.moveBy(const Offset(20, 0));
  await gesture.moveTo(target);
  await tester.pump();
  return gesture;
}

void main() {
  late Directory temp;
  late LayoutStore layoutStore;
  late SessionStore sessionStore;

  final input = keyed('search-input');
  const regions = {
    primary: 'sidebar',
    secondary: secondarySidebarRegion,
    panel: 'panel',
  };

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('alula-view-matrix');
    layoutStore = LayoutStore(path: '${temp.path}/layout.json');
    sessionStore = SessionStore(path: '${temp.path}/session.json');
  });

  tearDown(() async => temp.delete(recursive: true));

  void save(WorkbenchLayout layout) {
    for (final region in regions.values) {
      layout.showRegion(region);
    }
    layoutStore.save(layout.root);
    layout.dispose();
  }

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      AlulaApp(layoutStore: layoutStore, sessionStore: sessionStore),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  void largeWindow(WidgetTester tester) {
    tester.view.physicalSize = const Size(1450, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(keyed('qi-$label'));
    await tester.pumpAndSettle();
  }

  Future<void> command(WidgetTester tester, String label) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: keyed('quick-input'),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, label);
    await tester.pumpAndSettle();
    await choose(tester, '查看: $label');
  }

  for (final (view, source, target) in [
    for (final view in activityBarViewOrder)
      for (final source in regions.keys)
        for (final target in regions.keys)
          if (source != target) (view, source, target),
  ]) {
    testWidgets(
        '$view entry $source → $target keeps state after cancel and restart',
        (tester) async {
      largeWindow(tester);
      final layout = WorkbenchLayout();
      if (source != primary) layout.moveSidebarView(view, source);
      if (source == primary) layout.selectSidebarView(view);
      save(layout);
      await mount(tester);

      final launcher = switch (source) {
        primary => keyed('activity-bar-item-menu-anchor-$view'),
        secondary => keyed('secondary-sidebar-entry-$view'),
        _ => keyed('panel-builtin-view-$view'),
      };
      if (source == panel) {
        await tester.tap(launcher);
        await tester.pumpAndSettle();
      }
      if (view == 'search') await tester.enterText(input, query);
      await tester.pump(const Duration(milliseconds: 650));
      final before = layoutStore.tryLoad()!.toJson();
      final activityAnchor = view == 'explorer' ? 'outline' : 'explorer';
      final destination = switch (target) {
        primary => keyed('activity-bar-item-menu-anchor-$activityAnchor'),
        secondary => keyed('grouped-panel-view-entry-drop-$secondary'),
        _ => keyed('panel-view-title-drop'),
      };
      final point = tester.getCenter(destination);
      final cancelled = await dragTo(tester, launcher, point);
      await cancelled.cancel();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 650));
      expect(layoutStore.tryLoad()!.toJson(), before);

      final accepted = await dragTo(tester, launcher, point);
      await accepted.up();
      await tester.pumpAndSettle();

      void expectSelection() {
        final region = regions[target];
        final owner = keyed('wb-region-$region');
        expect(
            find.descendant(
                of: owner, matching: keyed('builtin-view-focus-$view')),
            findsOneWidget);
        if (view == 'search') {
          final search = find.descendant(of: owner, matching: input);
          expect(tester.widget<TextField>(search).controller!.text, query);
        }
      }

      expectSelection();
      await tester.pump(const Duration(milliseconds: 650));
      expect(layoutStore.tryLoad()!.sidebarViewLocations![view], target);

      await unmount(tester);
      await mount(tester);
      expectSelection();
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  for (final location in [secondary, panel]) {
    testWidgets(
      '$location titles reorder without changing the selected entry',
      (tester) async {
        largeWindow(tester);
        final layout = WorkbenchLayout()
          ..moveSidebarView('search', location)
          ..moveSidebarView('outline', location);
        if (location == secondary) layout.selectSidebarView('search');
        save(layout);
        await mount(tester);

        Finder entry(String view) => location == secondary
            ? keyed('secondary-sidebar-entry-$view')
            : keyed('panel-builtin-view-$view');
        await tester.tap(entry('search'));
        await tester.pumpAndSettle();
        final anchor = tester.getRect(entry('search'));
        final gesture = await dragTo(
          tester,
          entry('outline'),
          anchor.centerLeft + const Offset(5, 0),
        );
        await gesture.up();
        await tester.pumpAndSettle();

        void expectOrder() {
          expect(
            tester.getCenter(entry('outline')).dx,
            lessThan(tester.getCenter(entry('search')).dx),
          );
          expect(input, findsOneWidget);
        }

        expectOrder();
        await tester.pump(const Duration(milliseconds: 650));
        await unmount(tester);
        await mount(tester);
        expectOrder();
        await unmount(tester);
      },
    );
  }

  testWidgets(
    'dropping a container on an independent panel body preserves the group',
    (tester) async {
      largeWindow(tester);
      const weights = {'search': 0.75, 'explorer': 1.0, 'outline': 1.25};
      final layout = WorkbenchLayout()
        ..moveSidebarView(
          'search',
          primary,
          sidebarPlacement: (container: 'explorer', before: true),
        )
        ..moveSidebarView(
          'outline',
          primary,
          sidebarPlacement: (container: 'explorer', before: false),
        )
        ..setSidebarGroupPaneWeights('explorer', weights)
        ..setSidebarGroupPaneCollapsed('outline', true)
        ..moveSidebarView('git', panel);
      save(layout);
      await mount(tester);
      await tester.enterText(input, query);
      await tester.tap(keyed('panel-builtin-view-git'));
      await tester.pumpAndSettle();
      final target = keyed('panel-sidebar-body-drop-after');
      final gesture = await dragTo(
        tester,
        find.byMaterialTooltip('资源管理器'),
        tester.getCenter(target),
      );
      expect(keyed('panel-sidebar-body-highlight-after'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 650));

      final saved = WorkbenchLayout(root: layoutStore.tryLoad()!);
      addTearDown(saved.dispose);
      expect(saved.standalonePanelViews, ['git']);
      expect(saved.groupedSidebarViews('git', before: false), [
        'search',
        'explorer',
        'outline',
      ]);
      expect(saved.root.sidebarGroupPaneWeights, weights);
      expect(saved.root.sidebarGroupCollapsedPanes, {'outline'});
      expect(sessionStore.tryLoad()!['activePanelHostedView'], 'git');

      await unmount(tester);
      await mount(tester);
      expect(tester.widget<TextField>(input).controller!.text, query);
      expect(keyed('sidebar-group-header-panel-outline'), findsOneWidget);
      expect(keyed('builtin-view-focus-outline'), findsNothing);
      await unmount(tester);
    },
  );

  testWidgets('move to an existing panel tab, restore it, detach and reset', (
    tester,
  ) async {
    largeWindow(tester);
    final layout = WorkbenchLayout()
      ..moveSidebarView(
        'search',
        panel,
        panelPlacement: (tab: PanelViewTab.diagnostics, before: false),
      );
    save(layout);
    await mount(tester);
    await tester.enterText(input, query);

    Future<void> moveSearch(String destination) async {
      await command(tester, '移动视图…');
      await choose(tester, '搜索');
      await choose(tester, destination);
    }

    await moveSearch('Git Diff');
    final grouped = keyed('panel-view-group-title-search');
    expect(grouped, findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, query);
    await tester.pump(const Duration(milliseconds: 650));
    expect(
      layoutStore.tryLoad()!.panelViewPlacements['search']!.tab,
      PanelViewTab.gitDiff,
    );
    expect(sessionStore.tryLoad()!['activeStandardPanelTab'], 'gitDiff');

    await unmount(tester);
    await mount(tester);
    expect(grouped, findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, query);

    await moveSearch('新建面板入口');
    expect(grouped, findsNothing);
    expect(keyed('panel-builtin-view-search'), findsOneWidget);
    await command(tester, '重置视图位置');
    expect(keyed('panel-builtin-view-search'), findsNothing);
    await tester.tap(find.byMaterialTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, query);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
  testWidgets('moving only a group anchor leaves the other panes together',
      (tester) async {
    largeWindow(tester);
    const weights = {'search': 1.0, 'explorer': 0.75, 'outline': 1.25};
    final layout = WorkbenchLayout()
      ..moveSidebarView('explorer', primary,
          sidebarPlacement: (container: 'search', before: true))
      ..moveSidebarView('outline', primary,
          sidebarPlacement: (container: 'search', before: false))
      ..setSidebarGroupPaneWeights('search', weights)
      ..setSidebarGroupPaneCollapsed('outline', true);
    save(layout);
    await mount(tester);
    await tester.enterText(input, query);

    await command(tester, '移动视图…');
    await choose(tester, '搜索');
    await choose(tester, '主侧栏');
    expect(keyed('activity-bar-item-menu-anchor-search'), findsOneWidget);
    expect(keyed('activity-bar-item-menu-anchor-explorer'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, query);
    await tester.pump(const Duration(milliseconds: 650));
    final saved = layoutStore.tryLoad()!;
    expect(saved.primarySidebarView, 'search');
    expect(saved.sidebarViewPlacements,
        {'outline': (container: 'explorer', before: false)});
    expect(saved.sidebarGroupPaneWeights, {'explorer': 0.75, 'outline': 1.25});
    expect(saved.sidebarGroupCollapsedPanes, {'outline'});
    await unmount(tester);
  });

  test('whole container inserts its panes into a standard panel in one update',
      () {
    final layout = WorkbenchLayout()
      ..moveSidebarView('search', secondary)
      ..moveSidebarView('outline', secondary,
          sidebarPlacement: (container: 'search', before: true))
      ..setSidebarGroupPaneWeights('search', {'search': 0.8, 'outline': 1.2})
      ..setSidebarGroupPaneCollapsed('outline', true)
      ..moveSidebarView('git', panel,
          panelPlacement: (tab: PanelViewTab.diagnostics, before: true));
    addTearDown(layout.dispose);
    var changes = 0;
    layout.addListener(() => changes++);

    expect(
        layout.moveSidebarView('search', panel,
            moveSidebarGroup: true,
            panelPlacement: (tab: PanelViewTab.diagnostics, before: true),
            panelTarget: 'git'),
        isTrue);
    expect(changes, 1);

    final restored =
        WorkbenchLayout(root: WbSplit.fromJson(layout.root.toJson()));
    addTearDown(restored.dispose);
    expect(restored.groupedPanelViews(PanelViewTab.diagnostics, before: true),
        ['outline', 'search', 'git']);
    expect(restored.root.panelGroupPaneWeights[PanelViewTab.diagnostics],
        {'search': 0.8, 'outline': 1.2});
    expect(restored.root.panelGroupCollapsedPanes[PanelViewTab.diagnostics],
        {'outline'});
    expect(restored.root.sidebarViewPlacements, isEmpty);
  });
}
