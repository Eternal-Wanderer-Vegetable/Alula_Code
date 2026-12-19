// WorkbenchGrid 交互测试：分割条拖拽改变区域尺寸、min 钳制、折叠/恢复。
// 不依赖 FFI（builders 注入占位内容），对应 docs/09 W1-2。
import 'package:alula_app/workbench/activity_bar_position.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_grid.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/panel_maximize.dart';
import 'package:alula_app/workbench/panel_position.dart';
import 'package:alula_app/workbench/sidebar_position.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(WorkbenchLayout layout) => MaterialApp(
      home: Scaffold(
        body: WorkbenchGrid(layout: layout, builders: {
          for (final region in ['activity', 'sidebar', 'editor', 'panel'])
            region: (_) => ColoredBox(
                  key: ValueKey('probe-$region'),
                  color: Colors.blue,
                ),
        }),
      ),
    );

double _width(WidgetTester tester, String region) =>
    tester.getSize(find.byKey(ValueKey('probe-$region'))).width;

double _height(WidgetTester tester, String region) =>
    tester.getSize(find.byKey(ValueKey('probe-$region'))).height;

Future<void> _doubleTap(WidgetTester tester, Finder target) async {
  final position = tester.getCenter(target);
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tapAt(position);
  await tester.pump();
}

class _MountProbe extends StatefulWidget {
  const _MountProbe({required this.mounts});

  final List<int> mounts;

  @override
  State<_MountProbe> createState() => _MountProbeState();
}

