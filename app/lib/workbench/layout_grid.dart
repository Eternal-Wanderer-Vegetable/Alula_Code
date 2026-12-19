/// 分割树渲染器（docs/09 W1）。
///
/// grid 不知道区域内容：页面通过 `builders`（region → WidgetBuilder）注入，
/// 便于对布局行为单独做 widget 测试。
///
/// 分割条规则：只渲染在两个相邻「弹性」节点之间（固定叶子如活动栏、
/// 折叠区域使用不占布局空间的边缘命中区。
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        DragStartBehavior,
        PointerDeviceKind,
        kDoubleTapSlop,
        kDoubleTapTimeout,
        kPrimaryButton,
        kTouchSlop;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;

import 'layout_controller.dart';
import 'layout_model.dart';
import 'layout_store.dart';
import 'panel_alignment.dart';
import 'panel_maximize.dart';
import 'panel_position.dart';

/// 分割条主轴占位（含命中区）；视觉线居中 1px。
const double kDividerThickness = workbenchDividerThickness;

const Color _kDividerColor = Color(0xFF2A2E37);

typedef CenteredEditorLayout = ({
  bool enabled,
  CenteredMargins margins,
  ValueChanged<CenteredMargins> onMarginsChanged,
});

class CenteredEditorArea extends StatefulWidget {
  const CenteredEditorArea({
    super.key,
    required this.layout,
    required this.child,
  });

  final CenteredEditorLayout layout;
  final Widget child;

  @override
  State<CenteredEditorArea> createState() => _CenteredEditorAreaState();
}

class _CenteredMarginDrag {
  _CenteredMarginDrag({
    required this.left,
    required this.from,
    required this.width,
    required this.margins,
    required this.independent,
  }) : current = from;

  final bool left;
  final double from;
  final double width;
  final CenteredMargins margins;
  final bool independent;
  double current;
}

class _CenteredEditorAreaState extends State<CenteredEditorArea> {
  static const _minimumMargin = 60.0;
  _CenteredMarginDrag? _drag;
  CenteredMargins? _preview;

  EdgeInsets _marginPixels(double width, CenteredMargins margins) {
    final space = math.max(0.0, width - editorGroupMinimumWidth);
    final minimum = math.min(_minimumMargin, space / 2);
    final useWholePixels = margins == defaultCenteredMargins;
    double extent(double ratio) {
      final pixels = width * ratio;
      return math.max(
          minimum, useWholePixels ? pixels.floorToDouble() : pixels);
    }

    final left = extent(margins.left);
    final right = extent(margins.right);
    if (left + right <= space) return EdgeInsets.only(left: left, right: right);

    // Preserve the two preferred proportions when a narrower area has to
    // reduce its margins to keep the editor usable.
    final available = space - 2 * minimum;
    final desired = left + right - 2 * minimum;
    final fittedLeft = minimum + available * (left - minimum) / desired;
    return EdgeInsets.only(left: fittedLeft, right: space - fittedLeft);
  }

  @override
  void didUpdateWidget(covariant CenteredEditorArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.layout.enabled ||
        oldWidget.layout.margins != widget.layout.margins) {
      _drag = null;
      _preview = null;
    }
  }

  void _startDrag(bool left, double width, double position) {
    if (_drag != null) return;
    _drag = _CenteredMarginDrag(
      left: left,
      from: position,
      width: width,
      margins: widget.layout.margins,
      independent: HardwareKeyboard.instance.isAltPressed,
    );
  }

  void _resizeMargin(bool left, double width, double position) {
    var drag = _drag;
    if (drag == null || drag.left != left) return;
    final independent = HardwareKeyboard.instance.isAltPressed;
    if (drag.width != width || drag.independent != independent) {
      // Continue from the last pointer position when Alt changes mid-drag.
      drag = _CenteredMarginDrag(
        left: left,
        from: drag.current,
        width: width,
        margins: _preview ?? widget.layout.margins,
        independent: independent,
      );
      _drag = drag;
    }
    drag.current = position;
    final padding = _marginPixels(width, drag.margins);
    final own = left ? padding.left : padding.right;
    final opposite = left ? padding.right : padding.left;
    final room =
        math.max(0.0, width - padding.horizontal - editorGroupMinimumWidth);
    final minimum =
        math.min(_minimumMargin, (width - editorGroupMinimumWidth) / 2);
    final limit = independent ? room + opposite - minimum : room / 2;
    final delta = (left ? position - drag.from : drag.from - position)
        .clamp(minimum - own, limit)
        .toDouble();
    final nextOwn = own + delta;
    final nextOpposite = independent
        ? opposite - math.max(0.0, delta - room)
        : math.max(minimum, opposite + delta);
    final next = delta == 0
        ? drag.margins
        : (
            left: (left ? nextOwn : nextOpposite) / width,
            right: (left ? nextOpposite : nextOwn) / width,
          );
    if (next == (_preview ?? widget.layout.margins)) return;
    setState(() => _preview = next);
  }

  void _finishDrag(bool left, {required bool save}) {
    if (_drag?.left != left) return;
    _drag = null;
    final preview = _preview;
    if (preview == null) return;
    setState(() => _preview = null);
    if (save && preview != widget.layout.margins) {
      widget.layout.onMarginsChanged(preview);
    }
  }

  Widget _sash({
    required bool left,
    required double width,
    required double offset,
  }) {
    return Positioned(
      left: left ? offset - kDividerThickness / 2 : null,
      right: left ? null : offset - kDividerThickness / 2,
      top: 0,
      bottom: 0,
      width: kDividerThickness,
      child: MouseRegion(
        key: ValueKey(left
            ? 'centered-editor-margin-left'
            : 'centered-editor-margin-right'),
        cursor: SystemMouseCursors.resizeLeftRight,
        child: TextFieldTapRegion(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (details) =>
                _startDrag(left, width, details.globalPosition.dx),
            onHorizontalDragUpdate: (details) =>
                _resizeMargin(left, width, details.globalPosition.dx),
            onHorizontalDragEnd: (_) => _finishDrag(left, save: true),
            onHorizontalDragCancel: () => _finishDrag(left, save: false),
            onDoubleTap: () =>
                widget.layout.onMarginsChanged(defaultCenteredMargins),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final canResize = widget.layout.enabled &&
            constraints.hasBoundedWidth &&
            width > editorGroupMinimumWidth;
        final padding = canResize
            ? _marginPixels(width, _preview ?? widget.layout.margins)
            : EdgeInsets.zero;
        if (!canResize) {
          _drag = null;
          _preview = null;
        }
        return Stack(
          fit: StackFit.passthrough,
          children: [
            Padding(padding: padding, child: widget.child),
            if (canResize) ...[
              _sash(left: true, width: width, offset: padding.left),
              _sash(left: false, width: width, offset: padding.right),
            ],
          ],
        );
      },
    );
  }
}

