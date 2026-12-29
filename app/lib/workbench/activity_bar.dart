/// 活动栏（VS Code 最左列图标条，docs/09 W1）。
///
/// 提供内置视图项及 Accounts/Manage 全局动作。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show PointerDownEvent, kSecondaryMouseButton;
import 'package:flutter/services.dart';

import 'activity_bar_badges.dart';
import 'commands.dart';
import 'layout_model.dart';
import 'product_icon_theme.dart';
import 'product_icons.dart';
import 'workbench_color_customizations.dart' show ModernActivityBarColors;
import 'workbench_colors.dart';
import '../theme/workbench_typography.dart';

/// A built-in view dragged from an Activity Bar item.
class ActivityBarViewDrag {
  const ActivityBarViewDrag(this.view);

  final String view;
}

/// An entire built-in container dragged from a title entry.
class BuiltinViewContainerDrag {
  const BuiltinViewContainerDrag(this.view, this.sourceLocation);

  final String view;
  final String sourceLocation;
}

class ActivityBar extends StatefulWidget {
  const ActivityBar({
    super.key,
    required this.activeView,
    required this.sidebarCollapsed,
    required this.onSelectView,
    this.applicationMenu,
    this.axis = Axis.vertical,
    this.size = ActivityBarSize.defaultSize,
    this.layoutDensity = WorkbenchLayoutDensity.standard,
    this.modernColors,
    this.order = defaultActivityBarOrder,
    this.pinnedViews = defaultActivityBarOrder,
    this.excludedViews = const [],
    this.badges = const {},
    this.badgeDisabledViews = const [],
    this.accountsVisible = true,
    this.onSizeChanged,
    this.onOrderChanged,
    this.onContainerDrop,
    this.onPinnedViewsChanged,
    this.onBadgeDisabledViewsChanged,
    this.onAccountsVisibilityChanged,
    this.onManageCommand,
  });

  /// 当前侧栏视图；侧栏折叠时仍保留上次视图。
  final String activeView;
  final bool sidebarCollapsed;
  final Axis axis;
  final ActivityBarSize size;
  final WorkbenchLayoutDensity layoutDensity;
  final ModernActivityBarColors? modernColors;
  final List<String> order;
  final List<String> pinnedViews;

  /// Views whose launchers are provided by another workbench area.
  final List<String> excludedViews;
  final Map<String, ActivityBarBadge> badges;
  final List<String> badgeDisabledViews;
  final bool accountsVisible;

  /// 点击图标：切换视图；重复点当前视图则折叠/展开侧栏。
  final ValueChanged<String> onSelectView;
  final Widget? applicationMenu;

  /// Changes the selected Activity Bar size from its side-position menu.
  final ValueChanged<ActivityBarSize>? onSizeChanged;

  /// Changes the order of two existing view actions by drag-and-drop.
  final ValueChanged<List<String>>? onOrderChanged;

  /// Moves an incoming container with its launcher order.
  final void Function(BuiltinViewContainerDrag drag, List<String> order)?
      onContainerDrop;

  /// Changes the set of pinned view actions.
  final ValueChanged<List<String>>? onPinnedViewsChanged;

  /// Changes the set of views whose provider badges are hidden.
  final ValueChanged<List<String>>? onBadgeDisabledViewsChanged;

  /// Changes the Accounts global action visibility preference.
  final ValueChanged<bool>? onAccountsVisibilityChanged;

  /// Dispatches one currently registered Manage action.
  final ValueChanged<String>? onManageCommand;

  /// Moves focus to the current view without activating or toggling it.
  static void focusCurrentView(GlobalKey key) {
    if (key.currentState case final _ActivityBarState state) {
      state._focusCurrentView();
    }
  }

  @override
  State<ActivityBar> createState() => _ActivityBarState();
}

class _ActivityBarState extends State<ActivityBar> {
  static const _viewLabels = {
    'explorer': '资源管理器',
    'search': '搜索',
    'outline': '大纲',
    'git': '源代码管理',
  };
  static const _viewNames = {
    'explorer': 'Explorer',
    'search': 'Search',
    'outline': 'Outline',
    'git': 'Source Control',
  };
  MenuStyle get _menuStyle => WorkbenchColors.of(context).popupStyle(
        const MenuStyle(
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
          minimumSize: WidgetStatePropertyAll(Size(190, 0)),
        ),
      );