class _MountProbeState extends State<_MountProbe> {
  @override
  void initState() {
    super.initState();
    widget.mounts.add(1);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  testWidgets('P05.414 水平活动栏随主侧栏折叠并保留位置偏好', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    layout.setRegionCollapsed('panel', true);
    layout.setRegionCollapsed('secondarySidebar', true);

    Finder region(String name) => find.byKey(ValueKey('wb-region-$name'));
    Rect rect(String name) => tester.getRect(region(name));

    await tester.pumpWidget(_host(layout));
    await tester.pump();

    for (final density in WorkbenchLayoutDensity.values) {
      layout.setLayoutDensity(density);
      for (final side in SideBarPosition.values) {
        layout.setSideBarPosition(side);
        for (final location in [
          ActivityBarLocation.side,
          ActivityBarLocation.top,
          ActivityBarLocation.bottom,
        ]) {
          layout.setActivityBarLocation(location);
          await tester.pump();
          final editor = rect('editor');
          final sidebar = rect('sidebar');
          final activity = rect('activity');

          layout.setRegionCollapsed('sidebar', true);
          await tester.pump();
          expect(region('sidebar'), findsNothing);
          expect(layout.activityBarLocation, location);
          expect(layout.isCollapsed('activity'), isFalse);
          if (location == ActivityBarLocation.side) {
            expect(rect('activity'), activity);
          } else {
            expect(region('activity'), findsNothing);
          }
          expect(rect('editor').width,
              greaterThanOrEqualTo(editor.width + sidebar.width - .01));

          layout.setRegionCollapsed('sidebar', false);
          await tester.pump();
          expect(rect('editor'), editor);
          expect(rect('sidebar'), sidebar);
          expect(rect('activity'), activity);
        }
      }
    }
    final hiddenGroup = WbSplit(
      axis: Axis.vertical,
      weight: .24,
      children: [
        WbLeaf(region: 'activity', fixedExtent: 44),
        WbLeaf(region: 'sidebar', collapsed: true, lastWeight: 1),
      ],
    );
    final columns = WbSplit(
      axis: Axis.horizontal,
      children: [
        hiddenGroup,
        WbLeaf(region: 'editor', weight: .52),
        WbLeaf(region: 'secondarySidebar', weight: .24),
      ],
    );
    expect(columns.extentsFor(1280).first, 0);
    final widthBeforeDrag = columns.extentsFor(1280)[1];
    columns.applyDrag(1, 40, 1280);
    expect(columns.extentsFor(1280)[1], greaterThan(widthBeforeDrag));
    expect(hiddenGroup.weight, .24);
    expect(columns.resetDivider(1, 1280), isTrue);
    expect(hiddenGroup.weight, .24);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('默认布局：活动栏固定宽，侧栏以启动视口初始化', (tester) async {
    final layout = WorkbenchLayout();
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    // 800 × 600 初始视口，活动栏 48，主侧栏为视口宽度的四分之一。
    expect(_width(tester, 'activity'), 48);
    expect(_width(tester, 'sidebar'), 200);
    expect(_width(tester, 'editor'), 548);
  });

  testWidgets('primary sidebar keeps its width through narrow, right, and restore',
      (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 760);
    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    await tester.pumpWidget(_host(layout));
    expect(_width(tester, 'sidebar'), 300);
    expect(layout.leafOf('sidebar')!.preferredWidth, 0,
        reason: 'measuring the default does not rewrite the saved preference');

    tester.view.physicalSize = const Size(680, 600);
    await tester.pump();
    expect(_width(tester, 'sidebar'), 300);
    expect(_width(tester, 'editor'), 328);

    expect(layout.setSideBarPosition(SideBarPosition.right), isTrue);
    await tester.pump();
    expect(_width(tester, 'sidebar'), 296);
    expect(_width(tester, 'activity'), 48);
    final editor = tester.getRect(find.byKey(const ValueKey('probe-editor')));
    final sidebar = tester.getRect(find.byKey(const ValueKey('probe-sidebar')));
    final sash =
        find.byKey(const ValueKey('wb-div-panel-alignment-column-sidebar'));
    expect(sidebar.left, 336);
    expect(sidebar.left - editor.right, 4);
    expect(tester.getSize(sash).width, 4);
    expect(tester.getCenter(sash).dx, editor.right);
    await tester.drag(
      sash,
      const Offset(-20, 0),
    );
    await tester.pump();
    expect(_width(tester, 'sidebar'), 316);

    final restored = WorkbenchLayout(
      root: WbNode.fromJson(layout.root.toJson()) as WbSplit,
    );
    addTearDown(restored.dispose);
    await tester.pumpWidget(_host(restored));
    expect(_width(tester, 'sidebar'), 316);
    expect(restored.leafOf('sidebar')!.preferredWidth, 320);
  });

  testWidgets('legacy saved sidebar weight still follows the viewport',
      (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    final legacy = defaultLayout()..leafOf('sidebar')!.preferredWidth = null;
    final layout = WorkbenchLayout(
      root: WbNode.fromJson(legacy.toJson()) as WbSplit,
    );
    addTearDown(layout.dispose);
    await tester.pumpWidget(_host(layout));
    expect(_width(tester, 'sidebar'), closeTo(748 * .24, .01));

    tester.view.physicalSize = const Size(1000, 600);
    await tester.pump();
    expect(_width(tester, 'sidebar'), closeTo(948 * .24, .01));
    expect(layout.leafOf('sidebar')!.preferredWidth, isNull);
  });

  testWidgets('P05.407 紧凑分隔缝收拢并保留分隔条命中和方向', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    final main = layout.root.parentSplitOf('editor')!;
    final editorIndex = main.children.indexWhere(
      (node) => node.leafOf('editor') != null,
    );
    main.children.insert(
      editorIndex + 1,
      WbLeaf(region: 'editor-2', weight: 0.5, minExtent: 150),
    );
    layout.setRegionCollapsed('secondarySidebar', false);
    layout.setRegionCollapsed('panel', false);

    Finder region(String name) => find.byKey(ValueKey('wb-region-$name'));
    Rect rect(String name) => tester.getRect(region(name));

    void expectGaps(double gap) {
      final sidebar = rect('sidebar');
      final editor = rect('editor');
      final peer = rect('editor-2');
      final auxiliary = rect('secondarySidebar');
      final panel = rect('panel');
      expect(editor.left - sidebar.right, closeTo(gap, .01));
      expect(auxiliary.left - peer.right, closeTo(gap, .01));
      expect(panel.top - editor.bottom, closeTo(gap, .01));
      expect(peer.left - editor.right, closeTo(kDividerThickness, .01));
    }

    await tester.pumpWidget(_host(layout));
    await tester.pump();
    expectGaps(kDividerThickness);
    layout.setLayoutDensity(WorkbenchLayoutDensity.compact);
    await tester.pump();
    expectGaps(0);

    final sidebar = rect('sidebar');
    final editor = rect('editor');
    await tester.dragFrom(
      Offset(sidebar.right + 1, editor.top + 80),
      const Offset(52, 0),
    );
    await tester.pump();
    expect(rect('sidebar').width, greaterThan(sidebar.width + 24));
    expectGaps(0);

    final panel = rect('panel');
    await tester.dragFrom(
      Offset(panel.center.dx, panel.top + 1),
      const Offset(0, -52),
    );
    await tester.pump();
    expect(rect('panel').height, greaterThan(panel.height + 24));
    expectGaps(0);

    final sidebarSash = find.byKey(
      const ValueKey('wb-div-sidebar-panel-alignment-column'),
    );
    expect(tester.getSize(sidebarSash).width, kDividerThickness);
    await _doubleTap(tester, sidebarSash);
    expect(rect('sidebar').width, closeTo(300, 1));
    expectGaps(0);

    expect(layout.toggleEditorGroupMaximization('editor'), true);
    await tester.pump();
    expect(region('editor-2'), findsNothing);
    expect(rect('editor').left - rect('sidebar').right, closeTo(0, .01));
    expect(rect('panel').top - rect('editor').bottom, closeTo(0, .01));
    layout.restoreEditorGroups();
    await tester.pump();
    expectGaps(0);

    layout.setLayoutDensity(WorkbenchLayoutDensity.standard);
    await tester.pump();
    expectGaps(kDividerThickness);
    final restoredPanel = rect('panel');
    await tester.dragFrom(
      Offset(restoredPanel.center.dx, restoredPanel.top - 2),
      const Offset(0, -40),
    );
    await tester.pump();
    expect(rect('panel').height, greaterThan(restoredPanel.height + 18));
    expectGaps(kDividerThickness);
  });

