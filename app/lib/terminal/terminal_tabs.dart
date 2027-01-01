part of 'terminal_panel.dart';

class _TerminalTabs extends StatefulWidget {
  const _TerminalTabs(
      {required this.model,
      required this.width,
      required this.left,
      required this.vertical,
      required this.colors,
      required this.singleClick,
      required this.create,
      required this.close,
      required this.edit});
  final TerminalPanelModel model;
  final double width;
  final bool left, vertical, singleClick;
  final Map<String, int?> colors;
  final VoidCallback create;
  final ValueChanged<List<PanelTerminal>> close;
  final ValueChanged<String> edit;
  @override
  State<_TerminalTabs> createState() => _TerminalTabsState();
}

class _TerminalTabsState extends State<_TerminalTabs> {
  static const _height = 22.0;
  final _scroll = ScrollController();
  double _dragWidth = 0;
  int? _lastClick;
  DateTime? _time;
  TerminalPanelModel get model => widget.model;
  bool get narrow => widget.width < 63;

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_TerminalTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || model._disposed) return;
      if (model.tabsNarrow != narrow) {
        model.tabsNarrow = narrow;
        model._changed();
      }
      final surface =
          context.findAncestorStateOfType<_TerminalDragSurfaceState>();
      if (surface?.dragging == true) return;
      final cursor = model.tabCursor;
      if (!_scroll.hasClients || cursor == null) return;
      final index = model.items.indexOf(cursor);
      if (index < 0) return;
      final position = _scroll.position;
      final top = index * _height;
      final bottom = top + _height - position.viewportDimension;
      if (top < position.pixels || bottom > position.pixels) {
        _scroll.jumpTo((top < position.pixels ? top : bottom)
            .clamp(0.0, position.maxScrollExtent));
      }
    });
  }

  @override
  void dispose() {
    final owner = model;
    final focused = owner.tabFocus.hasFocus;
    _scroll.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (owner._disposed || owner.tabFocus.context != null) return;
      owner.tabsNarrow = owner.tabsMouse = false;
      if (focused && owner.focus.context != null && owner.active != null) {
        owner.focus.requestFocus();
      }
      owner._changed();
    });
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final accelerator = keys.isControlPressed || keys.isMetaPressed;
    final rows = model.items;
    final cursor = model.tabCursor;
    if (cursor == null) return KeyEventResult.ignored;
    final i = rows.indexOf(cursor);
    final key = event.logicalKey;
    final next = switch (key) {
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => rows.length - 1,
      LogicalKeyboardKey.arrowUp => i - 1,
      LogicalKeyboardKey.arrowDown => i + 1,
      LogicalKeyboardKey.pageUp => i - _page,
      LogicalKeyboardKey.pageDown => i + _page,
      _ => null,
    };
    if (next != null) {
      model.pickTab(rows[next.clamp(0, rows.length - 1)],
          extend: keys.isShiftPressed,
          cursorOnly: accelerator && !keys.isShiftPressed);
    } else if (key == LogicalKeyboardKey.keyA && accelerator) {
      model.selectAllTabs();
    } else if (key == LogicalKeyboardKey.space) {
      model.pickTab(cursor, toggle: accelerator, extend: keys.isShiftPressed);
    } else if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.enter &&
            Theme.of(context).platform != TargetPlatform.macOS) {
      if (key == LogicalKeyboardKey.enter) model.pickTab(cursor);
      model.focus.requestFocus();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  int get _page => _scroll.hasClients
      ? (_scroll.position.viewportDimension / _height).floor().clamp(1, 16)
      : 1;

  void _tap(PanelTerminal item) {
    if (!model.items.contains(item)) return;
    final keys = HardwareKeyboard.instance;
    final extend = keys.isShiftPressed;
    final toggle = keys.isControlPressed || keys.isMetaPressed;
    final now = DateTime.now();
    final twice = _lastClick == item.id &&
        _time != null &&
        now.difference(_time!) < const Duration(milliseconds: 300);
    _lastClick = toggle || extend || twice ? null : item.id;
    _time = now;
    model.pickTab(item, toggle: toggle, extend: extend);
    if (!extend && !toggle && (widget.singleClick || twice)) {
      model.focus.requestFocus();
    } else {
      model.tabFocus.requestFocus();
    }
  }

  Future<void> _menu(PanelTerminal item, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final targets = model.tabTargets(item);
    if (targets.isEmpty) return;
    model.tabFocus.requestFocus();
    final command = await showMenu<String>(
        context: context,
        position: RelativeRect.fromRect(
            position & Size.zero, Offset.zero & overlay.size),
        items: [
          const PopupMenuItem(
              value: splitTerminalTabsCommand, child: Text('拆分终端')),
          const PopupMenuItem(
              value: 'workbench.action.terminal.moveToEditorActiveTab',
              child: Text('移入编辑器区域')),
          const PopupMenuItem(
              value: 'workbench.action.terminal.moveIntoNewWindowActiveTab',
              child: Text('移动到新窗口')),
          if (targets.length == 1 &&
              model._groupOf(item)!.panes.length > 1) ...const [
            PopupMenuItem(value: unsplitTerminalCommand, child: Text('取消拆分')),
            PopupMenuItem(
                value: killTerminalGroupCommand, child: Text('终止终端组')),
          ],
          if (targets.length == 1 && !item.controller.closed)
            const PopupMenuItem(
                value: fixedTerminalDimensionsCommand, child: Text('设置固定尺寸')),
          if (targets.any((t) => !t.controller.closed))
            PopupMenuItem(
                value: terminalTabContentWidthCommand,
                child: Text(item.fixedCols == null ? '按内容调整宽度' : '恢复自动尺寸')),
          if (targets.length == 1) ...const [
            PopupMenuItem(value: renameTerminalCommand, child: Text('重命名')),
            PopupMenuItem(value: changeTerminalIcon, child: Text('更改图标')),
            PopupMenuItem(value: changeTerminalColor, child: Text('更改颜色')),
          ],
          PopupMenuItem(
              value: killTerminalTabsCommand,
              child: Text(targets.length == 1
                  ? '终止终端'
                  : '终止选中的 ${targets.length} 个终端')),
        ]);
    if (!mounted || command == null || model.starting) return;
    if (command == killTerminalTabsCommand) {
      widget.close(targets);
    } else if (model.items.contains(item)) {
      final multi = command == splitTerminalTabsCommand ||
          command == terminalTabContentWidthCommand ||
          command == 'workbench.action.terminal.moveIntoNewWindowActiveTab' ||
          command == 'workbench.action.terminal.moveToEditorActiveTab';
      if (!multi || !model._selectedIds.contains(item.id)) {
        model.pickTab(item);
      } else if (command == 'workbench.action.terminal.moveToEditorActiveTab' &&
          model.tabCursor != item) {
        model.pickTab(item, cursorOnly: true);
      }
      widget.edit(command);
    }
  }

  Widget _row(PanelTerminal item) {
    final selected = model._selectedIds.contains(item.id);
    final focused = model.tabFocus.hasFocus && model.tabCursor == item;
    final active = model.active == item;
    final colors = Theme.of(context).colorScheme;
    final tint = widget.colors[item.identity.color];
    final status = item.controller.closed
        ? (item.controller.exit?['code'] == 0
            ? Icons.check_circle_outline
            : Icons.error_outline)
        : item.environmentChanges != null
            ? Icons.warning_amber
            : null;
    final statusIcon = status == null
        ? null
        : Icon(status,
            key: ValueKey('terminal-tab-status-${item.id}'),
            size: 14,
            color:
                status == Icons.error_outline ? colors.error : colors.primary);
    final icon = ProductIcon(item.identity.icon,
        size: 16, color: tint == null ? null : Color(tint));
    final panes = model._groupOf(item)!.panes;
    final branch = panes.length == 1
        ? ''
        : item == panes.first
            ? '┌'
            : item == panes.last
                ? '└'
                : '├';
    final actions = widget.width > 105;
    final row = Semantics(
      label: item.details,
      selected: selected,
      focused: focused,
      button: true,
      onTap: () => _tap(item),
      child: Tooltip(
        message: item.details,
        excludeFromSemantics: true,
        child: Listener(
            onPointerDown: (event) {
              if (event.buttons == kMiddleMouseButton) widget.close([item]);
            },
            child: GestureDetector(
              key: ValueKey('terminal-tab-${item.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _tap(item),
              onSecondaryTapUp: (details) =>
                  _menu(item, details.globalPosition),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                    color: selected
                        ? colors.primary.withValues(alpha: active ? .22 : .12)
                        : null,
                    border: focused
                        ? Border.all(color: colors.primary)
                        : Border(
                            left: BorderSide(
                                color: active
                                    ? colors.primary
                                    : Colors.transparent,
                                width: 2))),
                child: narrow
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                            if (branch.isNotEmpty)
                              Text(branch,
                                  style: const TextStyle(fontSize: 10)),
                            statusIcon ?? icon,
                          ])
                    : Row(children: [
                        if (branch.isNotEmpty)
                          Text(branch, style: const TextStyle(fontSize: 11)),
                        icon,
                        const SizedBox(width: 4),
                        Expanded(
                            child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(
                                      text: item.identity.title,
                                      style: TextStyle(
                                          fontWeight: active
                                              ? FontWeight.w600
                                              : FontWeight.normal)),
                                  if (item.identity.description.isNotEmpty)
                                    TextSpan(
                                        text: '  ${item.identity.description}',
                                        style: TextStyle(
                                            color:
                                                Theme.of(context).hintColor)),
                                ]),
                                style: const TextStyle(fontSize: 12),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis)),
                        if (statusIcon != null) statusIcon,
                        if (actions)
                          Tooltip(
                              message: '拆分终端',
                              child: InkWell(
                                  key:
                                      ValueKey('terminal-tab-split-${item.id}'),
                                  canRequestFocus: false,
                                  onTap: model.starting
                                      ? null
                                      : () {
                                          if (!model._selectedIds
                                              .contains(item.id)) {
                                            model.pickTab(item);
                                          }
                                          widget.edit(splitTerminalTabsCommand);
                                        },
                                  child: SizedBox.square(
                                      dimension: 20,
                                      child: Icon(
                                          widget.vertical
                                              ? Icons.horizontal_split
                                              : Icons.vertical_split,
                                          size: 15)))),
                        if (actions)
                          Tooltip(
                              message: '终止终端',
                              child: InkWell(
                                key: ValueKey('terminal-tab-close-${item.id}'),
                                canRequestFocus: false,
                                onTap: model.starting
                                    ? null
                                    : () =>
                                        widget.close(model.tabTargets(item)),
                                child: const SizedBox.square(
                                    dimension: 20,
                                    child:
                                        Icon(Icons.delete_outline, size: 15)),
                              )),
                      ]),
              ),
            )),
      ),
    );
    return MetaData(metaData: (kind: _DropKind.row, item: item), child: row);
  }

  void _hover(bool inside) {
    if (!mounted || model._disposed || model.tabsMouse == inside) return;
    model.tabsMouse = inside;
    model._changed();
  }

  @override
  Widget build(BuildContext context) {
    final rows = model.items;
    final drag = context.findAncestorStateOfType<_TerminalDragSurfaceState>()!;
    final divider = GestureDetector(
      key: const ValueKey('terminal-tabs-divider'),
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => model.resizeTabs(widget.vertical, narrow ? 120 : 46),
      onHorizontalDragStart: (_) => _dragWidth = widget.width,
      onHorizontalDragUpdate: (details) {
        _dragWidth += details.delta.dx * (widget.left ? 1 : -1);
        model.resizeTabs(widget.vertical, _dragWidth);
      },
      child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: VerticalDivider(
              width: 4, thickness: 1, color: Theme.of(context).dividerColor)),
    );
    return SizedBox(
        key: const ValueKey('terminal-tabs'),
        width: widget.width,
        child: MouseRegion(
            onEnter: (_) => _hover(true),
            onExit: (_) => _hover(false),
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!widget.left) divider,
              Expanded(
                  child: Focus(
                focusNode: model.tabFocus,
                onKeyEvent: _key,
                child: Listener(
                    onPointerDown: (event) {
                      if (event.buttons == kPrimaryButton) {
                        drag.prepare(event.pointer, event.position);
                      }
                    },
                    onPointerCancel: (_) => drag.cancel(),
                    onPointerUp: (event) =>
                        drag.finish(event.pointer, event.position),
                    child: GestureDetector(
                        onPanStart: (event) => drag.start(event.globalPosition),
                        onPanUpdate: (event) =>
                            drag.update(event.globalPosition),
                        onPanEnd: (_) => drag.cancel(),
                        onPanCancel: drag.cancel,
                        child: LayoutBuilder(
                            builder: (context, box) => Column(children: [
                                  Flexible(
                                      child: ListView(
                                    controller: _scroll,
                                    primary: false,
                                    shrinkWrap: true,
                                    itemExtent: _height,
                                    children: [
                                      for (final item in rows) _row(item)
                                    ],
                                  )),
                                  if (box.maxHeight > rows.length * _height)
                                    MetaData(
                                        key: const ValueKey(
                                            'terminal-drop-tail'),
                                        metaData: const (
                                          kind: _DropKind.tail,
                                          item: null
                                        ),
                                        child: SizedBox(
                                            width: double.infinity,
                                            height: box.maxHeight -
                                                rows.length * _height,
                                            child: GestureDetector(
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onDoubleTap: widget.create))),
                                ])))),
              )),
              if (widget.left) divider,
            ])));
  }
}