bool hasHorizontalEditorColumns(WbNode node) =>
    node is WbSplit &&
    ((node.axis == Axis.horizontal && node.editorGroupSpan != null) ||
        node.children.any(hasHorizontalEditorColumns));

class WorkbenchGrid extends StatefulWidget {
  const WorkbenchGrid({
    super.key,
    required this.layout,
    required this.builders,
    this.centeredEditorArea,
    this.onSashVisibilityChanged,
    this.showCollapsedSashes = true,
  });

  final WorkbenchLayout layout;
  final Map<String, WidgetBuilder> builders;
  final void Function(String region, bool collapsed)? onSashVisibilityChanged;
  final bool showCollapsedSashes;

  // Null uses the ordinary grid. An inactive layout keeps the editor
  // wrapper mounted when centering is temporarily suspended.
  final CenteredEditorLayout? centeredEditorArea;

  @override
  State<WorkbenchGrid> createState() => _WorkbenchGridState();

  /// Resize from the rendered grid so projected and persisted splits agree.
  /// A null axis adjusts the editor on both axes.
  static Future<void> resizeEditor(
    GlobalKey grid,
    String region,
    Axis? axis,
    double delta,
  ) async {
    final state = grid.currentState;
    if (state is! _WorkbenchGridState) return;
    if (axis == null) {
      await state._resizeEditorOnBothAxes(region, delta);
    } else {
      await state._resizeEditor(region, axis, delta);
    }
  }

  static void resizeDockedView(GlobalKey grid, String region, double delta) {
    final state = grid.currentState;
    if (state is _WorkbenchGridState) state._resizeDockedView(region, delta);
  }
}

typedef _SidePanelPlacement = ({
  WbSplit root,
  WbSplit row,
  WbLeaf panel,
  bool leading,
  int insertion,
  ({int first, int last}) editorSpan,
});

_SidePanelPlacement? _sidePanelPlacement(WorkbenchLayout layout) {
  final position = layout.panelPosition;
  if (position != PanelPosition.left && position != PanelPosition.right) {
    return null;
  }

  final root = layout.root;
  if (root.children.length != 2) return null;
  final leading = position == PanelPosition.left;
  final panel = leading ? root.children.first : root.children.last;
  final row = leading ? root.children.last : root.children.first;
  if (panel is! WbLeaf ||
      panel.collapsed ||
      panel.isFixed ||
      row is! WbSplit ||
      row.axis != Axis.horizontal) {
    return null;
  }

  final editors = row.editorAreaSpan;
  if (editors == null) return null;
  final adjacent = row.children[leading ? editors.first : editors.last];
  if (!isFlexibleNode(adjacent)) return null;
  return (
    root: root,
    row: row,
    panel: panel,
    leading: leading,
    insertion: leading ? editors.first : editors.last + 1,
    editorSpan: editors,
  );
}

bool sidePanelSharesEditorRow(WorkbenchLayout layout) =>
    _sidePanelPlacement(layout) != null;

List<int> _dividerSlots(WbSplit split) => [
      for (var i = 1; i < split.children.length; i++)
        if (isFlexibleNode(split.children[i - 1]) &&
            isFlexibleNode(split.children[i]))
          i,
    ];

WbLeaf? _sashRegion(WbNode node, Axis axis) {
  if (axis == Axis.horizontal &&
      node is WbSplit &&
      node.axis == Axis.vertical &&
      node.children.length == 2 &&
      node.leafOf('activity') != null) {
    return node.leafOf('sidebar');
  }
  if (node is WbLeaf && !node.isFixed) {
    switch (node.region) {
      case 'sidebar' || 'secondarySidebar' when axis == Axis.horizontal:
      case 'panel':
        return node;
    }
  }
  return null;
}

bool _primarySidebarMeetsActivityRail(WorkbenchLayout layout) =>
    (layout.root.activityBarLocation ?? ActivityBarLocation.side) ==
        ActivityBarLocation.side &&
    layout.leafOf('activity')?.collapsed == false &&
    layout.layoutDensity == WorkbenchLayoutDensity.standard;

List<int> _gapSlots(
    WbSplit split, List<int> dividers, WorkbenchLayout layout) {
  if (layout.layoutDensity != WorkbenchLayoutDensity.compact) {
    if (split.axis != Axis.horizontal ||
        layout.root.sideBarPosition != SideBarPosition.right) {
      return dividers;
    }

    final sidebar = split.children.indexWhere(
      (child) => child is WbLeaf && child.region == 'sidebar',
    );
    if (!dividers.contains(sidebar) ||
        !split.children[sidebar - 1].leaves.any((leaf) =>
            !leaf.collapsed &&
            (leaf.region == 'editor' || leaf.region.startsWith('editor-')))) {
      return dividers;
    }

    final primary = split.children[sidebar] as WbLeaf;
    final hasRightPanel = layout.panelPosition == PanelPosition.right &&
        layout.leafOf('panel')?.collapsed == false;
    if ((primary.effectivePreferredWidth ?? 0) <= 0 ||
        layout.leafOf('secondarySidebar')?.collapsed != true ||
        !_primarySidebarMeetsActivityRail(layout) ||
        hasRightPanel) {
      return dividers;
    }

    // With a single pixel-sized side bar, its leading inset owns this seam.
    // Keep the overlay hit area without changing weighted side bar sizes.
    return [for (final slot in dividers) if (slot != sidebar) slot];
  }
  final editors = split.editorGroupSpan;
  return [
    if (editors != null)
      for (final slot in dividers)
        if (slot > editors.first && slot <= editors.last) slot,
  ];
}

