part of 'terminal_panel.dart';

enum _DropKind { row, pane, tail, out }

typedef _DropSite = ({_DropKind kind, PanelTerminal? item});
typedef _DropHit = ({_DropSite site, bool after, Rect bounds});

extension _MoveTerminalTabs on TerminalPanelModel {
  bool _accepts(List<PanelTerminal> sources, _DropSite site) {
    final target = site.item;
    if (target == null) return true;
    if (sources.contains(target) ||
        target.controller.closed ||
        !_items.contains(target)) {
      return false;
    }
    if (site.kind != _DropKind.row) return true;
    final groups = sources.map(_groupOf).toSet();
    return groups.length == 1 || !groups.contains(_groupOf(target));
  }

  // All indices are resolved against live objects before notifying listeners.
  // In particular, moving a pane must never enter remove() or release its PTY.
  void _moveTabs(List<PanelTerminal> sources, _DropHit hit) {
    final target = hit.site.item;
    final destination = target == null ? null : _groupOf(target)!;
    final groups = sources.map((item) => _groupOf(item)!).toSet();
    switch (hit.site.kind) {
      case _DropKind.row:
      case _DropKind.tail:
        if (destination != null &&
            groups.length == 1 &&
            groups.first == destination) {
          final panes = destination.panes;
          final after = panes.indexOf(sources.first) < panes.indexOf(target!);
          panes.removeWhere(sources.contains);
          panes.insertAll(panes.indexOf(target) + (after ? 1 : 0), sources);
          destination.distribute();
        } else {
          final after = destination != null &&
              _groups.indexOf(groups.first) < _groups.indexOf(destination);
          _groups.removeWhere(groups.contains);
          _groups.insertAll(
              destination == null
                  ? _groups.length
                  : _groups.indexOf(destination) + (after ? 1 : 0),
              groups);
        }
      case _DropKind.pane:
      case _DropKind.out:
        for (final item in sources) {
          final group = _groupOf(item)!;
          if (group.panes.length == 1) {
            _groups.remove(group);
          } else {
            group.detach(item);
          }
        }
        if (destination == null) {
          final group = _TerminalGroup(sources.first);
          group.panes.addAll(sources.skip(1));
          group.distribute();
          _groups.add(group);
        } else {
          final at = destination.panes.indexOf(target!) + (hit.after ? 1 : 0);
          destination.panes.insertAll(at, sources);
          destination.distribute();
        }
    }
    _singleTab(sources.first);
    if (hit.site.kind != _DropKind.row) {
      _selectedIds.addAll(sources.map((item) => item.id));
    }
    _changed();
  }
}

/// One drag belongs to the panel, not an individual list row. A row can be
/// recycled while scrolling, or disappear as its process exits.
class _TerminalDragSurface extends StatefulWidget {
  const _TerminalDragSurface({
    required this.model,
    required this.vertical,
    required this.enabled,
    required this.builder,
  });
  final TerminalPanelModel model;
  final bool vertical, enabled;
  final Widget Function(_TerminalGroup?) builder;
  @override
  State<_TerminalDragSurface> createState() => _TerminalDragSurfaceState();
}

class _TerminalDragSurfaceState extends State<_TerminalDragSurface> {
  TerminalPanelModel get model => widget.model;
  int? _pointer;
  PanelTerminal? _pressed;
  List<PanelTerminal> _sources = const [];
  List<PanelTerminal> _snapshot = const [];
  Alignment _feedback = Alignment.center;
  Widget? _body;
  _DropHit? _hit;
  Timer? _hover;
  _TerminalGroup? _preview;
  bool _restoreFocus = false;
  bool get dragging => _sources.isNotEmpty;

  _DropHit? _locate(Offset global) {
    final root = context.findRenderObject()! as RenderBox;
    final path = HitTestResult();
    WidgetsBinding.instance
        .hitTestInView(path, global, View.of(context).viewId);
    if (!path.path.any((entry) => entry.target == root)) return null;
    for (final entry in path.path) {
      final box = entry.target;
      if (box is! RenderMetaData || box.metaData is! _DropSite) continue;
      final site = box.metaData as _DropSite;
      var origin = box.localToGlobal(Offset.zero, ancestor: root);
      var size = box.size;
      var after = false;
      if (site.kind == _DropKind.pane) {
        final local = box.globalToLocal(global);
        if (widget.vertical) {
          size = Size(size.width, size.height / 2);
          after = local.dy >= size.height;
          if (after) origin = origin.translate(0, size.height);
        } else {
          size = Size(size.width / 2, size.height);
          after = local.dx >= size.width;
          if (after) origin = origin.translate(size.width, 0);
        }
      }
      return (site: site, after: after, bounds: origin & size);
    }
    return null;
  }

  void prepare(int pointer, Offset point) {
    if (dragging) return;
    _pointer = pointer;
    final hit = _locate(point);
    _pressed = hit?.site.kind == _DropKind.row ? hit?.site.item : null;
  }

