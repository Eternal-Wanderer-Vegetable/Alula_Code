/// 工作台布局树（docs/09 W1）。
///
/// W1 只做「分割树」不做自由网格：每个 split 节点沿单一轴排布若干子节点；
/// 叶子是一个停靠区域（region id）。区域尺寸有三种形态：
/// - 固定像素（`fixedExtent`，如活动栏/状态栏）：不参与拖拽与权重分配；
/// - 弹性权重（`weight`）：同轴兄弟按权重瓜分剩余空间；
/// - 折叠（`collapsed`）：渲染为 0 尺寸，记住折叠前权重以便恢复。
///
/// 本文件全部是纯模型与纯函数（可单测），不含 Flutter widget；
/// 渲染见 layout_grid.dart，状态与持久化见 layout_controller.dart。
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart' show Axis;

/// Divider space shared by split layout calculation and grid rendering.
const double workbenchDividerThickness = 4.0;

/// Code-OSS Panel view minimums in logical pixels.
const double panelMinimumWidth = 300.0;
const double panelMinimumHeight = 77.0;

const double editorGroupMinimumWidth = 220.0;
const double editorGroupMinimumHeight = 70.0;

const double _legacyDefaultPanelMinimumExtent = 120.0;
const double _legacyDefaultEditorMinimumExtent = 320.0;

bool _isEditorGroupRegion(String region) =>
    region == 'editor' || region.startsWith('editor-');

/// Primary Activity Bar placement, persisted with the layout tree.
enum ActivityBarLocation { side, top, bottom, hidden }

/// Primary Side Bar placement, persisted with the root layout node.
enum SideBarPosition {
  left,
  right;

  static SideBarPosition? fromJson(Object? raw) => switch (raw) {
        'left' => SideBarPosition.left,
        'right' => SideBarPosition.right,
        _ => null,
      };
}

/// Horizontal alignment for a top/bottom Panel. Missing legacy JSON defaults
/// to Center, matching the fixed Code-OSS workbench default.
enum PanelAlignment {
  left,
  right,
  center,
  justify;

  static PanelAlignment? fromJson(Object? raw) => switch (raw) {
        'left' => PanelAlignment.left,
        'right' => PanelAlignment.right,
        'center' => PanelAlignment.center,
        'justify' => PanelAlignment.justify,
        _ => null,
      };
}

/// Preset position for the main workbench's quick input.
enum QuickInputPosition {
  top,
  center;

  double topInsetFor(double windowHeight, double topInset) =>
      this == QuickInputPosition.center
          ? (windowHeight * .25).roundToDouble()
          : topInset;
}

/// Activity Bar density. The horizontal Activity Bar keeps its legacy 44 px
/// height; these dimensions apply when it is placed on the side.
enum WorkbenchLayoutDensity {
  standard('default'),
  compact('compact');

  const WorkbenchLayoutDensity(this.jsonValue);

  final String jsonValue;

  static WorkbenchLayoutDensity? fromJson(Object? raw) => switch (raw) {
        'default' => WorkbenchLayoutDensity.standard,
        'compact' => WorkbenchLayoutDensity.compact,
        _ => null,
      };
}

enum ActivityBarSize {
  defaultSize('default', 48, 44, 24),
  compact('compact', 36, 28, 16);

  const ActivityBarSize(
    this.jsonValue,
    this.sideExtent,
    this.itemExtent,
    this.iconSize,
  );

  final String jsonValue;
  final double sideExtent;
  final double itemExtent;
  final double iconSize;

  double sideExtentFor(WorkbenchLayoutDensity density) {
    if (density != WorkbenchLayoutDensity.compact) return sideExtent;
    return this == defaultSize ? 40 : 32;
  }

  // The floating side rail has a 36 px action plus an 8 px gap (4 px in
  // compact layouts). Compact actions have no gap in either layout.
  double itemExtentFor(WorkbenchLayoutDensity density) =>
      this == defaultSize && density == WorkbenchLayoutDensity.compact
          ? 40
          : itemExtent;

  static ActivityBarSize? fromJson(Object? raw) => switch (raw) {
        'default' => ActivityBarSize.defaultSize,
        'compact' => ActivityBarSize.compact,
        _ => null,
      };
}

/// Stable IDs for the built-in Activity Bar view actions.
const activityBarViewOrder = ['explorer', 'search', 'outline', 'git'];

/// The default launcher order is independent of sidebar registration order.
const defaultActivityBarOrder = ['explorer', 'search', 'git', 'outline'];

/// Root layout metadata values for built-in view locations.
const primarySidebarViewLocation = 'primary';
const secondarySidebarViewLocation = 'secondary';
const panelSidebarViewLocation = 'panel';

/// Durable IDs for the standard Panel tabs, in their displayed order.
enum PanelViewTab { diagnostics, completions, syntax, gitDiff, output, terminal }

typedef PanelViewPlacement = ({PanelViewTab tab, bool before});

/// The standard tab body within a group of panel panes.
const panelGroupOriginalPane = 'original';

typedef SidebarViewPlacement = ({String container, bool before});

/// Normalize built-in view location metadata. Layouts predating view movement
/// omit this field and are handled as all views belonging to the Primary Side
/// Bar by [WbSplit].
Map<String, String> normalizeSidebarViewLocations(Object? raw) {
  final locations = <String, String>{};
  if (raw is Map) {
    for (final entry in raw.entries) {
      final id = entry.key;
      final location = entry.value;
      if (id is String &&
          activityBarViewOrder.contains(id) &&
          (location == primarySidebarViewLocation ||
              location == secondarySidebarViewLocation ||
              location == panelSidebarViewLocation)) {
        locations[id] = location as String;
      }
    }
  }
  for (final id in activityBarViewOrder) {
    locations.putIfAbsent(id, () => primarySidebarViewLocation);
  }
  return locations;
}