({double inner, double gap}) _measureSplit(double total, int gaps) {
  final available = math.max(0.0, total);
  final gap = gaps == 0 ? 0.0 : math.min(kDividerThickness, available / gaps);
  return (inner: math.max(0.0, available - gaps * gap), gap: gap);
}

typedef _SidePanelExtents = ({
  List<double> extents,
  double rootInner,
  double rootGap,
  double rowInner,
  double rowGap,
});

class _SidePanelProjection {
  _SidePanelProjection(this.placement)
      : tree = WbSplit(
          axis: Axis.horizontal,
          name: 'side-panel-row',
          children: [
            ...placement.row.children.take(placement.insertion),
            placement.panel,
            ...placement.row.children.skip(placement.insertion),
          ],
        );

  final _SidePanelPlacement placement;
  final WbSplit tree;

  int get panelSash =>
      placement.leading ? placement.insertion + 1 : placement.insertion;

  ({int first, int last}) get editorAndPanelSpan => (
        first: placement.editorSpan.first,
        last: placement.editorSpan.last + 1,
      );

  _SidePanelExtents measure(double total, WorkbenchLayout layout) {
    // Reuse the saved root and main-row sizing. Only the paint order changes.
    final compact = layout.layoutDensity == WorkbenchLayoutDensity.compact;
    final root = _measureSplit(total, compact ? 0 : 1);
    final rootExtents = placement.root.extentsFor(root.inner);
    final panelIndex = placement.leading ? 0 : 1;
    final rowDividers = _dividerSlots(placement.row);
    final rowGaps = _gapSlots(placement.row, rowDividers, layout);
    final row = _measureSplit(rootExtents[1 - panelIndex], rowGaps.length);
    return (
      extents: List<double>.of(placement.row.extentsFor(row.inner))
        ..insert(placement.insertion, rootExtents[panelIndex]),
      rootInner: root.inner,
      rootGap: root.gap,
      rowInner: row.inner,
      rowGap: row.gap,
    );
  }

  ({WbSplit split, int index, double inner}) divider(
    int slot,
    _SidePanelExtents extents,
  ) {
    if (slot == panelSash) {
      return (split: placement.root, index: 0, inner: extents.rootInner);
    }
    final rowSlot = slot > placement.insertion ? slot - 1 : slot;
    return (split: placement.row, index: rowSlot - 1, inner: extents.rowInner);
  }
}

typedef _RenderedSplitExtents = ({
  List<double> extents,
  ValueChanged<List<double>> apply,
});

_RenderedSplitExtents _renderedSplitExtents(
  _NodeView view,
  double total,
) {
  final split = view.node as WbSplit;
  final sidePanel = view.sidePanel;
  if (sidePanel == null) {
    final gaps = _gapSlots(split, _dividerSlots(split), view.layout);
    final inner = _measureSplit(total, gaps.length).inner;
    return (
      extents: split.extentsFor(inner),
      apply: (extents) {
        split.applyChildExtents(extents);
        view.projection?.syncAfterDividerDrag(split);
      },
    );
  }

  final measured = sidePanel.measure(total, view.layout);
  final placement = sidePanel.placement;
  return (
    extents: measured.extents,
    apply: (extents) {
      final row = List<double>.of(extents);
      final panelExtent = row.removeAt(placement.insertion);
      final rowExtent = measured.rootInner - panelExtent;
      placement.root.applyChildExtents(
        placement.leading ? [panelExtent, rowExtent] : [rowExtent, panelExtent],
      );
      placement.row.applyChildExtents(row);
    },
  );
}

typedef _EditorStackRange = ({int start, int end, double gaps});

/// Resize consecutive same-axis editor groups while retaining the saved
/// split topology. Each perpendicular branch occupies one slot.
bool _resizeEditorStack(
  _NodeView view,
  String region,
  double total,
  double delta,
) {
  final extents = <double>[];
  final minimums = <double>[];
  final fixed = <bool>[];
  final branches = <(WbSplit, List<_EditorStackRange>)>[];
  final stack = view.node as WbSplit;
  final axis = stack.axis;
  final rendered = _renderedSplitExtents(view, total);
  var target = -1;

  _EditorStackRange collect(WbNode node, double extent, bool editorRow) {
    final start = extents.length;
    if (editorRow && node is WbSplit && node.axis == axis) {
      final span = node.editorGroupSpan;
      if (span != null) {
        final gaps = _gapSlots(node, _dividerSlots(node), view.layout);
        final inner = _measureSplit(extent, gaps.length).inner;
        final allocated =
            identical(node, stack) ? rendered.extents : node.extentsFor(inner);
        final gapExtent = extent - allocated.fold(0.0, (sum, size) => sum + size);
        final children = [
          for (var i = 0; i < node.children.length; i++)
            collect(
              node.children[i],
              allocated[i],
              i >= span.first && i <= span.last,
            ),
        ];
        branches.add((node, children));
        return (
          start: start,
          end: extents.length,
          gaps: children.fold(gapExtent, (sum, child) => sum + child.gaps),
        );
      }
    }

    if (editorRow && node.leafOf(region) != null) target = start;
    extents.add(extent);
    minimums.add(nodeMinExtent(node, axis));
    fixed.add(!editorRow || !isFlexibleNode(node));
    return (start: start, end: start + 1, gaps: 0);
  }

  collect(stack, total, true);
  if (!redistributeSplitExtent(
    extents: extents,
    minimums: minimums,
    fixed: fixed,
    index: target,
    delta: delta,
  )) {
    return false;
  }
  for (final (branch, children) in branches) {
    final resized = [
      for (final child in children)
        extents
            .getRange(child.start, child.end)
            .fold(child.gaps, (sum, extent) => sum + extent),
    ];
    if (identical(branch, stack)) {
      rendered.apply(resized);
    } else {
      branch.applyChildExtents(resized);
    }
  }
  return true;
}