  ButtonStyle get _menuItemStyle => WorkbenchColors.of(context).popupItemStyle(
        const ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(190, 34)),
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
          visualDensity: VisualDensity.compact,
          textStyle: WidgetStatePropertyAll(TextStyle(fontSize: WorkbenchFontSizes.base)),
        ),
      );

  final MenuController _menuController = MenuController();
  final MenuController _accountsMenuController = MenuController();
  final MenuController _manageMenuController = MenuController();
  final GlobalKey _accountsItemKey =
      GlobalKey(debugLabel: 'Activity Bar Accounts action');
  bool _accountsMenuContextOnly = false;

  late final Map<String, GlobalKey> _viewItemKeys = {
    for (final id in activityBarViewOrder)
      id: GlobalKey(debugLabel: 'Activity Bar $id drop target'),
  };

  late final Map<String, MenuController> _itemMenuControllers = {
    for (final id in activityBarViewOrder) id: MenuController(),
  };

  late final List<FocusNode> _viewFocusNodes = List.generate(
    activityBarViewOrder.length,
    (index) =>
        FocusNode(debugLabel: 'Activity Bar ${activityBarViewOrder[index]}'),
  );
  late final Map<String, FocusNode> _globalActionFocusNodes = {
    'accounts': FocusNode(debugLabel: 'Activity Bar Accounts'),
    'manage': FocusNode(debugLabel: 'Activity Bar Manage'),
  };

  @override
  void dispose() {
    for (final node in _viewFocusNodes) {
      node.dispose();
    }
    for (final node in _globalActionFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  Widget _viewItem({required String id}) {
    final focusIndex = activityBarViewOrder.indexOf(id);
    final icon = ProductIcons.workbenchViewIds[id]!;
    final badge =
        _visibleBadgesDisabled.contains(id) ? null : widget.badges[id];
    final label = _viewLabels[id]!;
    final itemLabel = badge == null || !badge.hasVisibleContent
        ? label
        : '$label, ${badge.accessibleDescription}';
    final item = _Item(
      icon: icon,
      modernColors: widget.modernColors,
      tooltip: itemLabel,
      active: !widget.sidebarCollapsed && widget.activeView == id,
      badge: badge,
      focusNode: _viewFocusNodes[focusIndex],
      horizontal: widget.axis == Axis.horizontal,
      itemExtent: widget.size.itemExtentFor(widget.layoutDensity),
      iconSize: widget.axis == Axis.vertical ? widget.size.iconSize : 16,
      onFocusChange: (_) => setState(() {}),
      onKeyEvent: (node, event) => _handleViewKey(id, event),
      onTap: () => widget.onSelectView(id),
    );

    final pinnedViews = _pinnedViewOrder;
    final isPinned = pinnedViews.contains(id);
    final canTogglePin = widget.onPinnedViewsChanged != null &&
        (!isPinned || pinnedViews.length > 1);
    final disabledBadges = _visibleBadgesDisabled;
    final badgeIsHidden = disabledBadges.contains(id);
    final itemMenu = MenuAnchor(
      key: ValueKey('activity-bar-item-menu-anchor-$id'),
      controller: _itemMenuControllers[id],
      style: _menuStyle,
      menuChildren: [
        MenuItemButton(
          key: ValueKey('activity-bar-item-pin-$id'),
          style: _menuItemStyle,
          onPressed: canTogglePin ? () => _togglePinnedView(id) : null,
          child: Text('${isPinned ? 'Hide' : 'Keep'} ${_viewNames[id]}'),
        ),
        MenuItemButton(
          key: ValueKey('activity-bar-item-badge-$id'),
          style: _menuItemStyle,
          onPressed: widget.onBadgeDisabledViewsChanged == null
              ? null
              : () => _toggleBadge(id),
          child: Text('${badgeIsHidden ? 'Show' : 'Hide'} Badge'),
        ),
      ],
      child: item,
    );

    return DragTarget<ActivityBarViewDrag>(
      onWillAcceptWithDetails: (details) =>
          widget.onOrderChanged != null &&
          details.data.view != id &&
          _visibleViewOrder.contains(details.data.view),
      onAcceptWithDetails: (details) => _handleViewDrop(
        draggedId: details.data.view,
        targetId: id,
        globalPosition: details.offset,
      ),
      builder: (context, candidates, rejected) =>
          Draggable<ActivityBarViewDrag>(
        data: ActivityBarViewDrag(id),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        maxSimultaneousDrags: widget.onOrderChanged == null ? 0 : 1,
        feedback: ProductIconThemeScope(
          theme: ProductIconThemeScope.of(context),
          child: Material(
            color: Colors.transparent,
            child: ProductIcon(
              icon,
              size: widget.axis == Axis.vertical ? widget.size.iconSize : 16,
              color: Colors.white,
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: item),
        child: SizedBox(key: _viewItemKeys[id], child: itemMenu),
      ),
    );
  }

  List<String> get _pinnedViewOrder => normalizeActivityBarPinnedViews(
        widget.pinnedViews,
        order: widget.order,
      );

  List<String> get _visibleBadgesDisabled => normalizeActivityBarBadgesDisabled(
        widget.badgeDisabledViews,
        order: widget.order,
      );

  Iterable<String> get _availableViewOrder =>
      normalizeActivityBarViewOrder(widget.order)
          .where((id) => !widget.excludedViews.contains(id));

  List<String> get _visibleViewOrder {
    final pinned = _pinnedViewOrder.toSet();
    return _availableViewOrder
        .where((id) => pinned.contains(id) || id == widget.activeView)
        .toList();
  }

  void _focusCurrentView() {
    final visible = _visibleViewOrder;
    final view = visible.contains(widget.activeView)
        ? widget.activeView
        : visible.firstOrNull;
    if (view == null) return;
    _viewFocusNodes[activityBarViewOrder.indexOf(view)].requestFocus();
  }

  void _togglePinnedView(String id) {
    final pinned = _pinnedViewOrder;
    final next = List<String>.of(pinned);
    if (pinned.contains(id)) {
      if (pinned.length <= 1) return;
      next.remove(id);
    } else {
      next.add(id);
    }
    widget.onPinnedViewsChanged?.call(
      normalizeActivityBarPinnedViews(next, order: widget.order),
    );
  }

  void _toggleBadge(String id) {
    final disabled = _visibleBadgesDisabled;
    if (disabled.contains(id)) {
      disabled.remove(id);
    } else {
      disabled.add(id);
    }
    widget.onBadgeDisabledViewsChanged?.call(
      normalizeActivityBarBadgesDisabled(disabled, order: widget.order),
    );
  }

  void _handleContextMenuPointerDown(
    PointerDownEvent event, {
    required MenuController barController,
    required BuildContext barContext,
  }) {
    if ((event.buttons & kSecondaryMouseButton) == 0) return;

    final horizontal = widget.axis == Axis.horizontal;
    for (final id in _visibleViewOrder) {
      final renderObject =
          _viewItemKeys[id]?.currentContext?.findRenderObject();
      if (renderObject is! RenderBox) continue;
      final localPosition = renderObject.globalToLocal(event.position);
      if (!(Offset.zero & renderObject.size).contains(localPosition)) continue;

      final itemMenuWidth = horizontal
          ? (renderObject.size.width < 48 ? renderObject.size.width : 48.0)
          : renderObject.size.width;
      final itemMenuRect = Rect.fromLTWH(
        horizontal ? (renderObject.size.width - itemMenuWidth) / 2 : 0,
        0,
        itemMenuWidth,
        renderObject.size.height,
      );
      if (!itemMenuRect.contains(localPosition)) continue;

      _itemMenuControllers[id]!.open(position: localPosition);
      return;
    }

    if (widget.accountsVisible) {
      final accountsRenderObject =
          _accountsItemKey.currentContext?.findRenderObject();
      if (accountsRenderObject is RenderBox) {
        final localPosition =
            accountsRenderObject.globalToLocal(event.position);
        if ((Offset.zero & accountsRenderObject.size).contains(localPosition)) {
          _accountsMenuContextOnly = true;
          _accountsMenuController.open(position: localPosition);
          return;
        }
      }
    }

    final renderObject = barContext.findRenderObject();
    if (renderObject is RenderBox) {
      barController.open(
        position: renderObject.globalToLocal(event.position),
      );
    } else {
      barController.open();
    }
  }

  void _handleViewDrop({
    required String draggedId,
    required String targetId,
    required Offset globalPosition,
  }) {
    if (draggedId == targetId || widget.onOrderChanged == null) return;

    final order = normalizeActivityBarViewOrder(widget.order);
    if (!order.contains(draggedId) || !order.contains(targetId)) return;

    final targetRenderObject =
        _viewItemKeys[targetId]?.currentContext?.findRenderObject();
    if (targetRenderObject is! RenderBox) return;

    final local = targetRenderObject.globalToLocal(globalPosition);
    final reordered = _insertView(
      order,
      draggedId,
      anchor: (
        view: targetId,
        after: _isAfterCenter(targetRenderObject, local)
      ),
    );
    if (!listEquals(order, reordered)) {
      widget.onOrderChanged!(List.unmodifiable(reordered));
    }
  }

  bool _isAfterCenter(RenderBox item, Offset local) =>
      widget.axis == Axis.vertical
          ? local.dy >= item.size.height / 2
          : local.dx >= item.size.width / 2;

  List<String> _insertView(
    List<String> order,
    String view, {
    ({String view, bool after})? anchor,
  }) {
    final reordered = List<String>.of(order)..remove(view);
    final index = anchor == null
        ? reordered.length
        : reordered.indexOf(anchor.view) + (anchor.after ? 1 : 0);
    return reordered..insert(index, view);
  }

  ({String view, bool after})? _containerDropAnchor(Offset globalPosition) {
    for (final view in _visibleViewOrder) {
      final item = _viewItemKeys[view]?.currentContext?.findRenderObject();
      if (item is! RenderBox || !item.hasSize) continue;
      final local = item.globalToLocal(globalPosition);
      if ((Offset.zero & item.size).contains(local)) {
        return (view: view, after: _isAfterCenter(item, local));
      }
    }
    return null;
  }

  Widget _buildContainerDropTarget(Widget child) {
    final onDrop = widget.onContainerDrop;
    if (onDrop == null) return child;
    return DragTarget<BuiltinViewContainerDrag>(
      onWillAcceptWithDetails: (details) =>
          widget.excludedViews.contains(details.data.view),
      onAcceptWithDetails: (details) {
        final view = details.data.view;
        if (!widget.excludedViews.contains(view)) return;
        final order = _insertView(
          normalizeActivityBarViewOrder(widget.order),
          view,
          anchor: _containerDropAnchor(details.offset),
        );
        onDrop(details.data, order);
      },
      builder: (context, candidates, _) => Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          if (candidates.isNotEmpty)
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  key: ValueKey('grouped-panel-view-entry-highlight-primary'),
                  decoration: BoxDecoration(
                    color: Color(0x30007ACC),
                    border: Border.fromBorderSide(
                      BorderSide(color: Color(0xFF55B8FF)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  KeyEventResult _handleViewKey(String id, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final viewOrder = _visibleViewOrder;
    final index = viewOrder.indexOf(id);
    late final String nextId;
    final previousKey = widget.axis == Axis.vertical
        ? LogicalKeyboardKey.arrowUp
        : LogicalKeyboardKey.arrowLeft;
    final nextKey = widget.axis == Axis.vertical
        ? LogicalKeyboardKey.arrowDown
        : LogicalKeyboardKey.arrowRight;
    if (event.logicalKey == previousKey) {
      if (index == 0) return KeyEventResult.handled;
      nextId = viewOrder[index - 1];
    } else if (event.logicalKey == nextKey) {
      if (index == viewOrder.length - 1) {
        return KeyEventResult.handled;
      }
      nextId = viewOrder[index + 1];
    } else {
      return KeyEventResult.ignored;
    }

    _viewFocusNodes[activityBarViewOrder.indexOf(nextId)].requestFocus();
    return KeyEventResult.handled;
  }

  KeyEventResult _handleGlobalActionKey(String id, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final actionOrder = widget.accountsVisible
        ? const ['accounts', 'manage']
        : const ['manage'];
    final index = actionOrder.indexOf(id);
    final previousKey = widget.axis == Axis.vertical
        ? LogicalKeyboardKey.arrowUp
        : LogicalKeyboardKey.arrowLeft;
    final nextKey = widget.axis == Axis.vertical
        ? LogicalKeyboardKey.arrowDown
        : LogicalKeyboardKey.arrowRight;
    if (event.logicalKey == previousKey) {
      if (index > 0) {
        _globalActionFocusNodes[actionOrder[index - 1]]!.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == nextKey) {
      if (index >= 0 && index < actionOrder.length - 1) {
        _globalActionFocusNodes[actionOrder[index + 1]]!.requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _accountsAction({required bool horizontal}) {
    final focusNode = _globalActionFocusNodes['accounts']!;
    final menuChildren = _accountsMenuContextOnly
        ? [
            MenuItemButton(
              key: const ValueKey('activity-bar-accounts-hide'),
              style: _menuItemStyle,
              onPressed: widget.onAccountsVisibilityChanged == null
                  ? null
                  : () {
                      widget.onAccountsVisibilityChanged!(false);
                      _accountsMenuController.close();
                    },
              child: const Text('Hide Accounts'),
            ),
          ]
        : [
            MenuItemButton(
              key: const ValueKey('activity-bar-accounts-no-provider'),
              style: _menuItemStyle,
              onPressed: null,
              leadingIcon: const Icon(Icons.info_outline, size: 16),
              child: const Text('暂无可用帐户提供程序'),
            ),
          ];

    return MenuAnchor(
      key: const ValueKey('activity-bar-accounts-menu-anchor'),
      controller: _accountsMenuController,
      childFocusNode: focusNode,
      style: _menuStyle,
      onOpen: () => setState(() {}),
      onClose: () => setState(() => _accountsMenuContextOnly = false),
      menuChildren: menuChildren,
      child: _Item(
        key: _accountsItemKey,
        icon: 'accounts-view-bar-icon',
        modernColors: widget.modernColors,
        tooltip: 'Accounts',
        active: _accountsMenuController.isOpen,
        expanded: _accountsMenuController.isOpen,
        focusNode: focusNode,
        horizontal: horizontal,
        itemExtent: widget.size.itemExtentFor(widget.layoutDensity),
        iconSize: horizontal ? 16 : widget.size.iconSize,
        onFocusChange: (_) => setState(() {}),
        onKeyEvent: (node, event) => _handleGlobalActionKey('accounts', event),
        onTap: () {
          _accountsMenuContextOnly = false;
          _accountsMenuController.open();
        },
      ),
    );
  }

  Widget _manageAction({required bool horizontal}) {
    final focusNode = _globalActionFocusNodes['manage']!;
    return MenuAnchor(
      key: const ValueKey('activity-bar-manage-menu-anchor'),
      controller: _manageMenuController,
      childFocusNode: focusNode,
      style: _menuStyle,
      onOpen: () => setState(() {}),
      onClose: () => setState(() {}),
      menuChildren: [
        MenuItemButton(
          key: const ValueKey('activity-bar-manage-command-palette'),
          style: _menuItemStyle,
          onPressed: widget.onManageCommand == null
              ? null
              : () => widget.onManageCommand!('view.commandPalette'),
          child: const Text('命令面板'),
        ),
        MenuItemButton(
          key: const ValueKey('activity-bar-manage-settings'),
          style: _menuItemStyle,
          onPressed: widget.onManageCommand == null
              ? null
              : () => widget.onManageCommand!(openSettingsCommandId),
          child: const Text('设置'),
        ),
        SubmenuButton(
          menuStyle: _menuStyle,
          style: _menuItemStyle,
          menuChildren: [
            MenuItemButton(
              key: const ValueKey('activity-bar-manage-color-theme'),
              style: _menuItemStyle,
              onPressed: widget.onManageCommand == null
                  ? null
                  : () => widget.onManageCommand!(selectColorThemeCommandId),
              child: const Text(selectColorThemeTitle),
            ),
            MenuItemButton(
              key: const ValueKey('activity-bar-manage-file-icon-theme'),
              style: _menuItemStyle,
              onPressed: widget.onManageCommand == null
                  ? null
                  : () => widget.onManageCommand!(selectFileIconThemeCommandId),
              child: const Text(selectFileIconThemeTitle),
            ),
            MenuItemButton(
              key: const ValueKey('activity-bar-manage-product-icon-theme'),
              style: _menuItemStyle,
              onPressed: widget.onManageCommand == null
                  ? null
                  : () => widget.onManageCommand!(selectProductIconThemeCommandId),
              child: const Text(selectProductIconThemeTitle),
            ),
          ],
          child: const Text('主题'),
        ),
        const Divider(height: 8),
        MenuItemButton(
          key: const ValueKey('activity-bar-manage-toggle-sidebar'),
          style: _menuItemStyle,
          onPressed: widget.onManageCommand == null
              ? null
              : () => widget.onManageCommand!('view.toggleSidebar'),
          child: const Text('切换侧栏'),
        ),
        MenuItemButton(
          key: const ValueKey('activity-bar-manage-toggle-panel'),
          style: _menuItemStyle,
          onPressed: widget.onManageCommand == null
              ? null
              : () => widget.onManageCommand!('view.togglePanel'),
          child: const Text('切换面板'),
        ),
        const Divider(height: 8),
        MenuItemButton(
          key: const ValueKey('activity-bar-manage-about'),
          style: _menuItemStyle,
          onPressed: widget.onManageCommand == null
              ? null
              : () => widget.onManageCommand!('help.about'),
          child: const Text('关于 Alula Code'),
        ),
      ],
      child: _Item(
        icon: 'settings-view-bar-icon',
        modernColors: widget.modernColors,
        tooltip: 'Manage',
        active: _manageMenuController.isOpen,
        expanded: _manageMenuController.isOpen,
        focusNode: focusNode,
        horizontal: horizontal,
        itemExtent: widget.size.itemExtentFor(widget.layoutDensity),
        iconSize: horizontal ? 16 : widget.size.iconSize,
        onFocusChange: (_) => setState(() {}),
        onKeyEvent: (node, event) => _handleGlobalActionKey('manage', event),
        onTap: () => _manageMenuController.open(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.axis == Axis.horizontal;
    final colors = WorkbenchColors.of(context);
    final rail = horizontal ? null : widget.modernColors;
    final background = horizontal
        ? colors['activityBarTop.background'] ?? colors['sideBar.background']
        : _colorOf(rail?.background) ?? colors['activityBar.background'];
    // The floating rail owns its outer border, including the sidebar seam.
    final border = rail == null
        ? colors['activityBar.border'] ?? colors['contrastBorder']
        : null;
    // Snap the bottom icon inset up to a whole device pixel at fractional DPI.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final iconInset = (widget.size.itemExtentFor(widget.layoutDensity) -
            widget.size.iconSize) *
        dpr / 2;
    final bottomInset = (iconInset.ceilToDouble() - iconInset) / dpr;
    final viewOrder = _visibleViewOrder;
    final pinnedViews = _pinnedViewOrder.toSet();
    final viewItems = [
      for (final id in viewOrder) _viewItem(id: id),
    ];
    final activityBar = FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Container(
        key: const ValueKey('workbench-activity-surface'),
        decoration: BoxDecoration(color: background),
        foregroundDecoration: BoxDecoration(
          border: horizontal || border == null
              ? null
              : BorderDirectional(end: BorderSide(color: border)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Flex(
            direction: widget.axis,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.applicationMenu case final menu?) menu,
              if (horizontal)
                for (final item in viewItems) Expanded(child: item)
              else
                ...viewItems,
              if (!horizontal) const Spacer(),
              if (widget.accountsVisible)
                if (horizontal)
                  SizedBox(width: 40, child: _accountsAction(horizontal: true))
                else
                  _accountsAction(horizontal: false),
              if (horizontal)
                SizedBox(width: 40, child: _manageAction(horizontal: true))
              else
                _manageAction(horizontal: false),
              if (rail != null && bottomInset > 0)
                SizedBox(height: bottomInset),
            ],
          ),
        ),
      ),
    );

    return MenuAnchor(
      key: const ValueKey('activity-bar-checklist-menu'),
      controller: _menuController,
      style: _menuStyle,
      menuChildren: [
        for (final id in _availableViewOrder)
          MenuItemButton(
            key: ValueKey('activity-bar-checklist-$id'),
            style: _menuItemStyle,
            leadingIcon: pinnedViews.contains(id)
                ? const Icon(Icons.check, size: 16)
                : const SizedBox(width: 16),
            onPressed: widget.onPinnedViewsChanged == null ||
                    (pinnedViews.contains(id) && pinnedViews.length <= 1)
                ? null
                : () {
                    _togglePinnedView(id);
                    _menuController.close();
                  },
            child: Semantics(
              label: _viewNames[id],
              checked: pinnedViews.contains(id),
              child: Text(_viewNames[id]!),
            ),
          ),
        const Divider(height: 8),
        MenuItemButton(
          key: const ValueKey('activity-bar-checklist-accounts'),
          style: _menuItemStyle,
          leadingIcon: widget.accountsVisible
              ? const Icon(Icons.check, size: 16)
              : const SizedBox(width: 16),
          onPressed: widget.onAccountsVisibilityChanged == null
              ? null
              : () {
                  widget.onAccountsVisibilityChanged!(
                    !widget.accountsVisible,
                  );
                  _menuController.close();
                },
          child: Semantics(
            label: 'Accounts',
            checked: widget.accountsVisible,
            child: const Text('Accounts'),
          ),
        ),
        if (!horizontal && widget.onSizeChanged != null) ...[
          const Divider(height: 8),
          SubmenuButton(
            style: _menuItemStyle,
            menuStyle: _menuStyle,
            key: const ValueKey('activity-bar-size-submenu'),
            menuChildren: [
              for (final size in ActivityBarSize.values)
                MenuItemButton(
                  key: ValueKey('activity-bar-size-${size.jsonValue}'),
                  style: _menuItemStyle,
                  leadingIcon: widget.size == size
                      ? const Icon(Icons.check, size: 16)
                      : const SizedBox(width: 16),
                  onPressed: () {
                    widget.onSizeChanged?.call(size);
                    _menuController.close();
                  },
                  child: Semantics(
                    checked: widget.size == size,
                    child: Text(switch (size) {
                      ActivityBarSize.defaultSize => 'Default',
                      ActivityBarSize.compact => 'Compact',
                    }),
                  ),
                ),
            ],
            child: const Text('Activity Bar Size'),
          ),
        ],
      ],
      builder: (context, controller, child) => Builder(
        builder: (anchorContext) => Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) => _handleContextMenuPointerDown(
            event,
            barController: controller,
            barContext: anchorContext,
          ),
          child: child!,
        ),
      ),
      child: _buildContainerDropTarget(activityBar),
    );
  }
}

Color? _colorOf(int? argb) => argb == null ? null : Color(argb);

class _Item extends StatefulWidget {
  const _Item({
    super.key,
    required this.icon,
    required this.modernColors,
    required this.tooltip,
    required this.active,
    this.badge,
    this.expanded,
    this.focusNode,
    this.horizontal = false,
    required this.itemExtent,
    required this.iconSize,
    this.onFocusChange,
    this.onKeyEvent,
    this.onTap,
  });

  final String icon;
  final ModernActivityBarColors? modernColors;
  final String tooltip;
  final bool active;
  final ActivityBarBadge? badge;
  final bool? expanded;
  final FocusNode? focusNode;
  final bool horizontal;
  final double itemExtent;
  final double iconSize;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;
  final VoidCallback? onTap;

  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final _Item(
      :icon,
      :tooltip,
      :active,
      :badge,
      :expanded,
      :focusNode,
      :horizontal,
      :itemExtent,
      :iconSize,
      :onFocusChange,
      :onKeyEvent,
      :onTap,
    ) = widget;
    final visibleBadge = badge;
    final focused = focusNode?.hasFocus ?? false;
    final colors = WorkbenchColors.of(context);
    final prefix = horizontal ? 'activityBarTop' : 'activityBar';
    final foreground = colors['$prefix.foreground'] ?? colors.foreground;
    final rail = horizontal ? null : widget.modernColors;
    final contrast = colors['contrastActiveBorder'];
    Color? fill;
    Color? outline;
    final Color color;
    if (active) {
      color = colors.overrides.containsKey('$prefix.foreground')
          ? foreground
          : _colorOf(rail?.activeForeground) ??
              colors['list.inactiveSelectionForeground'] ??
              colors.foreground;
      fill = colors.overrides.containsKey('$prefix.activeBackground')
          ? colors['$prefix.activeBackground']
          : _colorOf(rail?.activeBackground) ??
              colors['list.inactiveSelectionBackground'];
      outline = colors.overrides.containsKey('$prefix.activeBorder')
          ? colors['$prefix.activeBorder']
          : contrast;
    } else if (_hovered) {
      color = _colorOf(rail?.hoverForeground) ??
          colors['list.hoverForeground'] ??
          colors.foreground;
      fill = _colorOf(rail?.hoverBackground) ?? colors['list.hoverBackground'];
      outline = contrast;
    } else {
      color = focused
          ? foreground
          : colors['$prefix.inactiveForeground'] ?? foreground;
    }
    if (focused) {
      outline = (active && !horizontal
              ? colors['activityBar.activeFocusBorder']
              : null) ??
          colors.focusBorder;
    }
    return Focus(
      canRequestFocus: false,
      onKeyEvent: onKeyEvent,
      child: Semantics(
        label: tooltip,
        button: onTap != null,
        enabled: onTap != null,
        selected: active,
        expanded: expanded,
        focusable: focusNode != null,
        focused: focused,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Tooltip(
            message: tooltip,
            excludeFromSemantics: true,
            waitDuration: const Duration(milliseconds: 500),
            child: InkWell(
              focusNode: focusNode,
              canRequestFocus: focusNode != null,
              onFocusChange: onFocusChange,
              onHover: (hovered) => setState(() => _hovered = hovered),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              onTap: onTap,
              child: SizedBox(
                width: horizontal ? null : itemExtent,
                height: horizontal ? null : itemExtent,
                child: Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.none,
                  children: [
                    Center(
                      child: DecoratedBox(
                        key: ValueKey('activity-bar-indicator-$icon'),
                        decoration: BoxDecoration(
                          color: contrast == null ? fill : null,
                          border: outline == null
                              ? null
                              : Border.all(color: outline),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: SizedBox.square(
                          dimension: iconSize + 8,
                          child: Center(
                            child: ProductIcon(
                              icon,
                              size: iconSize,
                              color: color,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (visibleBadge != null && visibleBadge.hasVisibleContent)
                      Positioned(
                        top: horizontal
                            ? 9
                            : itemExtent / 2 + (iconSize == 16 ? 1 : 2),
                        right: horizontal ? 6 : 3,
                        child: ExcludeSemantics(
                            child: _Badge(badge: visibleBadge)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.badge});

  final ActivityBarBadge badge;

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    final foreground =
        colors['activityBarBadge.foreground'] ?? colors.foreground;
    final content = switch (badge.type) {
      ActivityBarBadgeType.number => Text(
          badge.numberText!,
          maxLines: 1,
          style: TextStyle(
            color: foreground,
            fontSize: 9,
            height: 1,
            fontWeight: FontWeight.w600,
          ),
        ),
      ActivityBarBadgeType.icon => Icon(
          badge.icon,
          size: 11,
          color: foreground,
        ),
      ActivityBarBadgeType.progress => SizedBox.square(
          dimension: 10,
          child: CircularProgressIndicator(
            value: 0.25,
            strokeWidth: 1.7,
            color: foreground,
            backgroundColor: foreground.withValues(alpha: 0.4),
          ),
        ),
    };

    return Container(
      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
      padding: badge.type == ActivityBarBadgeType.number
          ? const EdgeInsets.symmetric(horizontal: 4, vertical: 2)
          : const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors['activityBarBadge.background'],
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: content,
    );
  }
}