/// Canonicalize persisted or caller-supplied Activity Bar order metadata.
/// Keep the order of saved views, appending missing IDs in registration order.
/// Only layouts with no valid order use the default launcher order.
List<String> normalizeActivityBarViewOrder(Object? raw) {
  final order = <String>[];
  if (raw is List) {
    for (final item in raw) {
      if (item is String &&
          activityBarViewOrder.contains(item) &&
          !order.contains(item)) {
        order.add(item);
      }
    }
  }
  if (order.isEmpty) return List.of(defaultActivityBarOrder);
  for (final id in activityBarViewOrder) {
    if (!order.contains(id)) order.add(id);
  }
  return order;
}

/// Canonicalize persisted Activity Bar pin metadata. Missing, empty, or wholly
/// invalid values fall back to the built-in set so the bar always has an
/// available view. Returned IDs follow the current view order.
List<String> normalizeActivityBarPinnedViews(
  Object? raw, {
  Object? order,
}) {
  final orderedViews = normalizeActivityBarViewOrder(order);
  if (raw is! List) return orderedViews;

  final requested = <String>{
    for (final item in raw)
      if (item is String && activityBarViewOrder.contains(item)) item,
  };
  if (requested.isEmpty) return orderedViews;
  return orderedViews.where(requested.contains).toList();
}

/// Canonicalize Activity Bar view IDs whose badges are hidden. Unlike pins,
/// an empty disabled set is valid and means that badges are enabled everywhere.
List<String> normalizeActivityBarBadgesDisabled(Object? raw, {Object? order}) {
  final orderedViews = normalizeActivityBarViewOrder(order);
  if (raw is! List) return const [];

  final requested = <String>{
    for (final item in raw)
      if (item is String && activityBarViewOrder.contains(item)) item,
  };
  return orderedViews.where(requested.contains).toList();
}

/// 布局树节点。
sealed class WbNode {
  const WbNode();

  Map<String, Object?> toJson();

  /// 弹性权重（同轴弹性兄弟间瓜分剩余空间的比例份额）。
  /// 叶子与嵌套 split 都有：split 作为弹性子节点参与父级分配。
  abstract double weight;

  static WbNode fromJson(Map<String, Object?> json) {
    switch (json['t']) {
      case 'split':
        return WbSplit.fromJson(json);
      case 'leaf':
        return WbLeaf.fromJson(json);
      default:
        throw const FormatException('未知节点类型');
    }
  }

  /// 深度优先收集所有叶子。
  Iterable<WbLeaf> get leaves sync* {
    final self = this;
    if (self is WbLeaf) {
      yield self;
    } else if (self is WbSplit) {
      for (final c in self.children) {
        yield* c.leaves;
      }
    }
  }

  /// 按区域 id 查找叶子。
  WbLeaf? leafOf(String region) {
    for (final l in leaves) {
      if (l.region == region) return l;
    }
    return null;
  }
}

/// 分支节点：沿 [axis] 排布的若干子节点。
class WbSplit extends WbNode {
  WbSplit({
    required this.axis,
    required List<WbNode> children,
    this.weight = 1,
    this.name,
    this.activityBarLocation,
    this.sideBarPosition,
    this.panelAlignment,
    this.layoutDensity,
    this.activityBarSize,
    this.activityBarAccountsVisible,
    List<String>? activityBarOrder,
    List<String>? activityBarPinned,
    List<String>? activityBarBadgesDisabled,
    Map<String, String>? sidebarViewLocations,
    this.primarySidebarView,
    this.secondarySidebarView,
    this.projectedSidebarInset,
    this.ignoreSidebarWidth = false,
  })  : assert(children.length >= 2, 'split 至少两个子节点'),
        children = List.of(children),
        activityBarOrder = activityBarOrder == null
            ? null
            : normalizeActivityBarViewOrder(activityBarOrder),
        activityBarPinned = activityBarPinned == null
            ? null
            : normalizeActivityBarPinnedViews(
                activityBarPinned,
                order: activityBarOrder,
              ),
        activityBarBadgesDisabled = activityBarBadgesDisabled == null
            ? null
            : normalizeActivityBarBadgesDisabled(
                activityBarBadgesDisabled,
                order: activityBarOrder,
              ),
        sidebarViewLocations = sidebarViewLocations == null
            ? null
            : normalizeSidebarViewLocations(sidebarViewLocations);

  /// Split direction. The root can change orientation when the Panel moves
  /// between horizontal and vertical positions; child identity and weights
  /// remain stable across that transition.
  Axis axis;
  final List<WbNode> children;

  /// Horizontal space carried inside a transient Panel alignment column.
  final ({WbLeaf sidebar, double gap})? projectedSidebarInset;

  /// When a top-aligned Panel hides all editors, side views fill their row.
  final bool ignoreSidebarWidth;

  /// 稳定标识（可选）：调试与测试定位用（分割条 key = wb-div-<左>-<右>）。
  final String? name;

  /// Root-only Activity Bar placement metadata. Null identifies legacy JSON.
  ActivityBarLocation? activityBarLocation;

  /// Root-only Primary Side Bar placement. Null migrates old layouts to Left.
  SideBarPosition? sideBarPosition;

  /// Root-only Panel alignment. Null migrates legacy layouts to Center.
  PanelAlignment? panelAlignment;

  /// Root-only Activity Bar size metadata. Null identifies JSON written before
  /// the size setting was introduced.
  ActivityBarSize? activityBarSize;

  /// The main workbench density. Null keeps the legacy standard presentation.
  WorkbenchLayoutDensity? layoutDensity;

  /// Root-only Accounts global action preference. Null keeps the legacy
  /// default, where Accounts is visible.
  bool? activityBarAccountsVisible;

  /// Root-only Activity Bar view ordering. Null preserves legacy default JSON.
  List<String>? activityBarOrder;

  /// Root-only IDs of pinned Activity Bar views. Null defaults legacy layouts
  /// to all built-in views pinned.
  List<String>? activityBarPinned;