/// Returns null when this split contains no docked peer on the width axis.
bool? _resizeLayoutPartWidth(
  _NodeView view,
  String region,
  double total,
  double delta,
) {
  final split = view.node as WbSplit;
  final children = split.children;
  final index = children.indexWhere((child) => child.leafOf(region) != null);
  if (index < 0) return null;
  final span = split.editorAreaSpan;
  final slots = <({int start, int end})>[];
  for (var i = 0; i < children.length; i++) {
    final end = span != null && i == span.first ? span.last + 1 : i + 1;
    slots.add((start: i, end: end));
    i = end - 1;
  }
  final target =
      slots.indexWhere((slot) => index >= slot.start && index < slot.end);
  final fixed = [
    for (final slot in slots) !isFlexibleNode(children[slot.start]),
  ];
  if (!fixed.asMap().entries.any((entry) => entry.key != target && !entry.value)) {
    return null;
  }

  final rendered = _renderedSplitExtents(view, total);
  final minimums = split.minsFor();
  final widths = [
    for (final slot in slots)
      rendered.extents.getRange(slot.start, slot.end).fold(0.0, (a, b) => a + b),
  ];
  final lowPriority = {
    for (var i = 0; i < slots.length; i++)
      if (children[slots[i].start].leafOf('sidebar') != null ||
          children[slots[i].start].leafOf('secondarySidebar') != null)
        i,
  };
  if (!redistributeSplitExtent(
    extents: widths,
    minimums: [
      for (final slot in slots)
        minimums.getRange(slot.start, slot.end).fold(0.0, (a, b) => a + b),
    ],
    fixed: fixed,
    index: target,
    delta: delta,
    donorOrder: [
      for (var i = slots.length - 1; i >= 0; i--)
        if (!lowPriority.contains(i)) i,
      ...lowPriority,
    ],
  )) {
    return false;
  }

  final resized = <double>[];
  for (var i = 0; i < slots.length; i++) {
    final slot = slots[i];
    if (slot.end - slot.start == 1) {
      resized.add(widths[i]);
    } else {
      final editorArea = WbSplit(
        axis: Axis.horizontal,
        children: children.sublist(slot.start, slot.end),
      );
      resized.addAll(editorArea.extentsFor(widths[i]));
    }
  }
  rendered.apply(resized);
  return true;
}

class _WorkbenchGridState extends State<WorkbenchGrid> {
  final Map<String, GlobalKey> _regionKeys = {};

  ({double extent, List<Element> splits})? _regionResizePath(
    String region,
    Axis axis,
  ) {
    final leaf = _regionKeys[region]?.currentContext;
    final box = leaf?.findRenderObject();
    if (leaf == null || box is! RenderBox || !box.hasSize) return null;
    final extent = axis == Axis.horizontal ? box.size.width : box.size.height;
    if (extent <= 0) return null;

    final splits = <Element>[];
    var visible = true;
    leaf.visitAncestorElements((ancestor) {
      if (ancestor.widget case Offstage(offstage: true)) {
        visible = false;
        return false;
      }
      if (ancestor.widget case _NodeView(node: WbSplit(axis: final direction))
          when direction == axis) {
        splits.add(ancestor);
      }
      return ancestor != context;
    });
    return visible ? (extent: extent, splits: splits) : null;
  }