  void start(Offset point) {
    final origin = _pressed;
    if (origin == null || dragging || model._disposed || model.starting) return;
    final sources = model.tabTargets(origin);
    if (sources.isEmpty || sources.any((item) => item.controller.closed)) {
      return;
    }
    _sources = sources;
    _snapshot = model.items;
    _restoreFocus = model.focus.hasFocus;
    FocusManager.instance.addEarlyKeyEventHandler(_key);
    model.addListener(_check);
    update(point);
  }

  bool get _valid {
    if (!dragging ||
        model._disposed ||
        model.starting ||
        !widget.enabled ||
        _sources.any((item) => item.controller.closed) ||
        _hit?.site.item?.controller.closed == true) {
      return false;
    }
    final current = model.items;
    return current.length == _snapshot.length &&
        current.indexed.every((pair) => pair.$2 == _snapshot[pair.$1]);
  }

  void _check() {
    if (!_valid) cancel();
  }

  KeyEventResult _key(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) cancel();
    return KeyEventResult.handled;
  }

  void update(Offset global) {
    if (!dragging) return;
    if (!_valid) return cancel();
    final root = context.findRenderObject()! as RenderBox;
    final local = root.globalToLocal(global);
    final hit = _locate(global);
    final next = hit != null && model._accepts(_sources, hit.site) ? hit : null;
    if (_hit?.site != next?.site) {
      _hover?.cancel();
      if (next != null && next.site.kind == _DropKind.row) {
        _hover = Timer(const Duration(milliseconds: 500), () {
          if (!_valid) return;
          setState(() {
            _preview = model._groupOf(next.site.item!);
            _body = null;
          });
        });
      }
    }
    setState(() {
      _feedback = Alignment(2 * local.dx / root.size.width - 1,
          2 * local.dy / root.size.height - 1);
      _hit = next;
    });
  }

  // The pan recognizer can end on cancellation and uses the last move
  // position. Only the original pointer's actual up event can commit.
  void finish(int pointer, Offset global) {
    if (pointer != _pointer) return;
    final hit = _hit;
    if (!_valid || hit == null) return cancel();
    // A disappearing row or a scroll under the pointer cannot retarget a drop.
    final live = _locate(global);
    if (live?.site != hit.site ||
        live?.after != hit.after ||
        !model._accepts(_sources, hit.site)) {
      return cancel();
    }
    final moved = _sources;
    setState(_clear);
    model._moveTabs(moved, hit);
    _focusAfterLayout(moved.first);
  }

  void _focusAfterLayout(PanelTerminal? item) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !model._disposed &&
          model.active == item &&
          item?.focus.context != null) {
        item!.focus.requestFocus();
      }
    });
  }

  void _clear() {
    if (dragging) {
      FocusManager.instance.removeEarlyKeyEventHandler(_key);
      model.removeListener(_check);
    }
    _pointer = null;
    _pressed = null;
    _sources = _snapshot = const [];
    _hover?.cancel();
    _hover = null;
    _preview = null;
    _body = null;
    _hit = null;
  }

  void cancel() {
    if (!dragging) {
      _pointer = null;
      _pressed = null;
      return;
    }
    if (_restoreFocus && _preview != null) _focusAfterLayout(model.active);
    setState(_clear);
  }

  @override
  void didUpdateWidget(_TerminalDragSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _body = null;
    if (dragging && (!_valid || oldWidget.vertical != widget.vertical)) {
      _clear();
    }
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Pointer moves only repaint the transient hints. Rebuild the panes
    // when previewing another group or when the parent supplies new state.
    final body = _body ??= widget.builder(_preview);
    return Stack(fit: StackFit.expand, children: [
      body,
      if (dragging) ...[
        Align(
            alignment: Alignment.topCenter,
            child: MetaData(
                key: const ValueKey('terminal-drop-out'),
                behavior: HitTestBehavior.opaque,
                metaData: const (kind: _DropKind.out, item: null),
                child: _badge('拆出到新组', colors.secondaryContainer,
                    colors.onSecondaryContainer))),
        if (_hit case final hit?)
          Positioned.fromRect(
              rect: hit.bounds,
              child: IgnorePointer(
                  child: DecoratedBox(
                      key: const ValueKey('terminal-drop-hint'),
                      decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: .17),
                          border:
                              Border.all(color: colors.primary, width: 2))))),
        Align(
            alignment: _feedback,
            child: IgnorePointer(
                key: const ValueKey('terminal-drag-feedback'),
                child: _badge(
                    _sources.length == 1
                        ? _sources.first.identity.title
                        : '${_sources.length} 个终端',
                    colors.primary,
                    colors.onPrimary))),
      ],
    ]);
  }

  Widget _badge(String title, Color background, Color foreground) => Container(
        constraints: const BoxConstraints(maxWidth: 180),
        decoration: BoxDecoration(
            color: background, borderRadius: BorderRadius.circular(4)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: foreground, fontSize: 12)),
      );
}