  /// Root-only IDs whose Activity Bar badges are hidden. Null keeps the
  /// default where every view is allowed to show badges.
  List<String>? activityBarBadgesDisabled;

  /// Root-only preference for the Problems panel tab count.
  bool problemsBadgeHidden = false;

  /// Root-only mapping from built-in Activity Bar view IDs to a side bar.
  /// Null identifies a legacy layout where all built-in views are in Primary.
  Map<String, String>? sidebarViewLocations;

  /// Root-only placement of views grouped into a standard Panel tab.
  final Map<String, PanelViewPlacement> panelViewPlacements = {};

  /// Root-only pane proportions within each standard Panel tab.
  final Map<PanelViewTab, Map<String, double>> panelGroupPaneWeights = {};

  /// Root-only collapsed panes within each standard Panel tab.
  final Map<PanelViewTab, Set<String>> panelGroupCollapsedPanes = {};

  Set<String> panelGroupedPaneIds(PanelViewTab tab) => {
        for (final entry in panelViewPlacements.entries)
          if (entry.value.tab == tab) entry.key,
      };

  /// Root-only membership and order for views within a side bar entry.
  final Map<String, SidebarViewPlacement> sidebarViewPlacements = {};

  /// Root-only relative sizes of panes participating in a side bar group.
  final Map<String, double> sidebarGroupPaneWeights = {};

  /// Root-only collapsed panes within side bar groups.
  final Set<String> sidebarGroupCollapsedPanes = {};

  Set<String> get sidebarGroupedPaneIds => {
        ...sidebarViewPlacements.keys,
        for (final placement in sidebarViewPlacements.values) placement.container,
      };

  /// Root-only selected view IDs; null identifies legacy/default selection.
  String? primarySidebarView;
  String? secondarySidebarView;

  @override
  double weight;

  @override
  Map<String, Object?> toJson() => {
        't': 'split',
        'axis': axis == Axis.horizontal ? 'h' : 'v',
        if (weight != 1) 'weight': weight,
        if (name != null) 'name': name,
        if (activityBarLocation != null)
          'activityBarLocation': activityBarLocation!.name,
        if (sideBarPosition != null) 'sideBarPosition': sideBarPosition!.name,
        if (panelAlignment != null) 'panelAlignment': panelAlignment!.name,
        if (layoutDensity != null) 'layoutDensity': layoutDensity!.jsonValue,
        if (activityBarSize != null)
          'activityBarSize': activityBarSize!.jsonValue,
        if (activityBarAccountsVisible != null)
          'activityBarAccountsVisible': activityBarAccountsVisible,
        if (activityBarOrder != null)
          'activityBarOrder': normalizeActivityBarViewOrder(activityBarOrder),
        if (activityBarPinned != null)
          'activityBarPinned': normalizeActivityBarPinnedViews(
            activityBarPinned,
            order: activityBarOrder,
          ),
        if (activityBarBadgesDisabled != null &&
            normalizeActivityBarBadgesDisabled(
              activityBarBadgesDisabled,
              order: activityBarOrder,
            ).isNotEmpty)
          'activityBarBadgesDisabled': normalizeActivityBarBadgesDisabled(
            activityBarBadgesDisabled,
            order: activityBarOrder,
          ),
        if (problemsBadgeHidden) 'problemsBadgeHidden': true,
        if (sidebarViewLocations != null) ...{
          'sidebarViewLocations':
              normalizeSidebarViewLocations(sidebarViewLocations),
          'primarySidebarView': primarySidebarView,
          'secondarySidebarView': secondarySidebarView,
        },
        if (panelViewPlacements.isNotEmpty)
           'panelViewPlacements': {
             for (final entry in panelViewPlacements.entries)
               entry.key: {
                 'tab': entry.value.tab.name,
                 'before': entry.value.before,
               },
          },
        if (panelGroupPaneWeights.isNotEmpty)
          'panelGroupPaneWeights': {
            for (final entry in panelGroupPaneWeights.entries)
              entry.key.name: Map.of(entry.value),
          },
        if (panelGroupCollapsedPanes.isNotEmpty)
          'panelGroupCollapsedPanes': {
            for (final entry in panelGroupCollapsedPanes.entries)
              entry.key.name: entry.value.toList(),
          },
        if (sidebarViewPlacements.isNotEmpty)
          'sidebarViewPlacements': {
            for (final entry in sidebarViewPlacements.entries)
              entry.key: {
                'container': entry.value.container,
                'before': entry.value.before,
              },
          },
        if (sidebarGroupPaneWeights.isNotEmpty)
          'sidebarGroupPaneWeights': Map.of(sidebarGroupPaneWeights),
        if (sidebarGroupCollapsedPanes.isNotEmpty)
          'sidebarGroupCollapsedPanes': sidebarGroupCollapsedPanes.toList(),
        'children': children.map((c) => c.toJson()).toList(),
      };