  double _resizeStep(double delta) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return delta.sign * math.max(1, (delta.abs() * dpr).floor()) / dpr;
  }

  Future<void> _resizeEditorOnBothAxes(String region, double delta) async {
    final layout = widget.layout;
    final originalHeight = layout.maximizedEditorRegion == null
        ? null
        : _regionResizePath(region, Axis.vertical)?.extent;
    await _resizeEditor(region, Axis.horizontal, delta);
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !identical(layout, widget.layout)) return;
    await _resizeEditor(
      region,
      Axis.vertical,
      delta,
      previousExtent: originalHeight,
    );
  }

  void _resizeDockedView(String region, double delta) {
    final layout = widget.layout;
    final isPanel = region == 'panel';
    if (isPanel && layout.panelMaximized && layout.canMaximizePanel) return;
    final axis = isPanel &&
            (layout.panelPosition == PanelPosition.top ||
                layout.panelPosition == PanelPosition.bottom)
        ? Axis.vertical
        : Axis.horizontal;
    final path = _regionResizePath(region, axis);
    if (path == null) return;
    final step = _resizeStep(delta);
    for (final element in path.splits) {
      final view = element.widget as _NodeView;
      if (axis == Axis.horizontal) {
        final changed = _resizeLayoutPartWidth(
          view,
          region,
          element.size!.width,
          step,
        );
        if (changed == null) continue;
        if (changed) layout.notifyLayoutChanged();
        return;
      }

      final split = view.node as WbSplit;
      final index =
          split.children.indexWhere((child) => child.leafOf(region) != null);
      if (index < 0) continue;
      final gaps = _gapSlots(split, _dividerSlots(split), layout);
      final inner = _measureSplit(element.size!.height, gaps.length).inner;
      if (!split.resizeChild(index, step, inner)) return;
      view.projection?.syncAfterDividerDrag(split);
      layout.notifyLayoutChanged();
      return;
    }
  }

  Future<void> _resizeEditor(
    String region,
    Axis axis,
    double delta, {
    double? previousExtent,
  }) async {
    final layout = widget.layout;
    final isWidth = axis == Axis.horizontal;
    // A maximized horizontal Panel still shares the hidden editor's width.
    final sharedPanelWidth = isWidth &&
        layout.panelMaximized &&
        layout.canMaximizePanel &&
        (layout.panelPosition == PanelPosition.top ||
            layout.panelPosition == PanelPosition.bottom);
    final visibleRegion = sharedPanelWidth ? 'panel' : region;
    final before = _regionResizePath(visibleRegion, axis);
    if (before == null) return;

    final step = _resizeStep(delta);
    final initialExtent = previousExtent ?? before.extent;
    var path = before;
    if (!sharedPanelWidth && layout.maximizedEditorRegion != null) {
      // The requested size is measured before leaving group maximization.
      layout.restoreEditorGroups();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          !identical(layout, widget.layout) ||
          layout.maximizedEditorRegion != null) {
        return;
      }
      final restored = _regionResizePath(visibleRegion, axis);
      if (restored == null) return;
      path = restored;
    }

    var groupAttempted = false;
    double extentOf(Element element) =>
        isWidth ? element.size!.width : element.size!.height;
    for (var i = 0; i < path.splits.length; i++) {
      var element = path.splits[i];
      var view = element.widget as _NodeView;
      final split = view.node as WbSplit;
      final index =
          split.children.indexWhere((child) => child.leafOf(region) != null);
      if (index < 0) continue;
      final span = split.editorGroupSpan;
      final resizesGroup =
          span != null && index >= span.first && index <= span.last;
      if (!sharedPanelWidth && !groupAttempted && resizesGroup) {
        groupAttempted = isWidth;
        var stack = split;
        // Consecutive same-axis editor splits form one stack.
        while (i + 1 < path.splits.length) {
          final parent = path.splits[i + 1];
          final parentView = parent.widget as _NodeView;
          final parentSplit = parentView.node as WbSplit;
          final groups = parentSplit.editorGroupSpan;
          if (groups == null ||
              !parentSplit.children
                  .getRange(groups.first, groups.last + 1)
                  .contains(stack)) {
            break;
          }
          i++;
          stack = parentSplit;
          element = parent;
          view = parentView;
        }
        if (_resizeEditorStack(
          view,
          region,
          extentOf(element),
          initialExtent + step - path.extent,
        )) {
          layout.notifyLayoutChanged();
          return;
        }
        if (!isWidth) continue;
      }

      if ((path.extent - initialExtent).abs() > 1e-8) return;
      if (isWidth) {
        final changed =
            _resizeLayoutPartWidth(view, region, extentOf(element), step);
        if (changed == null) continue;
        if (changed) layout.notifyLayoutChanged();
        return;
      }
      final gaps = _gapSlots(split, _dividerSlots(split), layout);
      final inner = _measureSplit(extentOf(element), gaps.length).inner;
      if (!split.resizeChild(index, step, inner)) continue;
      view.projection?.syncAfterDividerDrag(split);
      layout.notifyLayoutChanged();
      return;
    }
  }

  void _syncRegionKeys() {
    final regions =
        widget.layout.root.leaves.map((leaf) => leaf.region).toSet();
    _regionKeys.removeWhere((region, _) => !regions.contains(region));
    for (final region in regions) {
      _regionKeys.putIfAbsent(
        region,
        () => GlobalKey(debugLabel: 'wb-region-$region'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // The projection is rebuilt with the layout notification so the transient
    // tree always reflects saved Panel/Activity Bar/Side Bar state.
    return ListenableBuilder(
      listenable: widget.layout,
      builder: (context, _) {
        _syncRegionKeys();
        widget.layout
            .leafOf('sidebar')
            ?.initializePreferredWidth(MediaQuery.sizeOf(context).width);
        final projection = projectPanelAlignment(widget.layout);
        final placement = _sidePanelPlacement(widget.layout);
        final sidePanel = placement == null ? null : _SidePanelProjection(placement);
        final node = projection?.tree ?? sidePanel?.tree ?? widget.layout.root;
        final maximizePanel = widget.layout.panelMaximized &&
            !widget.layout.isCollapsed('panel') &&
            widget.layout.canMaximizePanel &&
            widget.builders.containsKey('panel') &&
            _regionKeys.containsKey('panel');
        final maximizedPanelTarget =
            maximizePanel && sidePanel == null ? projection?.panelColumn ?? node : null;
        final contents = _NodeView(
          node: node,
          layout: widget.layout,
          builders: widget.builders,
          regionKeys: _regionKeys,
          projection: projection,
          maximizedPanelTarget: maximizedPanelTarget,
          sidePanel: sidePanel,
          sidePanelMaximized: maximizePanel && sidePanel != null,
          centeredEditorArea: widget.centeredEditorArea,
        );
        final hiddenEditors = projection?.hiddenEditorTree;
        if (hiddenEditors == null) return contents;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              child: ExcludeFocus(
                child: TickerMode(
                  enabled: false,
                  child: _NodeView(
                    node: hiddenEditors,
                    layout: widget.layout,
                    builders: widget.builders,
                    regionKeys: _regionKeys,
                    projection: null,
                    centeredEditorArea: widget.centeredEditorArea,
                  ),
                ),
              ),
            ),
            contents,
          ],
        );
      },
    );
  }
}

/// 分割条两侧节点的稳定标识（用于测试定位与 key）。
String _nodeKey(WbNode node) {
  final leaf = node;
  if (leaf is WbLeaf) return leaf.region;
  final split = leaf as WbSplit;
  return split.name ?? 'group${identityHashCode(node) & 0xFFFF}';
}

class _NodeView extends StatelessWidget {
  const _NodeView({
    required this.node,
    required this.layout,
    required this.builders,
    required this.regionKeys,
    required this.projection,
    this.omitRegion,
    this.centeredEditorArea,
    this.maximizedPanelTarget,
    this.sidePanel,
    this.sidePanelMaximized = false,
  });

