import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'workbench_colors.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl4x/collation.dart';

final _breadcrumbPathNameCollation = Collation(
  numeric: true,
  sensitivity: Sensitivity.base,
);

/// Compares file and directory names with the fixed picker’s UTF-16 tie-break.
int compareBreadcrumbFileNames(String first, String second) {
  final result = _breadcrumbPathNameCollation.compare(first, second);
  return result == 0 ? first.compareTo(second) : result;
}

/// Registrations live exactly as long as their mounted group breadcrumbs.
class BreadcrumbNavigationController extends ChangeNotifier {
  final Map<String, _BreadcrumbNavigationState> _groups = {};
  _BreadcrumbNavigationState? _active;
  _BreadcrumbNavigationState? _pendingSelection;
  bool _pickerShowing = false;
  bool _disposed = false;

  void focusChanged() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    closePicker = null;
    cancelPicker = null;
    super.dispose();
  }

  VoidCallback? closePicker;
  VoidCallback? cancelPicker;

  bool get isActive => _pickerShowing || (_active?._focus.hasFocus ?? false);

  Rect? focusedSegmentBounds(String region) =>
      _groups[region]?._focusedSegmentBounds();

  void focusLast(String region, {bool select = false}) {
    if (_pickerShowing) return;
    final group = _groups[region];
    if (group == null) return;
    _active = group;
    group.focusLast();
    if (select) group.selectFocused();
  }

  void move(int delta) => _active?.move(delta);
  void selectFocused() => _active?.selectFocused();
  void revealFocused() => _active?.revealFocused();

  void selectEditor() {
    final active = _active;
    closePicker?.call();
    active?.clearFocus();
    active?.widget.onSelectEditor();
  }

  void setPickerShowing(bool value) {
    _pickerShowing = value;
    focusChanged();
  }
}

/// The picker takes keyboard focus while leaving other editor groups and tabs
/// clickable. An outside pointer dismisses it and continues to its target.
class BreadcrumbPickerRoute extends PopupRoute<String> {
  BreadcrumbPickerRoute({
    required this.position,
    required this.width,
    required this.items,
    required this.onOutside,
    required this.onKeyEvent,
    required this.typeNavigation,
    required this.themes,
  });