  factory WbSplit.fromJson(Map<String, Object?> json) {
    final axis = json['axis'] == 'v' ? Axis.vertical : Axis.horizontal;
    final raw = json['children'];
    if (raw is! List || raw.length < 2) {
      throw const FormatException('split 子节点不足');
    }
    final split = WbSplit(
      axis: axis,
      weight: json['weight'] is num ? (json['weight'] as num).toDouble() : 1,
      name: json['name'] is String ? json['name'] as String : null,
      activityBarLocation:
          _activityBarLocationFromJson(json['activityBarLocation']),
      sideBarPosition: SideBarPosition.fromJson(json['sideBarPosition']),
      panelAlignment: PanelAlignment.fromJson(json['panelAlignment']),
      layoutDensity: WorkbenchLayoutDensity.fromJson(json['layoutDensity']),
      activityBarSize: ActivityBarSize.fromJson(json['activityBarSize']),
      activityBarAccountsVisible: json['activityBarAccountsVisible'] is bool
          ? json['activityBarAccountsVisible'] as bool
          : null,
      activityBarOrder: json.containsKey('activityBarOrder')
          ? normalizeActivityBarViewOrder(json['activityBarOrder'])
          : null,
      activityBarPinned: json.containsKey('activityBarPinned')
          ? normalizeActivityBarPinnedViews(
              json['activityBarPinned'],
              order: json['activityBarOrder'],
            )
          : null,
      activityBarBadgesDisabled: json.containsKey('activityBarBadgesDisabled')
          ? normalizeActivityBarBadgesDisabled(
              json['activityBarBadgesDisabled'],
              order: json['activityBarOrder'],
            )
          : null,
      sidebarViewLocations: json.containsKey('sidebarViewLocations')
          ? normalizeSidebarViewLocations(json['sidebarViewLocations'])
          : null,
      primarySidebarView: json['primarySidebarView'] is String
          ? json['primarySidebarView'] as String
          : null,
      secondarySidebarView: json['secondarySidebarView'] is String
          ? json['secondarySidebarView'] as String
          : null,
      children: raw
          .map((e) => WbNode.fromJson((e as Map).cast<String, Object?>()))
          .toList(),
    );
    final placements = json['panelViewPlacements'];
    if (placements is Map) {
      final tabs = PanelViewTab.values.asNameMap();
      for (final entry in placements.entries) {
        final view = entry.key;
        final placement = entry.value;
        if (view is! String ||
            split.sidebarViewLocations?[view] != panelSidebarViewLocation ||
            placement is! Map) {
          continue;
        }
        final tab = tabs[placement['tab']];
        final before = placement['before'];
        if (tab != null && before is bool) {
          split.panelViewPlacements[view] = (tab: tab, before: before);
        }
      }
    }
    split.problemsBadgeHidden = json['problemsBadgeHidden'] == true;
    final panelWeights = json['panelGroupPaneWeights'];
    if (panelWeights is Map) {
      for (final tab in PanelViewTab.values) {
        final group = split.panelGroupedPaneIds(tab);
        final weights = panelWeights[tab.name];
        if (group.isEmpty || weights is! Map) continue;
        final saved = <String, double>{};
        for (final pane in {panelGroupOriginalPane, ...group}) {
          final weight = weights[pane];
          if (weight is num &&
              weight.isFinite &&
              weight > 0 &&
              weight <= activityBarViewOrder.length + 1) {
            saved[pane] = weight.toDouble();
          }
        }
        if (saved.isNotEmpty) split.panelGroupPaneWeights[tab] = saved;
      }
    }
    final panelCollapsed = json['panelGroupCollapsedPanes'];
    if (panelCollapsed is Map) {
      for (final tab in PanelViewTab.values) {
        final group = split.panelGroupedPaneIds(tab);
        final collapsed = panelCollapsed[tab.name];
        if (group.isEmpty || collapsed is! List) continue;
        final panes = {panelGroupOriginalPane, ...group};
        final saved = collapsed.whereType<String>().where(panes.contains).toSet();
        if (saved.isNotEmpty) split.panelGroupCollapsedPanes[tab] = saved;
      }
    }
    final sidebarPlacements = json['sidebarViewPlacements'];
    if (sidebarPlacements is Map) {
      for (final entry in sidebarPlacements.entries) {
        final view = entry.key;
        final placement = entry.value;
        if (view is! String || placement is! Map) continue;
        final location = split.sidebarViewLocations?[view];
        if (location == null || split.panelViewPlacements.containsKey(view)) {
          continue;
        }
        final container = placement['container'];
        final before = placement['before'];
        if (container is String &&
            container != view &&
            split.sidebarViewLocations?[container] == location &&
            !split.panelViewPlacements.containsKey(container) &&
            before is bool) {
          split.sidebarViewPlacements[view] =
              (container: container, before: before);
        }
      }
      final members = split.sidebarViewPlacements.keys.toSet();
      split.sidebarViewPlacements.removeWhere(
        (_, placement) => members.contains(placement.container),
      );
    }
    final sidebarWeights = json['sidebarGroupPaneWeights'];
    if (sidebarWeights is Map) {
      for (final view in split.sidebarGroupedPaneIds) {
        final weight = sidebarWeights[view];
        if (weight is num &&
            weight.isFinite &&
            weight > 0 &&
            weight <= activityBarViewOrder.length) {
          split.sidebarGroupPaneWeights[view] = weight.toDouble();
        }
      }
    }
    final collapsedPanes = json['sidebarGroupCollapsedPanes'];
    if (collapsedPanes is List) {
      final grouped = split.sidebarGroupedPaneIds;
      split.sidebarGroupCollapsedPanes.addAll(
        collapsedPanes.whereType<String>().where(grouped.contains),
      );
    }
    // P05.12 layouts persisted Activity Bar placement but had no size field.
    // Upgrade those root layouts to Default while preserving the existing
    // horizontal bar height; Side receives the new 48 px default width.
    if (json.containsKey('activityBarLocation') &&
        split.activityBarSize == null) {
      split.activityBarSize = ActivityBarSize.defaultSize;
      if (split.activityBarLocation == ActivityBarLocation.side) {
        final activity = split.leafOf('activity');
        if (activity != null) {
          activity.fixedExtent = ActivityBarSize.defaultSize.sideExtentFor(
            split.layoutDensity ?? WorkbenchLayoutDensity.standard,
          );
        }
      }
    }
    return split;
  }
}

ActivityBarLocation? _activityBarLocationFromJson(Object? raw) {
  for (final location in ActivityBarLocation.values) {
    if (location.name == raw) return location;
  }
  return null;
}

extension EditorGroupSpan on WbSplit {
  /// The contiguous editor branches, including a single editor area.
  ({int first, int last})? get editorAreaSpan {
    bool isEditorBranch(WbNode node) => node.leaves.every((leaf) =>
        !leaf.collapsed && !leaf.isFixed && _isEditorGroupRegion(leaf.region));

    final first = children.indexWhere(isEditorBranch);
    final last = children.lastIndexWhere(isEditorBranch);
    if (first < 0) return null;
    if (!children.getRange(first, last + 1).every(isEditorBranch)) return null;
    return (first: first, last: last);
  }