  final WbNode node;
  final WorkbenchLayout layout;
  final Map<String, WidgetBuilder> builders;
  final Map<String, GlobalKey> regionKeys;
  final PanelAlignmentProjection? projection;
  final String? omitRegion;
  final CenteredEditorLayout? centeredEditorArea;
  final WbNode? maximizedPanelTarget;
  final _SidePanelProjection? sidePanel;
  final bool sidePanelMaximized;

  bool get _isEditorArea {
    var hasEditor = false;
    for (final leaf in node.leaves) {
      if (leaf.collapsed || leaf.region == omitRegion) continue;
      final region = leaf.region;
      if (region != 'editor' && !region.startsWith('editor-')) return false;
      hasEditor = true;
    }
    return hasEditor;
  }

  @override
  Widget build(BuildContext context) {
    if (identical(node, maximizedPanelTarget)) {
      return _buildMaximizedPanel(context);
    }
    final centered = centeredEditorArea;
    if (centered == null || !_isEditorArea) {
      return _buildContents(context, centered);
    }
    return CenteredEditorArea(
      layout: centered,
      child: _buildContents(context, null),
    );
  }

  Widget _buildMaximizedPanel(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            child: ExcludeFocus(
              child: _NodeView(
                node: node,
                layout: layout,
                builders: builders,
                regionKeys: regionKeys,
                projection: projection,
                omitRegion: 'panel',
                centeredEditorArea: centeredEditorArea,
              ),
            ),
          ),
          Positioned.fill(
            child: KeyedSubtree(
              key: regionKeys['panel'],
              child: KeyedSubtree(
                key: const ValueKey('wb-region-panel'),
                child: builders['panel']!(context),
              ),
            ),
          ),
        ],
      );

  Widget _buildContents(
      BuildContext context, CenteredEditorLayout? nestedCentering) {
    if (isCollapsedNode(node)) return const SizedBox.shrink();
    final leaf = node;
    if (leaf is WbLeaf) {
      if (leaf.region == omitRegion) return const SizedBox.shrink();
      final build = builders[leaf.region];
      var contents = build?.call(context) ?? const SizedBox.shrink();
      final attachedToSideRail = leaf.region == 'sidebar' &&
          _primarySidebarMeetsActivityRail(layout);
      if (attachedToSideRail) {
        final right = layout.root.sideBarPosition == SideBarPosition.right;
        const corner = Radius.circular(8);
        final radius = right
            ? const BorderRadius.horizontal(left: corner)
            : const BorderRadius.horizontal(right: corner);
        contents = ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF252526)),
              borderRadius: radius,
            ),
            child: contents,
          ),
        );
        if (right) {
          contents = Padding(
            padding: const EdgeInsets.only(left: kDividerThickness),
            child: contents,
          );
        }
      }
      return KeyedSubtree(
        key: regionKeys[leaf.region],
        child: KeyedSubtree(
          key: ValueKey('wb-region-${leaf.region}'),
          child: contents,
        ),
      );
    }

    final split = leaf as WbSplit;
    final axis = split.axis;
    final panelSpan = sidePanelMaximized ? sidePanel?.editorAndPanelSpan : null;
    final maximized = panelSpan == null ? layout.maximizedEditorRegion : 'panel';
    final span = panelSpan ??
        (maximized == null || maximized == omitRegion
            ? null
            : split.editorGroupSpan);
    final expandedLeaf = span == null || maximized == null
        ? null
        : split.children
            .getRange(span.first, span.last + 1)
            .map((child) => child.leafOf(maximized))
            .nonNulls
            .firstOrNull;
    final occupied = expandedLeaf == null ? null : span;

    // 先确定哪些位置有可拖拽分割条，分割条占位要从弹性池里扣除
    final dividerSlots = _dividerSlots(split);
    final gapSlots = _gapSlots(split, dividerSlots, layout);
    final workbench = context.findAncestorWidgetOfExactType<WorkbenchGrid>()!;
    final showCollapsedSashes = workbench.showCollapsedSashes &&
        omitRegion == null &&
        !layout.topPanelEditorAreaHidden;
    final viewportHeight = MediaQuery.sizeOf(context).height;

    return LayoutBuilder(builder: (context, constraints) {
      final total = axis == Axis.horizontal
          ? constraints.maxWidth
          : constraints.maxHeight;
      final nonNegativeTotal = math.max(0.0, total).toDouble();
      final dimensions = _measureSplit(total, gapSlots.length);
      final docking = sidePanel;
      final docked = docking?.measure(total, layout);
      final extents = docked?.extents ?? split.extentsFor(dimensions.inner);
      projection?.measureOuterRow(split, extents);
      final hitThickness = math.min(kDividerThickness, nonNegativeTotal);

      double gapAt(int slot) {
        if (docking == null || docked == null) return dimensions.gap;
        return slot == docking.panelSash ? docked.rootGap : docked.rowGap;
      }

      final items = <Widget>[];
      final sashOverlays = <Widget>[];
      var offset = 0.0;
      for (var i = 0; i < split.children.length; i++) {
        final showDivider = dividerSlots.contains(i);
        final showEdge = showCollapsedSashes &&
            !showDivider &&
            i > 0 &&
            (isFlexibleNode(split.children[i - 1]) &&
                    _sashRegion(split.children[i], axis)?.collapsed == true ||
                isFlexibleNode(split.children[i]) &&
                    _sashRegion(split.children[i - 1], axis)?.collapsed ==
                        true);
        if (showDivider || showEdge) {
          final hasGap = gapSlots.contains(i);
          final gap = gapAt(i);
          if (occupied != null && i > occupied.first && i <= occupied.last) {
            if (hasGap) {
              items.add(SizedBox(
                width: axis == Axis.horizontal ? gap : null,
                height: axis == Axis.vertical ? gap : null,
              ));
            }
          } else {
            final target = docking == null || docked == null
                ? (split: split, index: i - 1, inner: dimensions.inner)
                : docking.divider(i, docked);
            final before = _nodeKey(target.split.children[target.index]);
            final after = _nodeKey(target.split.children[target.index + 1]);
            final divider = _Divider(
              key: ValueKey(showEdge
                  ? 'wb-edge-$before-$after'
                  : 'wb-div-$before-$after'),
              axis: axis,
              index: target.index,
              split: target.split,
              thickness: hasGap ? gap : hitThickness,
              innerExtent: target.inner,
              layout: layout,
              projection: projection,
              edge: showEdge,
              viewportHeight: viewportHeight,
              onVisibilityChanged:
                  workbench.onSashVisibilityChanged ?? layout.setRegionCollapsed,
            );
            if (hasGap) {
              items.add(divider);
            } else if (hitThickness > 0) {
              final leading = (offset - hitThickness / 2)
                  .clamp(0.0, nonNegativeTotal - hitThickness)
                  .toDouble();
              final horizontal = axis == Axis.horizontal;
              sashOverlays.add(PositionedDirectional(
                key: ValueKey((axis, divider.key)),
                start: horizontal ? leading : 0,
                end: horizontal ? null : 0,
                width: horizontal ? hitThickness : null,
                top: horizontal ? 0 : leading,
                bottom: horizontal ? 0 : null,
                height: horizontal ? null : hitThickness,
                child: divider,
              ));
            }
          }
          if (hasGap) offset += gap;
        }
        final child = split.children[i];
        final ext = extents[i];
        offset += ext;
        final hidden =
            occupied != null && i >= occupied.first && i <= occupied.last;
        final view = _NodeView(
          node: child,
          layout: layout,
          builders: builders,
          regionKeys: regionKeys,
          projection: projection,
          omitRegion: hidden ? maximized : omitRegion,
          centeredEditorArea: hidden ? null : nestedCentering,
          maximizedPanelTarget: maximizedPanelTarget,
        );
        items.add(
          SizedBox(
            width: axis == Axis.horizontal ? ext : double.infinity,
            height: axis == Axis.vertical ? ext : double.infinity,
            child: hidden
                ? Offstage(
                    child: ExcludeFocus(
                      child: TickerMode(enabled: false, child: view),
                    ),
                  )
                : view,
          ),
        );
      }

      final grid = Flex(
        direction: axis,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: items,
      );
      if (sashOverlays.isEmpty && (expandedLeaf == null || occupied == null)) {
        return grid;
      }

      Widget? expandedRegion;
      if (expandedLeaf != null && occupied != null) {
        // Keep hidden regions mounted and reuse their shares of the center area.
        final before = extents.take(occupied.first).fold(0.0, (a, b) => a + b) +
            gapSlots
                .where((slot) => slot <= occupied.first)
                .fold(0.0, (sum, slot) => sum + gapAt(slot));
        final after = extents.skip(occupied.last + 1).fold(0.0, (a, b) => a + b) +
            gapSlots
                .where((slot) => slot > occupied.last)
                .fold(0.0, (sum, slot) => sum + gapAt(slot));
        expandedRegion = Positioned.fill(
          left: axis == Axis.horizontal ? before : 0,
          right: axis == Axis.horizontal ? after : 0,
          top: axis == Axis.vertical ? before : 0,
          bottom: axis == Axis.vertical ? after : 0,
          child: _NodeView(
            node: expandedLeaf,
            layout: layout,
            builders: builders,
            regionKeys: regionKeys,
            projection: projection,
            centeredEditorArea: nestedCentering,
          ),
        );
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          grid,
          if (expandedRegion != null) expandedRegion,
          ...sashOverlays,
        ],
      );
    });
  }
}