  testWidgets('拖拽分割条：侧栏变宽、编辑器等量变窄', (tester) async {
    final layout = WorkbenchLayout();
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    final before = _width(tester, 'sidebar');
    await tester.drag(
      find.byKey(
        const ValueKey('wb-div-sidebar-panel-alignment-column'),
      ),
      const Offset(60, 0),
    );
    await tester.pump();

    final after = _width(tester, 'sidebar');
    expect(after, closeTo(before + 60, 1.5));
    expect(_width(tester, 'editor'), closeTo(748 - after, 1.5),
        reason: '编辑器应等量收窄（其余兄弟像素不变）');
  });

  testWidgets('双击侧栏分割条：复位并保存目标宽度', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    final divider = find.byKey(
      const ValueKey('wb-div-sidebar-panel-alignment-column'),
    );
    final beforeSecondary = layout.root.leafOf('secondarySidebar')!.weight;
    expect(_width(tester, 'sidebar'), isNot(closeTo(300, 1)));
    expect(layout.resetDivider(layout.root, 0, 1000), isFalse,
        reason: 'an invalid direct model index is a safe no-op');

    await _doubleTap(tester, divider);

    expect(_width(tester, 'sidebar'), closeTo(300, 1.5));
    expect(_width(tester, 'activity'), 48,
        reason: 'the fixed Activity Bar stays unchanged');
    expect(layout.root.leafOf('secondarySidebar')!.collapsed, isTrue);
    expect(layout.root.leafOf('secondarySidebar')!.weight, beforeSecondary,
        reason: 'a collapsed sibling keeps its remembered proportion');

    final restored = WorkbenchLayout(
      root: WbNode.fromJson(layout.root.toJson()) as WbSplit,
    );
    expect(restored.leafOf('sidebar')!.preferredWidth, 300);

    tester.view.physicalSize = const Size(1000, 600);
    await tester.pump();
    expect(_width(tester, 'sidebar'), 300,
        reason: 'the reset width survives a viewport resize');
    expect(_width(tester, 'activity'), 48);
    restored.dispose();
  });

  testWidgets('min 钳制：侧栏不会被拖到低于最小宽度', (tester) async {
    final layout = WorkbenchLayout();
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    await tester.drag(
      find.byKey(
        const ValueKey('wb-div-sidebar-panel-alignment-column'),
      ),
      Offset(170 - _width(tester, 'sidebar') - 30, 0),
    );
    await tester.pump();

    expect(_width(tester, 'sidebar'), closeTo(170, 1.5),
        reason: 'sidebar minExtent=170');
    expect(_width(tester, 'editor'), closeTo(748 - 170, 1.5));
  });

  testWidgets('面板折叠/恢复：高度出现且可拖拽', (tester) async {
    // 默认布局各 min 之和 654px > 600px 默认测试窗口，会触发「无合法区间」
    // 保护；面板拖拽用例用 1200×900 窗口。
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final layout = WorkbenchLayout();
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    expect(find.byKey(const ValueKey('probe-panel')), findsNothing,
        reason: '面板默认折叠');

    expect(layout.toggleRegion('panel'), isFalse);
    await tester.pump();
    expect(find.byKey(const ValueKey('probe-panel')), findsOneWidget);
    // 主列弹性池 = 900 - 4（panel 上方分割条）
    expect(_height(tester, 'panel'), closeTo((900 - 4) * 0.3, 1.5));
    expect(_height(tester, 'activity'), 900,
        reason: 'Center alignment keeps Activity Bar full height');

    // 从编辑区向上拖分隔条，底部面板增高。
    final divFinder = find.byKey(
      const ValueKey('wb-div-panel-alignment-editor-row-panel'),
    );
    await tester.drag(divFinder, const Offset(0, -60));
    await tester.pump();
    expect(_height(tester, 'panel'), closeTo((900 - 4) * 0.3 + 60, 2.0));

    await tester.drag(divFinder,
        Offset(0, _height(tester, 'panel') - panelMinimumHeight + 20));
    await tester.pump();
    expect(_height(tester, 'panel'), closeTo(panelMinimumHeight, 1.5),
        reason: 'Top/Bottom sash drag must respect the Panel minimum height');

    expect(layout.toggleRegion('panel'), isTrue);
    await tester.pump();
    expect(find.byKey(const ValueKey('probe-panel')), findsNothing);
  });

  for (final position in PanelPosition.values) {
    for (final density in WorkbenchLayoutDensity.values) {
      testWidgets('Panel $position snap and restart with $density',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1400, 900);
        addTearDown(tester.view.reset);
        final layout = WorkbenchLayout()
          ..setPanelPosition(position)
          ..setLayoutDensity(density)
          ..showRegion('panel');
        addTearDown(layout.dispose);
        await tester.pumpWidget(_host(layout));
        await tester.pump();

        final horizontal =
            position == PanelPosition.left || position == PanelPosition.right;
        final leading =
            position == PanelPosition.left || position == PanelPosition.top;
        final labels = switch (position) {
          PanelPosition.left => 'panel-main-row',
          PanelPosition.right => 'main-row-panel',
          PanelPosition.top => 'panel-panel-alignment-editor-row',
          PanelPosition.bottom => 'panel-alignment-editor-row-panel',
        };
        final sash = find.byKey(ValueKey('wb-div-$labels'));
        final edge = find.byKey(ValueKey('wb-edge-$labels'));
        Offset delta(double grow) {
          final signed = leading ? grow : -grow;
          return horizontal ? Offset(signed, 0) : Offset(0, signed);
        }

        double extent() =>
            horizontal ? _width(tester, 'panel') : _height(tester, 'panel');

        await _doubleTap(tester, sash);
        final minimum = horizontal ? panelMinimumWidth : panelMinimumHeight;
        expect(extent(), closeTo(horizontal ? 300 : 360, 1));
        await tester.drag(sash, delta(70));
        await tester.pump();
        final remembered = extent();
        final weight = layout.leafOf('panel')!.weight;

        await tester.drag(sash, delta(minimum / 3 - remembered));
        await tester.pump();
        expect(layout.isCollapsed('panel'), isTrue);
        expect(layout.leafOf('panel')!.lastWeight, closeTo(weight, 1e-9));
        expect(sash, findsNothing);
        expect(edge, findsOneWidget);

        final restored = WorkbenchLayout(
          root: WbNode.fromJson(layout.root.toJson()) as WbSplit,
        );
        addTearDown(restored.dispose);
        tester.view.devicePixelRatio = 1.25;
        tester.view.physicalSize = const Size(1125, 750); // 900 × 600 logical.
        await tester.pumpWidget(_host(restored));
        await tester.pump();
        expect(restored.isCollapsed('panel'), isTrue);
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(1750, 1125);
        await tester.pump();
        await tester.drag(edge, delta(minimum / 2 + 20));
        await tester.pump();
        expect(restored.isCollapsed('panel'), isFalse);
        expect(extent(), closeTo(remembered, 1));
      });
    }
  }

  testWidgets('侧停 Panel resize 时保持 300px 最小宽度并恢复原权重', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    expect(layout.setPanelPosition(PanelPosition.left), isTrue);
    expect(layout.toggleRegion('panel'), isFalse);
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    expect(_width(tester, 'panel'), closeTo((1200 - 4) * 0.3, 1.5));
    final panel = layout.root.leafOf('panel')!;
    expect(panel.weight, 0.3);

    tester.view.physicalSize = const Size(900, 900);
    await tester.pump();
    expect(_width(tester, 'panel'), closeTo(300, 1.5));
    expect(panel.weight, 0.3,
        reason: 'viewport clamping must not persist as a sash drag');

    tester.view.physicalSize = const Size(1200, 900);
    await tester.pump();
    expect(_width(tester, 'panel'), closeTo((1200 - 4) * 0.3, 1.5));
  });

  testWidgets('极窄视口下 sash 占位缩到可用空间且没有负尺寸或溢出', (tester) async {
    tester.view.physicalSize = const Size(2, 2);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(_width(tester, 'activity'), greaterThanOrEqualTo(0));
    expect(_width(tester, 'sidebar'), greaterThanOrEqualTo(0));
    expect(_width(tester, 'editor'), greaterThanOrEqualTo(0));
  });

  testWidgets('侧栏折叠/恢复（活动栏按钮路径）', (tester) async {
    final layout = WorkbenchLayout();
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    expect(layout.toggleRegion('sidebar'), isTrue);
    await tester.pump();
    expect(find.byKey(const ValueKey('probe-sidebar')), findsNothing);
    expect(_width(tester, 'editor'), closeTo(752, 1.5),
        reason: '侧栏折叠后分割条一并消失，编辑器占满 800-48');

    expect(layout.toggleRegion('sidebar'), isFalse);
    await tester.pump();
    expect(_width(tester, 'sidebar'), 200,
        reason: '恢复时应还原折叠前宽度');
  });

  testWidgets('resizing the editor beside a hidden sidebar preserves its share',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
    final layout = WorkbenchLayout()..showRegion('secondarySidebar');
    addTearDown(layout.dispose);
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    double secondaryWidth() => tester
        .getSize(find.byKey(const ValueKey('wb-region-secondarySidebar')))
        .width;
    final original = secondaryWidth();
    layout.setRegionCollapsed('secondarySidebar', true);
    await tester.pump();
    final sash =
        find.byKey(const ValueKey('wb-div-sidebar-panel-alignment-column'));
    await tester.drag(sash, const Offset(50, 0));
    await tester.pump();
    await _doubleTap(tester, sash);
    layout.showRegion('secondarySidebar');
    await tester.pump();
    expect(secondaryWidth(), closeTo(original, 1));
  });

  for (final region in ['sidebar', 'secondarySidebar']) {
    testWidgets('$region snaps at the outer limit and restores its width',
        (tester) async {
      tester.view.devicePixelRatio = 1.5;
      tester.view.physicalSize = const Size(2100, 1350);
      addTearDown(tester.view.reset);
      final layout = WorkbenchLayout()..showRegion('secondarySidebar');
      addTearDown(layout.dispose);
      await tester.pumpWidget(_host(layout));
      await tester.pump();
      final primary = region == 'sidebar';
      final labels = primary
          ? 'sidebar-panel-alignment-column'
          : 'panel-alignment-column-secondarySidebar';
      final sash = find.byKey(ValueKey('wb-div-$labels'));
      final edge = find.byKey(ValueKey('wb-edge-$labels'));
      final regionFinder = find.byKey(ValueKey('wb-region-$region'));
      final before = tester.getSize(regionFinder).width;
      final offset = Offset((primary ? -1 : 1) * (before - 40), 0);

      final pointer = await tester.startGesture(tester.getCenter(sash));
      await pointer.moveBy(offset);
      await tester.pump();
      expect(tester.getSize(regionFinder).width, closeTo(170, 1));
      await pointer.cancel();
      await tester.pump();
      expect(tester.getSize(regionFinder).width, closeTo(before, 1));

      await tester.drag(sash, offset);
      await tester.pump();
      expect(layout.isCollapsed(region), isTrue);
      await tester.drag(edge, Offset(primary ? 110 : -110, 0));
      await tester.pump();
      expect(layout.isCollapsed(region), isFalse);
      expect(tester.getSize(regionFinder).width, closeTo(before, 1));
    });
  }

  testWidgets('固定活动栏可隐藏为零宽并恢复原固定尺寸', (tester) async {
    final layout = WorkbenchLayout();
    var changes = 0;
    layout.addListener(() => changes++);
    await tester.pumpWidget(_host(layout));
    await tester.pump();

    expect(_width(tester, 'activity'), 48);
    expect(layout.setRegionCollapsed('activity', true), isTrue);
    await tester.pump();
    expect(find.byKey(const ValueKey('probe-activity')), findsNothing);
    expect((layout.root.children.first as WbSplit).extentsFor(800).first, 0);
    expect(changes, 1);

    // 目标态命令可重放，不应产生额外布局通知。
    expect(layout.setRegionCollapsed('activity', true), isTrue);
    expect(changes, 1);

    expect(layout.setRegionCollapsed('activity', false), isFalse);
    await tester.pump();
    expect(_width(tester, 'activity'), 48);
    expect(layout.root.leafOf('activity')!.lastWeight, isNull);
    expect(changes, 2);
  });

  testWidgets('P05.410 最大化横向面板保留两侧和编辑器挂载', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    layout.setRegionCollapsed('secondarySidebar', false);
    final editorMounts = <int>[];
    final panelMounts = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkbenchGrid(
            layout: layout,
            builders: {
              for (final side in ['activity', 'sidebar', 'secondarySidebar'])
                side: (_) => const SizedBox.expand(),
              'editor': (_) => _MountProbe(mounts: editorMounts),
              'panel': (_) => _MountProbe(mounts: panelMounts),
            },
          ),
        ),
      ),
    );
    await tester.pump();

    Finder region(String id) => find.byKey(ValueKey('wb-region-$id'));
    Rect rect(String id) => tester.getRect(region(id));
    const outerRegions = ['activity', 'sidebar', 'secondarySidebar'];
    expect(editorMounts, [1]);
    expect(panelMounts, isEmpty, reason: 'Panel begins collapsed');

    for (final position in [PanelPosition.bottom, PanelPosition.top]) {
      layout.setPanelPosition(position);
      await tester.pump();

      final grid = tester.getRect(find.byType(WorkbenchGrid));
      final editor = rect('editor');
      final before = {for (final id in outerRegions) id: rect(id)};
      final panelBefore =
          region('panel').evaluate().isEmpty ? null : rect('panel');
      final expectPanel = Rect.fromLTRB(
        editor.left,
        grid.top,
        editor.right,
        grid.bottom,
      );

      expect(layout.togglePanelMaximization(), isTrue);
      await tester.pump();
      expect(
          rect('panel'), rectMoreOrLessEquals(expectPanel, epsilon: 0.000001));
      expect(region('editor'), findsNothing);
      expect(editorMounts, [1]);
      expect(panelMounts, [1]);
      for (final entry in before.entries) {
        expect(rect(entry.key), entry.value, reason: entry.key);
      }

      expect(layout.togglePanelMaximization(), isTrue);
      await tester.pump();
      expect(rect('panel').height, lessThan(grid.height));
      if (panelBefore != null) expect(rect('panel'), panelBefore);
      expect(region('editor'), findsOneWidget);
      expect(editorMounts, [1]);
      expect(panelMounts, [1]);
    }
  });

  testWidgets('P05.411 侧面板位于编辑器旁并保留已保存的停靠位置', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    layout.setRegionCollapsed('panel', false);
    layout.setRegionCollapsed('secondarySidebar', false);
    final editorMounts = <int>[];
    final panelMounts = <int>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkbenchGrid(
            layout: layout,
            builders: {
              for (final region in ['activity', 'sidebar', 'secondarySidebar'])
                region: (_) => const SizedBox.expand(),
              'editor': (_) => _MountProbe(mounts: editorMounts),
              'panel': (_) => _MountProbe(mounts: panelMounts),
            },
          ),
        ),
      ),
    );

    Finder region(String name) => find.byKey(ValueKey('wb-region-$name'));
    List<String> paintedOrder() {
      final names = [
        'activity',
        'sidebar',
        'editor',
        'panel',
        'secondarySidebar',
      ].where((id) => region(id).evaluate().isNotEmpty).toList();
      names.sort(
        (a, b) => tester
            .getRect(region(a))
            .left
            .compareTo(tester.getRect(region(b)).left),
      );
      return names;
    }

    Future<void> verify(
      SideBarPosition sidebar,
      PanelPosition panel,
      bool showPrimary,
      bool showSecondary,
    ) async {
      final canonical = layout.root.toJson();
      await tester.pump();
      final center = [
        if (panel == PanelPosition.left) 'panel',
        'editor',
        if (panel == PanelPosition.right) 'panel',
      ];
      final expected = [
        if (sidebar == SideBarPosition.left) ...[
          'activity',
          if (showPrimary) 'sidebar',
        ] else if (showSecondary)
          'secondarySidebar',
        ...center,
        if (sidebar == SideBarPosition.right) ...[
          if (showPrimary) 'sidebar',
          'activity',
        ] else if (showSecondary)
          'secondarySidebar',
      ];
      expect(paintedOrder(), expected, reason: '$sidebar $panel');
      expect(layout.root.toJson(), canonical);
      expect(layout.panelPosition, panel);
      final stored = panel == PanelPosition.left
          ? layout.root.children.first
          : layout.root.children.last;
      expect(
        stored,
        isA<WbLeaf>().having((leaf) => leaf.region, 'region', 'panel'),
      );
      expect(editorMounts, [1]);
      expect(panelMounts, [1]);
    }

    for (final density in WorkbenchLayoutDensity.values) {
      layout.setLayoutDensity(density);
      for (final side in SideBarPosition.values) {
        layout.setSideBarPosition(side);
        for (final panel in [PanelPosition.left, PanelPosition.right]) {
          layout.setPanelPosition(panel);
          await verify(side, panel, true, true);
          layout.setRegionCollapsed('sidebar', true);
          await verify(side, panel, false, true);
          layout.setRegionCollapsed('secondarySidebar', true);
          await verify(side, panel, false, false);
          layout.setRegionCollapsed('sidebar', false);
          layout.setRegionCollapsed('secondarySidebar', false);
        }
      }
    }

    layout.setLayoutDensity(WorkbenchLayoutDensity.standard);
    layout.setSideBarPosition(SideBarPosition.left);
    layout.setPanelPosition(PanelPosition.left);
    await tester.pump();
    final sash = find.byKey(const ValueKey('wb-div-panel-main-row'));
    final beforeDrag = tester.getRect(region('panel'));
    expect(tester.getCenter(sash).dx, closeTo(beforeDrag.right + 2, 0.01));
    final savedPanel = layout.root.children.first;
    final oldWeight = savedPanel.weight;
    await tester.drag(sash, const Offset(44, 0));
    await tester.pump();
    expect(
      tester.getRect(region('panel')).width,
      greaterThan(beforeDrag.width),
    );
    expect(savedPanel.weight, greaterThan(oldWeight));
    expect(paintedOrder(), [
      'activity',
      'sidebar',
      'panel',
      'editor',
      'secondarySidebar',
    ]);
    expect(editorMounts, [1]);
    expect(panelMounts, [1]);
  });

  testWidgets('P05.412 最大化纵向面板保留两侧和编辑器挂载', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    layout.setRegionCollapsed('secondarySidebar', false);
    layout.setRegionCollapsed('panel', false);
    final editorMounts = <int>[];
    final panelMounts = <int>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkbenchGrid(
            layout: layout,
            builders: {
              for (final side in ['activity', 'sidebar', 'secondarySidebar'])
                side: (_) => const SizedBox.expand(),
              'editor': (_) => _MountProbe(mounts: editorMounts),
              'panel': (_) => _MountProbe(mounts: panelMounts),
            },
          ),
        ),
      ),
    );
    Finder region(String id) => find.byKey(ValueKey('wb-region-$id'));
    Rect rect(String id) => tester.getRect(region(id));
    const surrounding = ['activity', 'sidebar', 'secondarySidebar'];

    for (final side in SideBarPosition.values) {
      layout.setSideBarPosition(side);
      for (final position in [PanelPosition.left, PanelPosition.right]) {
        layout.setPanelPosition(position);
        await tester.pump();
        final panel = rect('panel');
        final editor = rect('editor');
        final expected = panel.expandToInclude(editor);
        final outside = {for (final id in surrounding) id: rect(id)};
        final canonical = layout.root.toJson();

        expect(layout.togglePanelMaximization(), isTrue);
        await tester.pump();
        expect(
          rect('panel'),
          rectMoreOrLessEquals(expected, epsilon: 0.000001),
        );
        expect(region('editor'), findsNothing);
        for (final entry in outside.entries) {
          expect(rect(entry.key), entry.value, reason: entry.key);
        }
        expect(layout.root.toJson(), canonical);
        expect(editorMounts, [1]);
        expect(panelMounts, [1]);

        expect(layout.togglePanelMaximization(), isTrue);
        await tester.pump();
        expect(rect('panel'), rectMoreOrLessEquals(panel, epsilon: 0.000001));
        expect(rect('editor'), rectMoreOrLessEquals(editor, epsilon: 0.000001));
        expect(editorMounts, [1]);
        expect(panelMounts, [1]);
      }
    }
  });
}