  /// Multiple editor branches share outer sizing while retaining inner sashes.
  ({int first, int last})? get editorGroupSpan {
    final span = editorAreaSpan;
    return span != null && span.first < span.last ? span : null;
  }
}

/// 叶子节点：一个停靠区域。
class WbLeaf extends WbNode {
  WbLeaf({
    required this.region,
    this.fixedExtent,
    this.weight = 1,
    this.minExtent = 0,
    this.collapsed = false,
    this.lastWeight,
    this.preferredWidth,
  })  : assert(weight >= 0),
        assert(fixedExtent == null || fixedExtent > 0),
        assert(!collapsed || lastWeight != null || fixedExtent == null,
            '可折叠叶子须记住折叠前权重');

  /// 区域 id（workbench 约定：activity / sidebar / editor / panel …）。
  final String region;

  /// 固定像素宽度（主轴方向）。非 null 时该叶子不参与拖拽与权重分配。
  double? fixedExtent;

  /// 弹性权重（同轴兄弟间瓜分剩余空间的比例份额）。
  @override
  double weight;

  /// 主轴最小像素尺寸（拖拽钳制下限）。
  double minExtent;

  /// 是否折叠（渲染为 0 尺寸）。
  bool collapsed;

  /// 折叠前的权重，恢复时还原。
  double? lastWeight;

  /// Remembered Primary Side Bar width. Zero requests the startup default;
  /// null preserves the proportional sizing of existing layout files.
  double? preferredWidth;
  double? _startupWidth;

  double? get effectivePreferredWidth =>
      preferredWidth == 0 ? _startupWidth : preferredWidth;

  /// Measure a fresh sidebar once without dirtying the persisted layout.
  void initializePreferredWidth(double windowWidth) {
    if (preferredWidth == 0 && _startupWidth == null && windowWidth > 0) {
      _startupWidth = math.max(
        minExtent,
        math.min(300.0, (windowWidth / 4).floorToDouble()),
      );
    }
  }

  bool get isFixed => fixedExtent != null;

  @override
  Map<String, Object?> toJson() => {
        't': 'leaf',
        'region': region,
        if (fixedExtent != null) 'fixed': fixedExtent,
        'weight': weight,
        if (minExtent != 0) 'min': minExtent,
        if (collapsed) 'collapsed': true,
        if (lastWeight != null) 'last': lastWeight,
        if (preferredWidth != null) 'preferredWidth': preferredWidth,
      };

  factory WbLeaf.fromJson(Map<String, Object?> json) {
    final region = json['region'];
    if (region is! String || region.isEmpty) {
      throw const FormatException('leaf 缺少 region');
    }
    var minimum = _toDouble(json['min']) ?? 0;
    if (region == 'panel' && minimum == _legacyDefaultPanelMinimumExtent) {
      minimum = panelMinimumHeight;
    } else if (_isEditorGroupRegion(region) &&
        minimum == _legacyDefaultEditorMinimumExtent) {
      minimum = editorGroupMinimumWidth;
    }
    final preferredWidth = _toDouble(json['preferredWidth']);
    return WbLeaf(
      region: region,
      fixedExtent: _toDouble(json['fixed']),
      weight: _toDouble(json['weight']) ?? 1,
      minExtent: minimum,
      collapsed: json['collapsed'] == true,
      lastWeight: _toDouble(json['last']),
      preferredWidth: region == 'sidebar' &&
              preferredWidth != null &&
              preferredWidth.isFinite &&
              preferredWidth >= 0
          ? preferredWidth
          : null,
    );
  }
}

double? _toDouble(Object? v) => v is num ? v.toDouble() : null;

/// W1 默认布局（对标 VS Code 五大区）：
///
/// ```
/// vertical: [
///   horizontal: [
///     activity(48px 固定), sidebar(弹性), editor(弹性),
///     secondarySidebar(弹性, 默认折叠),
///   ],
///   panel(弹性, 默认折叠, 可折叠)
/// ]
/// ```
/// 标题栏与状态栏在网格之外（不可拖拽调尺寸）。
WbSplit defaultLayout() => WbSplit(
      axis: Axis.vertical,
      activityBarLocation: ActivityBarLocation.side,
      activityBarSize: ActivityBarSize.defaultSize,
      children: [
        WbSplit(
          axis: Axis.horizontal,
          weight: 0.7,
          name: 'main-row',
          children: [
            WbLeaf(region: 'activity', fixedExtent: 48),
            WbLeaf(
              region: 'sidebar',
              weight: 0.24,
              minExtent: 170,
              preferredWidth: 0,
            ),
            WbLeaf(
              region: 'editor',
              weight: 0.76,
              minExtent: editorGroupMinimumWidth,
            ),
            WbLeaf(
              region: 'secondarySidebar',
              weight: 0.26,
              minExtent: 170,
              collapsed: true,
              lastWeight: 0.26,
            ),
          ],
        ),
        WbLeaf(
          region: 'panel',
          weight: 0.3,
          minExtent: panelMinimumHeight,
          collapsed: true,
          lastWeight: 0.3,
        ),
      ],
    );

/// 拖拽分割条：把 [index] 与 [index+1] 两个相邻叶子之间的分界移动 [deltaPx]
/// 像素（主轴方向），其余兄弟像素尺寸保持不变。
///
/// [extents] 为全部子节点当前主轴像素（与 split.children 一一对应），
/// [minExtents] 为各叶子像素下限（固定叶子传自身 fixedExtent 即可，函数不触碰）。
/// 返回调整后的全部像素；非法输入（索引越界/长度不符）原样返回。
List<double> moveDivider({
  required List<double> extents,
  required List<double> minExtents,
  required int index,
  required double deltaPx,
}) {
  if (index < 0 || index + 1 >= extents.length) return extents;
  if (extents.length != minExtents.length) return extents;
  final out = List<double>.of(extents);
  final a = out[index];
  final b = out[index + 1];
  final minA = minExtents[index];
  final minB = minExtents[index + 1];
  // 无合法区间（两叶最小尺寸之和超过两叶总和）：不动
  if (minA > a + b - minB) return out;
  // 钳制：a 不低于 minA，同时 b 不得被压破 minB
  final newA = (a + deltaPx).clamp(minA, a + b - minB);
  out[index] = newA;
  out[index + 1] = a + b - newA;
  return out;
}