class _Divider extends StatefulWidget {
  const _Divider({
    super.key,
    required this.axis,
    required this.index,
    required this.split,
    required this.thickness,
    required this.innerExtent,
    required this.layout,
    required this.projection,
    required this.edge,
    required this.viewportHeight,
    required this.onVisibilityChanged,
  });

  final Axis axis;
  final int index;
  final WbSplit split;
  final double thickness;
  final double innerExtent;
  final WorkbenchLayout layout;
  final PanelAlignmentProjection? projection;
  final bool edge;
  final double viewportHeight;
  final void Function(String region, bool collapsed) onVisibilityChanged;

  @override
  State<_Divider> createState() => _DividerState();
}

class _DividerDrag {
  _DividerDrag(_Divider divider)
      : innerExtent = divider.innerExtent,
        weights = divider.split.children.map((child) => child.weight).toList(),
        extents = divider.split.extentsFor(divider.innerExtent),
        minimums = divider.split.minsFor(),
        sidebarWidths = {
          if (divider.axis == Axis.horizontal)
            for (final child in divider.split.children)
              if (sidebarWidthOwner(child) case final sidebar?)
                sidebar: sidebar.preferredWidth!,
        };

  final double innerExtent;
  final List<double> weights;
  final List<double> extents;
  final List<double> minimums;
  final Map<WbLeaf, double> sidebarWidths;
  double delta = 0;

  void restoreWeights(WbSplit split) {
    for (var i = 0; i < weights.length; i++) {
      split.children[i].weight = weights[i];
    }
    for (final entry in sidebarWidths.entries) {
      entry.key.preferredWidth = entry.value;
    }
  }
}

class _DividerState extends State<_Divider> {
  _DividerDrag? _gesture;
  int? _activePointer;
  Offset? _pointerDownPosition;
  bool _pointerMoved = false;
  Duration? _lastTapTime;
  Offset? _lastTapPosition;
  PointerDeviceKind? _lastTapKind;