  final RelativeRect position;
  final double width;
  final List<PopupMenuEntry<String>> items;
  final VoidCallback onOutside;
  final KeyEventResult Function(KeyEvent) onKeyEvent;
  final BreadcrumbPickerTypeNavigation typeNavigation;
  final CapturedThemes themes;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get barrierDismissible => false;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildModalBarrier() => const SizedBox.shrink();

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return LayoutBuilder(builder: (context, constraints) {
      final maxHeight =
          (constraints.maxHeight - 8 - position.top).clamp(0.0, 300.0);
      return Stack(
        children: [
          Positioned(
            left: position.left,
            top: position.top,
            width: width,
            child: TapRegion(
              onTapUpOutside: (_) => scheduleMicrotask(onOutside),
              child: themes.wrap(
                FocusScope(
                  autofocus: true,
                  onKeyEvent: (scope, event) {
                    if (scope.hasPrimaryFocus && event is KeyDownEvent) {
                      final key = event.logicalKey;
                      final keys = HardwareKeyboard.instance;
                      if (!keys.isControlPressed &&
                          !keys.isMetaPressed &&
                          !keys.isAltPressed &&
                          !keys.isShiftPressed &&
                          (key == LogicalKeyboardKey.arrowDown ||
                              key == LogicalKeyboardKey.arrowUp)) {
                        typeNavigation._focusBoundary(
                          last: key == LogicalKeyboardKey.arrowUp,
                        );
                        return KeyEventResult.handled;
                      }
                    }
                    return onKeyEvent(event);
                  },
                  child: Material(
                    type: MaterialType.card,
                    elevation: 8,
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: maxHeight),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Semantics(
                          role: SemanticsRole.menu,
                          explicitChildNodes: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: items,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}

class BreadcrumbPickerMenuItem extends PopupMenuItem<String> {
  const BreadcrumbPickerMenuItem({
    super.key,
    required super.value,
    required super.child,
    required this.navigationLabel,
  });

  final String navigationLabel;
}

/// Shares the typed prefix across the mounted rows of one picker route.
class BreadcrumbPickerTypeNavigation {
  final _labels = <FocusNode, String>{};
  String? _prefix = '';
  Timer? _clearPrefix;

  void dispose() {
    _clearPrefix?.cancel();
    _labels.clear();
  }

  void _focusBoundary({required bool last}) {
    final node = last ? _labels.keys.lastOrNull : _labels.keys.firstOrNull;
    final context = node?.context;
    if (node == null || context == null) return;
    node.requestFocus();
    Scrollable.ensureVisible(context);
  }

  double? _rowTop(FocusNode node) {
    final renderObject = node.context?.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return null;
    }
    return renderObject.localToGlobal(Offset.zero).dy;
  }

  KeyEventResult _handleKey(FocusNode current, KeyEvent event) {
    if (_labels.isEmpty) return KeyEventResult.ignored;
    final character = event.character;
    final keyboard = HardwareKeyboard.instance;
    if (character == null ||
        character.isEmpty ||
        event.logicalKey == LogicalKeyboardKey.space ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        character.runes.any((rune) => rune < 0x20 || rune == 0x7f)) {
      return KeyEventResult.ignored;
    }
    _clearPrefix?.cancel();
    _clearPrefix = Timer(const Duration(milliseconds: 800), () => _prefix = '');
    final previousPrefix = _prefix;
    if (previousPrefix == null) return KeyEventResult.handled;
    final query = previousPrefix + character.toLowerCase();
    // Bound the state even when a key is held down for the entire route.
    _prefix = query.length <= 4096 ? query : null;
    if (_prefix == null) return KeyEventResult.handled;

    final start = _rowTop(current) ?? double.negativeInfinity;
    FocusNode? first;
    FocusNode? next;
    var firstTop = double.infinity;
    var nextTop = double.infinity;
    // Children register only while expanded. Their layout positions preserve
    // tree order when a branch is reopened after its siblings have mounted.
    for (final entry in _labels.entries) {
      if (!entry.value.startsWith(query)) continue;
      final top = _rowTop(entry.key);
      if (top == null) continue;
      if (top < firstTop) {
        first = entry.key;
        firstTop = top;
      }
      if (top < nextTop &&
          (top > start || (top == start && previousPrefix.isNotEmpty))) {
        next = entry.key;
        nextTop = top;
      }
    }
    final target = next ?? first;
    final context = target?.context;
    if (target != null && context != null) {
      target.requestFocus();
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
    return KeyEventResult.handled;
  }
}

class BreadcrumbSymbolMenuItem extends BreadcrumbPickerMenuItem {
  BreadcrumbSymbolMenuItem({
    super.key,
    required String value,
    required Widget child,
    required super.navigationLabel,
    required this.children,
    required String initialValue,
  })  : focusedOnOpen = value == initialValue,
        expandedOnOpen = children.any(
          (child) => child.focusedOnOpen || child.expandedOnOpen,
        ),
        super(value: value, child: child);

  final List<BreadcrumbSymbolMenuItem> children;
  final bool focusedOnOpen;
  final bool expandedOnOpen;
}

class BreadcrumbMenuEntry extends PopupMenuEntry<String> {
  const BreadcrumbMenuEntry({
    super.key,
    required this.item,
    required this.onEscape,
    required this.onKeyEvent,
    required this.onRevealAside,
    required this.onAsideClick,
    required this.first,
    required this.typeNavigation,
    this.loadFolder,
    this.focusParent,
    this.onItemFocus,
    this.expandedSymbols,
    this.depth = 0,
  });

  final PopupMenuItem<String> item;
  final bool first;
  final BreadcrumbPickerTypeNavigation typeNavigation;
  final VoidCallback onEscape;
  final KeyEventResult Function(KeyEvent event) onKeyEvent;
  final ValueChanged<String> onRevealAside;
  final VoidCallback onAsideClick;
  final List<PopupMenuItem<String>> Function(String path)? loadFolder;
  final VoidCallback? focusParent;
  final ValueChanged<String>? onItemFocus;
  final Set<String>? expandedSymbols;
  final int depth;

  @override
  double get height => item.height;

  @override
  bool represents(String? value) => item.represents(value);

  @override
  State<BreadcrumbMenuEntry> createState() => _BreadcrumbMenuEntryState();
}

class _BreadcrumbMenuEntryState extends State<BreadcrumbMenuEntry> {
  final _rowFocus = FocusNode();
  List<PopupMenuItem<String>>? _children;
  bool _initialFocusRevealed = false;

  bool get _sideModifier {
    final keys = HardwareKeyboard.instance;
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    return !keys.isAltPressed &&
        !keys.isShiftPressed &&
        keys.isMetaPressed == isMac &&
        keys.isControlPressed != isMac;
  }

  BreadcrumbSymbolMenuItem? get _symbol =>
      widget.item is BreadcrumbSymbolMenuItem
          ? widget.item as BreadcrumbSymbolMenuItem
          : null;

  bool get _hasChildren =>
      _directory || (_symbol?.children.isNotEmpty ?? false);

  bool get _directory =>
      widget.loadFolder != null &&
      (widget.item.value?.startsWith('reveal:') ?? false);

  List<PopupMenuItem<String>>? get _visibleChildren {
    final symbol = _symbol;
    if (symbol == null) return _children;
    return widget.expandedSymbols?.contains(symbol.value) == true
        ? symbol.children
        : null;
  }

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    if (item is BreadcrumbPickerMenuItem && item.enabled) {
      widget.typeNavigation._labels[_rowFocus] =
          item.navigationLabel.toLowerCase();
    }
  }

  @override
  void dispose() {
    widget.typeNavigation._labels.remove(_rowFocus);
    _rowFocus.dispose();
    super.dispose();
  }

  void _expand() {
    final symbol = _symbol;
    if (symbol != null) {
      _setSymbolExpanded(symbol, true, recursive: false);
      return;
    }
    final children =
        widget.loadFolder!(widget.item.value!.substring('reveal:'.length));
    setState(() => _children = children);
  }

  void _collapse() {
    final symbol = _symbol;
    if (symbol != null) {
      _setSymbolExpanded(symbol, false, recursive: false);
      return;
    }
    setState(() => _children = null);
  }

  void _setSymbolExpanded(
    BreadcrumbSymbolMenuItem symbol,
    bool expanded, {
    required bool recursive,
  }) {
    final expandedSymbols = widget.expandedSymbols;
    if (expandedSymbols == null) return;
    final pending = [symbol];
    setState(() {
      while (pending.isNotEmpty) {
        final item = pending.removeLast();
        if (item.children.isEmpty) continue;
        if (expanded) {
          expandedSymbols.add(item.value!);
        } else {
          expandedSymbols.remove(item.value);
        }
        if (recursive) pending.addAll(item.children);
      }
    });
  }

  void _toggle({bool recursive = false}) {
    _rowFocus.requestFocus();
    final symbol = _symbol;
    if (symbol != null) {
      _setSymbolExpanded(symbol, _visibleChildren == null,
          recursive: recursive);
    } else if (_children == null) {
      _expand();
    } else {
      _collapse();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyDownEvent && key == LogicalKeyboardKey.escape) {
      widget.onEscape();
      return KeyEventResult.handled;
    }
    final pickerResult = widget.onKeyEvent(event);
    if (pickerResult != KeyEventResult.ignored) return pickerResult;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final symbol = _symbol;
    if (symbol != null && key == LogicalKeyboardKey.space) {
      if (_hasChildren) _toggle(recursive: keyboard.isAltPressed);
      return KeyEventResult.handled;
    }
    if (widget.loadFolder != null || symbol != null) {
      final children = _visibleChildren;
      final plain = !keyboard.isControlPressed &&
          !keyboard.isMetaPressed &&
          !keyboard.isAltPressed &&
          !keyboard.isShiftPressed;
      if (plain && key == LogicalKeyboardKey.arrowLeft) {
        if (children != null) {
          _collapse();
        } else {
          widget.focusParent?.call();
        }
        return KeyEventResult.handled;
      }
      if (plain && key == LogicalKeyboardKey.arrowRight) {
        if (_hasChildren && children == null) {
          _expand();
        } else if (children?.isNotEmpty ?? false) {
          FocusScope.of(context).nextFocus();
        }
        return KeyEventResult.handled;
      }
      if (_hasChildren && key == LogicalKeyboardKey.space) {
        if (plain && event is KeyDownEvent) _toggle();
        return KeyEventResult.handled;
      }
      if (_directory && key == LogicalKeyboardKey.enter) {
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent &&
        key == LogicalKeyboardKey.enter &&
        widget.item.enabled &&
        widget.item.value != null) {
      if (_sideModifier) {
        widget.onRevealAside(widget.item.value!);
        return KeyEventResult.handled;
      }
    }
    return widget.typeNavigation._handleKey(_rowFocus, event);
  }

  @override
  Widget build(BuildContext context) {
    Widget label = widget.item.child!;
    final symbol = _symbol;
    final children = _visibleChildren;
    if ((widget.loadFolder != null || symbol != null) && widget.item.enabled) {
      Widget disclosure = const SizedBox(width: 18);
      if (_hasChildren) {
        disclosure = Icon(
          children == null ? Icons.chevron_right : Icons.expand_more,
          size: 18,
        );
        if (symbol != null) {
          disclosure = InkResponse(
            canRequestFocus: false,
            radius: 12,
            onTap: () => _toggle(
              recursive: HardwareKeyboard.instance.isAltPressed,
            ),
            child: disclosure,
          );
        }
      }
      final indent = symbol == null ? widget.depth : widget.depth.clamp(0, 8);
      label = Padding(
        padding: EdgeInsets.only(left: indent * 12.0),
        child: Row(children: [disclosure, Expanded(child: label)]),
      );
      if (symbol != null && _hasChildren) {
        label = Semantics(expanded: children != null, child: label);
      }
    }
    final content = Focus(
      focusNode: _rowFocus,
      autofocus: widget.first,
      skipTraversal: true,
      child: label,
    );
    final row = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _handleKeyEvent,
      onFocusChange: (focused) {
        final value = widget.item.value;
        if (!focused || !widget.item.enabled || value == null) return;
        widget.onItemFocus?.call(value);
        if (widget.first && !_initialFocusRevealed) {
          _initialFocusRevealed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final rowContext = _rowFocus.context;
            if (mounted && _rowFocus.hasFocus && rowContext != null) {
              Scrollable.ensureVisible(rowContext, alignment: 0.5);
            }
          });
        }
      },
      child: _directory
          ? _BreadcrumbDirectoryMenuItem(
              value: widget.item.value,
              expanded: children != null,
              onToggle: _toggle,
              child: content,
            )
          : PopupMenuItem<String>(
              value: widget.item.value,
              enabled: widget.item.enabled,
              onTap: () {
                if (_sideModifier) widget.onAsideClick();
              },
              child: content,
            ),
    );
    if (!_hasChildren) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        for (final item in children ?? const <PopupMenuItem<String>>[])
          BreadcrumbMenuEntry(
            key: ValueKey(item.value),
            item: item,
            onEscape: widget.onEscape,
            onKeyEvent: widget.onKeyEvent,
            onRevealAside: widget.onRevealAside,
            onAsideClick: widget.onAsideClick,
            first: item is BreadcrumbSymbolMenuItem && item.focusedOnOpen,
            typeNavigation: widget.typeNavigation,
            loadFolder: widget.loadFolder,
            focusParent: _rowFocus.requestFocus,
            onItemFocus: widget.onItemFocus,
            expandedSymbols: widget.expandedSymbols,
            depth: widget.depth + 1,
          ),
      ],
    );
  }
}

class _BreadcrumbDirectoryMenuItem extends PopupMenuItem<String> {
  _BreadcrumbDirectoryMenuItem({
    required super.value,
    required Widget child,
    required bool expanded,
    required this.onToggle,
  }) : super(child: Semantics(expanded: expanded, child: child));

  final VoidCallback onToggle;

  @override
  PopupMenuItemState<String, _BreadcrumbDirectoryMenuItem> createState() =>
      _BreadcrumbDirectoryMenuItemState();
}

class _BreadcrumbDirectoryMenuItemState
    extends PopupMenuItemState<String, _BreadcrumbDirectoryMenuItem> {
  @override
  void handleTap() => widget.onToggle();
}

class BreadcrumbNavigation extends StatefulWidget {
  const BreadcrumbNavigation({
    super.key,
    required this.region,
    required this.resource,
    required this.segments,
    this.editorSegmentIndex,
    this.leadingIcon,
    required this.controller,
    required this.onSelect,
    required this.onRevealDirectory,
    required this.onSelectEditor,
  });

  final String region;
  final Object resource;
  final List<String> segments;

  /// A terminal path segment that returns focus to its owning editor even
  /// when symbol ancestry segments follow it.
  final int? editorSegmentIndex;
  final Widget? Function(int index)? leadingIcon;
  final BreadcrumbNavigationController controller;
  final Future<void> Function(int index) onSelect;
  final Future<void> Function(int index) onRevealDirectory;
  final VoidCallback onSelectEditor;

  @override
  State<BreadcrumbNavigation> createState() => _BreadcrumbNavigationState();
}

class _BreadcrumbNavigationState extends State<BreadcrumbNavigation> {
  final FocusNode _focus = FocusNode(debugLabel: 'breadcrumb');
  final ScrollController _scroll = ScrollController();
  final _segmentKeys = <GlobalKey>[];
  BoxConstraints? _viewportConstraints;
  int? _index;
  bool _opening = false;
  bool _replacePicker = false;
  bool _revealPending = false;

  RenderBox? get _focusedSegmentBox {
    final index = _index;
    if (index == null || index >= _segmentKeys.length) return null;
    final object = _segmentKeys[index].currentContext?.findRenderObject();
    return object is RenderBox && object.attached && object.hasSize
        ? object
        : null;
  }

  double _revealOffset(RenderBox segment) {
    final viewport = RenderAbstractViewport.of(segment);
    final position = _scroll.position;
    final start = viewport.getOffsetToReveal(segment, 0).offset;
    final end = viewport.getOffsetToReveal(segment, 1).offset;
    // Reveal the leading edge of an oversized item; its remaining text stays
    // reachable by scrolling. Otherwise move only enough to show the item.
    final target = segment.size.width > position.viewportDimension ||
            start < position.pixels
        ? start
        : end > position.pixels
            ? end
            : position.pixels;
    return target.clamp(position.minScrollExtent, position.maxScrollExtent);
  }

  Rect? _focusedSegmentBounds() {
    if (!mounted || !_scroll.hasClients) return null;
    final segment = _focusedSegmentBox;
    if (segment == null) return null;
    final RenderObject viewport = RenderAbstractViewport.of(segment);
    if (viewport is! RenderBox || !viewport.hasSize) return null;

    // Menu opening and focus are synchronous. Project the same scroll
    // adjustment that the reveal callback will apply after the frame.
    final position = _scroll.position;
    final delta = position.pixels - _revealOffset(segment);
    final horizontal =
        position.axisDirection == AxisDirection.left ? -delta : delta;
    final segmentBounds = MatrixUtils.transformRect(
      segment.getTransformTo(null),
      Offset(horizontal, 0) & segment.size,
    );
    final viewportBounds = MatrixUtils.transformRect(
      viewport.getTransformTo(null),
      Offset.zero & viewport.size,
    );
    final visibleBounds = segmentBounds.intersect(viewportBounds);
    return visibleBounds.isFinite && !visibleBounds.isEmpty
        ? visibleBounds
        : null;
  }

  void _scheduleReveal() {
    if (_revealPending || _index == null) return;
    _revealPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealPending = false;
      if (!mounted || (!_focus.hasFocus && !_opening) || !_scroll.hasClients) {
        return;
      }
      final segment = _focusedSegmentBox;
      if (segment == null) return;
      final offset = _revealOffset(segment);
      if (offset != _scroll.position.pixels) _scroll.jumpTo(offset);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void initState() {
    super.initState();
    widget.controller._groups[widget.region] = this;
  }

  @override
  void didUpdateWidget(BreadcrumbNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resource != widget.resource) {
      _replacePicker = false;
      if (_opening) {
        final close = widget.controller.cancelPicker;
        WidgetsBinding.instance.addPostFrameCallback((_) => close?.call());
        WidgetsBinding.instance.scheduleFrame();
      }
      _index = null;
      _focus.unfocus();
    } else if (!listEquals(oldWidget.segments, widget.segments)) {
      _index = _index == null || widget.segments.isEmpty
          ? null
          : _index!.clamp(0, widget.segments.length - 1);
      _scheduleReveal();
    }
    if ((oldWidget.leadingIcon == null) != (widget.leadingIcon == null)) {
      _scheduleReveal();
    }
  }

  void focusLast() {
    if (widget.segments.isEmpty) return;
    setState(() => _index = widget.segments.length - 1);
    _focus.requestFocus();
    _scheduleReveal();
  }

  void move(int delta) {
    if (widget.segments.isEmpty) return;
    final previous = _index;
    final next = ((previous ?? widget.segments.length - 1) + delta)
        .clamp(0, widget.segments.length - 1);
    setState(() => _index = next);
    _scheduleReveal();
    final cancelPicker = widget.controller.cancelPicker;
    if (_opening && next != previous && cancelPicker != null) {
      _replacePicker = true;
      cancelPicker();
    }
  }

  Future<void> selectFocused() async {
    final index = _index;
    if (index == null ||
        index < 0 ||
        index >= widget.segments.length ||
        _opening) {
      return;
    }
    final controller = widget.controller;
    if (controller._pickerShowing) {
      controller._pendingSelection = this;
      controller.cancelPicker?.call();
      return;
    }
    await _openPicker(index, widget.onSelect);
  }

  Future<void> revealFocused() async {
    final index = _index;
    if (index == null ||
        index < 0 ||
        index >= widget.segments.length ||
        _opening ||
        widget.controller._pickerShowing) {
      return;
    }
    if (index == widget.editorSegmentIndex ||
        index == widget.segments.length - 1) {
      clearFocus();
      widget.onSelectEditor();
      return;
    }
    setState(() => _index = index + 1);
    _scheduleReveal();
    await _openPicker(index, widget.onRevealDirectory);
  }

  Future<void> _openPicker(
    int index,
    Future<void> Function(int index) open,
  ) async {
    _opening = true;
    final controller = widget.controller;
    final resource = widget.resource;
    controller._active = this;
    controller.setPickerShowing(true);
    try {
      await open(index);
      // Let the previous route clear its callbacks and focus context before
      // opening the picker for the newly focused segment.
      while (mounted && _replacePicker && widget.resource == resource) {
        _replacePicker = false;
        final next = _index;
        if (next == null || next >= widget.segments.length) break;
        await widget.onSelect(next);
      }
    } finally {
      _replacePicker = false;
      _opening = false;
      final pending = controller._pendingSelection;
      controller._pendingSelection = null;
      controller.setPickerShowing(false);
      if (pending != null && pending.mounted) {
        unawaited(pending.selectFocused());
      }
    }
  }

  void clearFocus() {
    if (!mounted) return;
    setState(() => _index = null);
    _focus.unfocus();
  }

  @override
  void dispose() {
    if (_opening) {
      final close = widget.controller.cancelPicker;
      WidgetsBinding.instance.addPostFrameCallback((_) => close?.call());
      WidgetsBinding.instance.scheduleFrame();
    }
    widget.controller._groups.remove(widget.region);
    if (identical(widget.controller._active, this)) {
      widget.controller._active = null;
    }
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
        key: ValueKey('breadcrumbs-focus-${widget.region}'),
        focusNode: _focus,
        onFocusChange: (focused) {
          if (focused) {
            widget.controller._active = this;
            _scheduleReveal();
          }
          widget.controller.focusChanged();
          if (mounted) setState(() {});
        },
        child: LayoutBuilder(builder: (context, constraints) {
          final colors = WorkbenchColors.of(context);
          final foreground = colors['breadcrumb.foreground'] ?? colors.foreground;
          final length = widget.segments.length;
          if (_segmentKeys.length > length) {
            _segmentKeys.removeRange(length, _segmentKeys.length);
          }
          while (_segmentKeys.length < length) {
            _segmentKeys.add(GlobalKey());
          }
          if (_viewportConstraints != constraints) {
            _viewportConstraints = constraints;
            _scheduleReveal();
          }
          return SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.segments.length; i++) ...[
                  if (i > 0)
                    Text(' › ',
                        style: TextStyle(
                          color: foreground,
                          fontSize: WorkbenchFontSizes.base,
                          letterSpacing: 0,
                        )),
                  Semantics(
                    key: ValueKey('breadcrumbs-segment-${widget.region}-$i'),
                    selected: _index == i && (_focus.hasFocus || _opening),
                    button: true,
                    child: GestureDetector(
                      onTap: () {
                        final previous = _index;
                        setState(() => _index = i);
                        _focus.requestFocus();
                        _scheduleReveal();
                        if (_opening) {
                          _replacePicker = previous != i;
                          widget.controller.cancelPicker?.call();
                        } else {
                          unawaited(selectFocused());
                        }
                      },
                      child: DecoratedBox(
                        key: _segmentKeys[i],
                        decoration: BoxDecoration(
                          border: Border(
                              bottom: BorderSide(
                            color: _index == i && (_focus.hasFocus || _opening)
                                ? colors.focusBorder ?? Colors.transparent
                                : Colors.transparent,
                          )),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.leadingIcon?.call(i)
                                case final Widget icon) ...[
                              icon,
                              const SizedBox(width: 4),
                            ],
                            Text(widget.segments[i],
                                style: TextStyle(
                                  fontSize: WorkbenchFontSizes.base,
                                  letterSpacing: 0,
                                  color: _index == i &&
                                          (_focus.hasFocus || _opening)
                                      ? colors[_opening
                                              ? 'breadcrumb.activeSelectionForeground'
                                              : 'breadcrumb.focusForeground'] ??
                                          foreground
                                      : foreground,
                                ),
                                overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        }),
      );
}