/// Redistribute extents in place. The target receives space from the
/// trailing eligible siblings first, without shrinking a view below its
/// minimum. Returns whether enough room was available to change the target.
bool redistributeSplitExtent({
  required List<double> extents,
  required List<double> minimums,
  required List<bool> fixed,
  required int index,
  required double delta,
  Iterable<int>? donorOrder,
}) {
  if (index < 0 || index >= extents.length || fixed[index]) return false;

  final smallestDelta = math.min(0.0, minimums[index] - extents[index]);
  var remaining = math.max(smallestDelta, delta);
  var applied = 0.0;
  final order = donorOrder ??
      Iterable<int>.generate(extents.length, (i) => extents.length - 1 - i);
  for (final i in order) {
    if (remaining.abs() <= 1e-8) break;
    if (i == index || fixed[i]) continue;
    final available = math.max(0.0, extents[i] - minimums[i]);
    final adjustment = math.min(available, remaining);
    extents[i] -= adjustment;
    remaining -= adjustment;
    applied += adjustment;
  }
  if (applied.abs() <= 1e-8) return false;
  extents[index] += applied;
  return true;
}

/// 把主轴像素列表换算回弹性权重（固定叶子按 0 处理，不参与权重）。
///
/// [fixed] 标记对应位置是否固定叶子。总和归一后写回各叶子。
List<double> extentsToWeights(List<double> extents, List<bool> fixed) {
  var flexTotal = 0.0;
  for (var i = 0; i < extents.length; i++) {
    if (!fixed[i]) flexTotal += extents[i];
  }
  if (flexTotal <= 0) return List.filled(extents.length, 0.0);
  return List.generate(extents.length, (i) {
    if (fixed[i]) return 0.0;
    return extents[i] / flexTotal;
  });
}

/// 节点在主轴上是否为弹性（参与权重分配）：
/// 固定/折叠叶子否；嵌套 split 总是弹性（W1 无折叠分支）。
bool isFlexibleNode(WbNode node) {
  return !isCollapsedNode(node) && (node is! WbLeaf || !node.isFixed);
}

/// The two leaves in a horizontal Activity Bar placement share the primary
/// sidebar's outer column. A collapsed sidebar makes the whole column absent
/// while the Activity Bar's configured placement remains in the saved tree.
bool isCollapsedNode(WbNode node) {
  if (node is WbLeaf) return node.collapsed;
  final split = node as WbSplit;
  if (split.axis != Axis.vertical) return false;
  return switch (split.children) {
    [WbLeaf(region: 'activity'), WbLeaf(region: 'sidebar', collapsed: true)] ||
    [WbLeaf(region: 'sidebar', collapsed: true), WbLeaf(region: 'activity')] =>
      true,
    _ => false,
  };
}

/// 节点沿 [axis] 的最小像素尺寸。
///
/// 叶子沿当前方向使用自身下限；Panel 另有 Code-OSS 的宽/高下限。
/// 同轴 split 的下限为子项之和及其分割条占位，正交 split 取子项最大值。
double nodeMinExtent(WbNode node, Axis axis) {
  if (isCollapsedNode(node)) return 0;
  final self = node;
  if (self is WbLeaf) {
    final minimum = self.isFixed ? self.fixedExtent! : self.minExtent;
    final nonNegativeMinimum = math.max(0.0, minimum).toDouble();
    if (!self.isFixed &&
        nonNegativeMinimum > 0 &&
        _isEditorGroupRegion(self.region) &&
        axis == Axis.vertical) {
      return editorGroupMinimumHeight;
    }
    if (self.region == 'panel') {
      final panelMinimum =
          axis == Axis.horizontal ? panelMinimumWidth : panelMinimumHeight;
      return math.max(nonNegativeMinimum, panelMinimum).toDouble();
    }
    return nonNegativeMinimum;
  }
  final split = self as WbSplit; // sealed 层级：非叶必为 split
  final childMinimums = [
    for (final child in split.children) nodeMinExtent(child, axis),
  ];
  if (split.axis != axis) {
    var maximum = 0.0;
    for (final minimum in childMinimums) {
      if (minimum > maximum) maximum = minimum;
    }
    return maximum;
  }

  var sum = childMinimums.fold(0.0, (total, minimum) => total + minimum);
  for (var i = 1; i < split.children.length; i++) {
    if (isFlexibleNode(split.children[i - 1]) &&
        isFlexibleNode(split.children[i])) {
      sum += workbenchDividerThickness;
    }
  }
  return sum;
}

/// Finds the Primary Side Bar whose width occupies this horizontal slot.
/// A top/bottom Activity Bar shares the side bar's column width.
WbLeaf? sidebarWidthOwner(WbNode node) => switch (node) {
      WbLeaf(region: 'sidebar', preferredWidth: != null) => node,
      WbSplit(axis: Axis.vertical, children: [
        WbLeaf(region: 'activity'),
        WbLeaf(region: 'sidebar', preferredWidth: != null) && final sidebar,
      ]) ||
      WbSplit(axis: Axis.vertical, children: [
        WbLeaf(region: 'sidebar', preferredWidth: != null) && final sidebar,
        WbLeaf(region: 'activity'),
      ]) => sidebar,
      _ => null,
    };