  void _clearTapState() {
    _lastTapTime = null;
    _lastTapPosition = null;
    _lastTapKind = null;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null || event.buttons != kPrimaryButton) return;
    _activePointer = event.pointer;
    _pointerDownPosition = event.position;
    _pointerMoved = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer || _pointerDownPosition == null) {
      return;
    }
    if ((event.position - _pointerDownPosition!).distance > kTouchSlop) {
      _pointerMoved = true;
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _pointerDownPosition = null;
    _pointerMoved = false;
    _clearTapState();
    _finishDrag(canceled: true);
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer || _pointerDownPosition == null) {
      return;
    }
    final isTap = !_pointerMoved &&
        (event.position - _pointerDownPosition!).distance <= kTouchSlop;
    _activePointer = null;
    _pointerDownPosition = null;
    _pointerMoved = false;
    if (!isTap) {
      _clearTapState();
      return;
    }

    final previousTime = _lastTapTime;
    final previousPosition = _lastTapPosition;
    final isSecondTap = previousTime != null &&
        previousPosition != null &&
        event.timeStamp >= previousTime &&
        event.timeStamp - previousTime <= kDoubleTapTimeout &&
        (event.position - previousPosition).distance <= kDoubleTapSlop &&
        event.kind == _lastTapKind;
    if (isSecondTap) {
      _clearTapState();
      _reset();
    } else {
      _lastTapTime = event.timeStamp;
      _lastTapPosition = event.position;
      _lastTapKind = event.kind;
    }
  }

  void _drag(double deltaPx) {
    if (_gesture?.innerExtent != widget.innerExtent) {
      _gesture = _DividerDrag(widget);
    }
    final drag = _gesture!;
    drag.delta += deltaPx;
    if (widget.edge) return;

    final extents = moveDivider(
      extents: drag.extents,
      minExtents: drag.minimums,
      index: widget.index,
      deltaPx: drag.delta,
    );
    if (extents[widget.index] == drag.extents[widget.index]) {
      drag.restoreWeights(widget.split);
    } else {
      widget.split.applyChildExtents(extents);
    }
    widget.projection?.syncAfterDividerDrag(widget.split);
    widget.layout.notifyLayoutChanged();
  }

  void _finishDrag({bool canceled = false}) {
    final drag = _gesture;
    _gesture = null;
    if (drag == null) return;
    if (canceled) {
      if (!widget.edge) {
        drag.restoreWeights(widget.split);
        widget.projection?.syncAfterDividerDrag(widget.split);
        widget.layout.notifyLayoutChanged();
      }
      return;
    }

    for (final index in [widget.index, widget.index + 1]) {
      final leaf = _sashRegion(widget.split.children[index], widget.axis);
      if (leaf == null) continue;
      final before = index == widget.index;
      final shrink = before ? -drag.delta : drag.delta;
      final other = before ? index + 1 : index - 1;
      final minimum = leaf.region == 'panel'
          ? math.max(
              widget.axis == Axis.horizontal
                  ? panelMinimumWidth
                  : panelMinimumHeight,
              leaf.minExtent,
            )
          : leaf.minExtent;
      if (leaf.collapsed) {
        if (widget.edge &&
            -shrink >= (minimum / 2).floor() &&
            drag.extents[other] - drag.minimums[other] >= minimum) {
          widget.onVisibilityChanged(leaf.region, false);
          return;
        }
      } else if (!widget.edge &&
          drag.extents[index] + drag.extents[other] >=
              drag.minimums[index] + drag.minimums[other] &&
          shrink > drag.extents[index] - minimum + (minimum / 2).floor()) {
        // Keep the pre-drag proportions so reopening recovers the useful size.
        drag.restoreWeights(widget.split);
        widget.projection?.syncAfterDividerDrag(widget.split);
        widget.onVisibilityChanged(leaf.region, true);
        return;
      }
    }
  }

  void _reset() {
    if (widget.edge) return;
    final children = widget.split.children;
    final before = _sashRegion(children[widget.index], widget.axis);
    final after = _sashRegion(children[widget.index + 1], widget.axis);
    final preferred = before ?? after;
    final preferredExtent = preferred == null
        ? null
        : widget.axis == Axis.vertical
            ? (widget.viewportHeight * 0.4).roundToDouble()
            : 300.0;
    if (!widget.layout.resetDivider(
      widget.split,
      widget.index,
      widget.innerExtent,
      preferredExtent: preferredExtent,
      preferSecond: before == null,
    )) {
      return;
    }
    widget.projection?.syncAfterDividerDrag(widget.split);
  }

  @override
  void didUpdateWidget(covariant _Divider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.split, widget.split) ||
        oldWidget.index != widget.index) {
      _clearTapState();
    }
    if (oldWidget.axis != widget.axis ||
        oldWidget.index != widget.index ||
        oldWidget.split.children.length != widget.split.children.length) {
      _gesture = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.axis == Axis.horizontal
        ? const SizedBox(width: 1, child: ColoredBox(color: _kDividerColor))
        : const SizedBox(height: 1, child: ColoredBox(color: _kDividerColor));
    return SizedBox(
      width:
          widget.axis == Axis.horizontal ? widget.thickness : double.infinity,
      height: widget.axis == Axis.vertical ? widget.thickness : double.infinity,
      child: MouseRegion(
        cursor: widget.axis == Axis.horizontal
            ? SystemMouseCursors.resizeLeftRight
            : SystemMouseCursors.resizeUpDown,
        child: TextFieldTapRegion(
            child: Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: widget.axis == Axis.horizontal
                ? (d) => _drag(d.primaryDelta ?? 0)
                : null,
            onVerticalDragUpdate: widget.axis == Axis.vertical
                ? (d) => _drag(d.primaryDelta ?? 0)
                : null,
            onHorizontalDragEnd:
                widget.axis == Axis.horizontal ? (_) => _finishDrag() : null,
            onVerticalDragEnd:
                widget.axis == Axis.vertical ? (_) => _finishDrag() : null,
            onHorizontalDragCancel: widget.axis == Axis.horizontal
                ? () => _finishDrag(canceled: true)
                : null,
            onVerticalDragCancel: widget.axis == Axis.vertical
                ? () => _finishDrag(canceled: true)
                : null,
            child: widget.edge ? null : Center(child: line),
          ),
        )),
      ),
    );
  }
}