extension WbSplitLayout on WbSplit {
  ({int index, WbLeaf sidebar, double? embeddedMinimum, double gap})?
      _sidebarWidthSlot(List<int> flexible) {
    if (axis != Axis.horizontal || ignoreSidebarWidth || flexible.length < 2) {
      return null;
    }
    for (final index in flexible) {
      final child = children[index];
      if (sidebarWidthOwner(child) case final sidebar?
          when (sidebar.effectivePreferredWidth ?? 0) > 0) {
        return (index: index, sidebar: sidebar, embeddedMinimum: null, gap: 0);
      }
      if (child case WbSplit(projectedSidebarInset: final inset?)) {
        return (
          index: index,
          sidebar: inset.sidebar,
          embeddedMinimum: nodeMinExtent(inset.sidebar, axis) + inset.gap,
          gap: inset.gap,
        );
      }
    }
    return null;
  }

  /// 按当前模型把 [totalExtent] 主轴像素分配给各子节点。
  /// 最小值可满足时先保障下限，再按权重分配剩余；空间不足时按下限比例压缩。
  /// 该计算只影响当前几何，不会改写保存的权重。
  List<double> extentsFor(double totalExtent) {
    final extents = List<double>.filled(children.length, 0);
    if (totalExtent <= 0) return extents;

    final visibleIndices = <int>[];
    final minima = List<double>.filled(children.length, 0);
    var minimumTotal = 0.0;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      if (isCollapsedNode(child)) continue;
      visibleIndices.add(i);
      final minimum = nodeMinExtent(child, axis);
      minima[i] = minimum;
      minimumTotal += minimum;
    }

    if (minimumTotal > totalExtent) {
      // No layout can satisfy every minimum in this viewport. Compress the
      // minima proportionally, without changing the user's stored weights.
      for (final i in visibleIndices) {
        extents[i] = totalExtent * minima[i] / minimumTotal;
      }
      return extents;
    }

    final flexibleIndices = <int>[];
    var fixedUsed = 0.0;
    for (final i in visibleIndices) {
      final child = children[i];
      if (child case WbLeaf(isFixed: true)) {
        extents[i] = child.fixedExtent!;
        fixedUsed += child.fixedExtent!;
      } else {
        flexibleIndices.add(i);
      }
    }

    if (_sidebarWidthSlot(flexibleIndices) case final slot?) {
      final i = slot.index;
      final min = slot.embeddedMinimum ?? minima[i];
      final preferred = slot.sidebar.effectivePreferredWidth! + slot.gap;
      final max = min + math.max(0.0, totalExtent - minimumTotal);
      extents[i] = preferred.clamp(min, max).toDouble();
      fixedUsed += extents[i];
      if (slot.embeddedMinimum == null) {
        flexibleIndices.remove(i);
      } else {
        minima[i] = math.max(0.0, minima[i] - min);
      }
    }

    final flexibleNodes = [for (final i in flexibleIndices) children[i]];
    final flexibleMinimums = [for (final i in flexibleIndices) minima[i]];
    final flexibleExtents = _allocateWeightedWithMinimums(
      nodes: flexibleNodes,
      minimums: flexibleMinimums,
      available: math.max(0.0, totalExtent - fixedUsed).toDouble(),
    );
    for (var i = 0; i < flexibleIndices.length; i++) {
      extents[flexibleIndices[i]] += flexibleExtents[i];
    }
    return extents;
  }

  /// 该 split 的各子节点最小主轴像素。
  List<double> minsFor() => children
      .map((child) => nodeMinExtent(child, axis))
      .toList(growable: false);

  /// 拖拽第 [index] 个分割条移动 [deltaPx] 像素（该 split 主轴总长 [totalExtent]）。
  /// 就地更新弹性子节点的权重，其余兄弟像素保持不变。
  void applyDrag(int index, double deltaPx, double totalExtent) {
    if (totalExtent <= 0) return;
    final extents = extentsFor(totalExtent);
    final moved = moveDivider(
        extents: extents,
        minExtents: minsFor(),
        index: index,
        deltaPx: deltaPx);
    if (moved.length != extents.length) return;
    if (List.generate(extents.length, (i) => moved[i] == extents[i])
        .every((unchanged) => unchanged)) {
      return;
    }
    applyChildExtents(moved);
  }

  /// Resize a child using the currently allocated extent.
  bool resizeChild(int index, double delta, double totalExtent) {
    final extents = extentsFor(totalExtent);
    if (!redistributeSplitExtent(
      extents: extents,
      minimums: minsFor(),
      fixed: [for (final child in children) !isFlexibleNode(child)],
      index: index,
      delta: delta,
    )) {
      return false;
    }
    applyChildExtents(extents);
    return true;
  }

  void applyChildExtents(List<double> extents) {
    final fixed = [for (final child in children) !isFlexibleNode(child)];
    var weightedExtents = extents;
    if (_sidebarWidthSlot([
      for (var i = 0; i < fixed.length; i++)
        if (!fixed[i]) i,
    ]) case final slot?) {
      final index = slot.index;
      if (slot.embeddedMinimum case final minimum?) {
        final weightedMinimum = nodeMinExtent(children[index], axis) - minimum;
        final reserve = math.min(
          slot.sidebar.effectivePreferredWidth! + slot.gap,
          math.max(0.0, extents[index] - weightedMinimum),
        );
        weightedExtents = [...extents]..[index] -= reserve;
      } else {
        final total = extents.fold(0.0, (sum, extent) => sum + extent);
        final before = extentsFor(total)[index];
        if ((extents[index] - before).abs() > 1e-6) {
          slot.sidebar.preferredWidth = extents[index];
        }
        fixed[index] = true;
      }
    }
    // A projected split can share its children with a larger saved split.
    // Keep the resized subset's total share when writing back its weights.
    var totalWeight = 0.0;
    for (var i = 0; i < children.length; i++) {
      if (!fixed[i]) totalWeight += children[i].weight;
    }
    final scale = totalWeight > 0 ? totalWeight : 1.0;
    final weights = extentsToWeights(weightedExtents, fixed);
    for (var i = 0; i < children.length; i++) {
      if (!fixed[i]) children[i].weight = weights[i] * scale;
    }
  }

  /// Resize the preferred child at [index] or [index + 1], or balance the pair
  /// when neither has a preferred extent.
  /// Other siblings keep their current pixel extents. Returns whether the
  /// persisted weights changed.
  bool resetDivider(int index, double totalExtent,
      {double? preferredExtent, bool preferSecond = false}) {
    if (totalExtent <= 0 || index < 0 || index + 1 >= children.length) {
      return false;
    }
    if (!isFlexibleNode(children[index]) ||
        !isFlexibleNode(children[index + 1])) {
      return false;
    }

    final current = extentsFor(totalExtent);
    final pairExtent = current[index] + current[index + 1];
    final minFirst = nodeMinExtent(children[index], axis);
    final minSecond = nodeMinExtent(children[index + 1], axis);
    if (pairExtent < minFirst + minSecond) return false;

    final target = preferredExtent == null
        ? pairExtent / 2
        : preferSecond
            ? pairExtent - preferredExtent
            : preferredExtent;
    final firstExtent =
        target.clamp(minFirst, pairExtent - minSecond).toDouble();
    final secondExtent = pairExtent - firstExtent;
    if (firstExtent == current[index] && secondExtent == current[index + 1]) {
      return false;
    }

    final reset = List<double>.of(current)
      ..[index] = firstExtent
      ..[index + 1] = secondExtent;
    applyChildExtents(reset);
    return true;
  }
}

List<double> _allocateWeightedWithMinimums({
  required List<WbNode> nodes,
  required List<double> minimums,
  required double available,
}) {
  final extents = List<double>.filled(nodes.length, 0);
  var active = List<int>.generate(nodes.length, (index) => index);
  var remaining = available;

  while (active.isNotEmpty) {
    var weightTotal = 0.0;
    for (final i in active) {
      weightTotal += math.max(0.0, nodes[i].weight).toDouble();
    }
    final equalWeights = weightTotal <= 0;
    final proposed = <int, double>{};
    final belowMinimum = <int>[];
    for (final i in active) {
      final weight =
          equalWeights ? 1.0 : math.max(0.0, nodes[i].weight).toDouble();
      final proposal =
          remaining * weight / (equalWeights ? active.length : weightTotal);
      proposed[i] = proposal;
      if (proposal + 1e-9 < minimums[i]) belowMinimum.add(i);
    }

    if (belowMinimum.isEmpty) {
      for (final i in active) {
        extents[i] = proposed[i]!;
      }
      break;
    }

    for (final i in belowMinimum) {
      extents[i] = minimums[i];
      remaining -= minimums[i];
    }
    remaining = math.max(0.0, remaining).toDouble();
    active = active.where((i) => !belowMinimum.contains(i)).toList();
  }

  return extents;
}

/// 树结构变更原语（W2-2 编辑器组拆分）：叶子分裂与摘除。
extension WbSplitTreeOps on WbSplit {
  /// 定位 region 叶子的直接父 split（含 this 自身）。
  WbSplit? parentSplitOf(String region) {
    WbSplit? walk(WbSplit node) {
      for (final c in node.children) {
        final leaf = c;
        if (leaf is WbLeaf && leaf.region == region) return node;
        final split = c;
        if (split is WbSplit) {
          final found = walk(split);
          if (found != null) return found;
        }
      }
      return null;
    }

    return walk(this);
  }

  /// 把 [region] 叶子替换为 [axis] 方向的嵌套分割，并按需将新叶子放在
  /// 原叶子之前。权重由 [newWeight] 与剩余部分组成；返回新叶子，非法区域返回 null。
  WbLeaf? splitLeaf(
    String region,
    String newRegion,
    Axis axis, {
    double newWeight = 0.5,
    bool insertBefore = false,
    String? splitName,
  }) {
    if (region == newRegion) return null;
    if (leafOf(newRegion) != null || leafOf(region) == null) return null;
    final parent = parentSplitOf(region);
    if (parent == null) return null;
    final index =
        parent.children.indexWhere((c) => c is WbLeaf && c.region == region);
    if (index < 0) return null;
    final original = parent.children[index] as WbLeaf;
    final outerWeight = original.weight;
    final fresh = WbLeaf(
      region: newRegion,
      weight: newWeight,
      minExtent: original.minExtent,
    );
    original.weight = 1 - newWeight;
    parent.children[index] = WbSplit(
      axis: axis,
      weight: outerWeight,
      name: splitName,
      children: insertBefore ? [fresh, original] : [original, fresh],
    );
    return fresh;
  }

  /// 摘除 [region] 叶子；若父 split 因此只剩一个子节点，则用该子节点把父
  /// split 从树中折叠掉（权重沿用父 split 的）。
  /// 根的直接子节点不在可摘除范围（摘除会使根失效），返回 false。
  bool removeLeaf(String region) {
    if (children.any((c) => c is WbLeaf && c.region == region)) {
      return false; // 根的直接子节点不可摘除
    }
    return _removeLeaf(this, region);
  }

  bool _removeLeaf(WbSplit node, String region) {
    for (var i = 0; i < node.children.length; i++) {
      final c = node.children[i];
      final split = c;
      if (split is! WbSplit) continue;
      final idx = split.children
          .indexWhere((ch) => ch is WbLeaf && ch.region == region);
      if (idx >= 0) {
        split.children.removeAt(idx);
        _collapseIfSingleton(node, i, split);
        return true;
      }
      if (_removeLeaf(split, region)) {
        _collapseIfSingleton(node, i, split);
        return true;
      }
    }
    return false;
  }

  /// split 只剩一个子节点时折叠：唯一子顶替其位置并沿用其权重。
  void _collapseIfSingleton(WbSplit node, int i, WbSplit split) {
    if (split.children.length == 1) {
      final remaining = split.children[0];
      remaining.weight = split.weight;
      node.children[i] = remaining;
    }
  }
}
