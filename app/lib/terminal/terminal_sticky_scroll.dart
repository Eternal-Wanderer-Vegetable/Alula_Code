part of 'terminal_viewport.dart';

/// The owner supplies just the rows of the command spanning the viewport
/// origin. Clipping here uses the layout size as well as the PTY's row
/// count, so a pending asynchronous resize cannot cover the next prompt.
extension _TerminalStickyScroll on _TerminalViewportState {
  Widget? _stickyHeader(Size size, EdgeInsets insets) {
    final screen = _screen;
    final header = screen.sticky;
    final appearance = widget.appearance;
    final options = appearance?.sticky ?? TerminalStickySettings.defaults;
    final metrics = widget.metrics;
    if (!options.enabled ||
        header == null ||
        screen.alternate ||
        !screen.integration.commands ||
        size.width < metrics.width) {
      return null;
    }
    final start = header['start'] as int;
    final top = screen.viewport;
    final end = header['end'] as int?;
    if (top <= start || end != null && top >= end) return null;
    final key = header['key'] as List?;
    if (key != null &&
        options.ignored.contains(base64Encode(key.cast<int>()))) {
      return null;
    }
    final lines = (header['rows'] as List).cast<Map<String, Object?>>();
    final height = size.height.isFinite
        ? (size.height / metrics.height + 1e-8).floor().clamp(0, screen.height)
        : screen.height;
    final count =
        lines.length.clamp(0, options.limit).clamp(0, height * 2 ~/ 5);
    if (count == 0) return null;
    final first = end == null ? 0 : (top + count - end).clamp(0, count);
    final rows = lines
        .skip(first)
        .take(count - first)
        .map(TerminalRow.new)
        .toList(growable: false);
    final clipped = count < (header['count'] as int);
    final owner = widget.controller;
    final content = screen.content;
    bool valid() =>
        _pointerAvailable &&
        !owner.closed &&
        widget.controller == owner &&
        _screen.content == content &&
        _screen.viewport == top &&
        _screen.sticky == header;
    Future<void> menu(Offset at) async {
      if (!valid() || _menuOpen || options.toggle == null) return;
      _menuOpen = true;
      try {
        final box =
            Overlay.of(context).context.findRenderObject()! as RenderBox;
        final disable = await showMenu<bool>(
            context: context,
            requestFocus: false,
            position: RelativeRect.fromRect(
                box.globalToLocal(at) & Size.zero, Offset.zero & box.size),
            items: const [PopupMenuItem(value: true, child: Text('关闭粘性滚动'))]);
        if (disable == true && valid()) options.toggle!();
      } finally {
        _menuOpen = false;
      }
    }

    return Positioned(
        left: insets.left,
        right: insets.right,
        top: 0,
        height: rows.length * metrics.height,
        child: _StickyReveal(
            key: ObjectKey(owner),
            builder: (hovered) {
              final colors = appearance?.colors;
              final bg = (hovered
                      ? (colors?['terminalStickyScrollHover.background'])
                      : null) ??
                  colors?['terminalStickyScroll.background'];
              final border = colors?['terminalStickyScroll.border'];
              final palette =
                  TerminalPalette(screen.palette, appearance, false);
              return Tooltip(
                  message: '跳转到命令',
                  child: Listener(
                      onPointerSignal: _scroll,
                      child: GestureDetector(
                          key: const ValueKey('terminal-sticky-header'),
                          behavior: HitTestBehavior.opaque,
                          onSecondaryTapUp: (e) =>
                              unawaited(menu(e.globalPosition)),
                          onTap: () {
                            if (!valid()) return;
                            _focus.requestFocus();
                            owner.scroll(start - top);
                          },
                          child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(
                                          width: 1 / metrics.dpr,
                                          color: Color(border ?? 0x55000000)))),
                              child: Stack(fit: StackFit.expand, children: [
                                CustomPaint(
                                    painter: TerminalGridPainter(
                                        screen, metrics, _glyphs,
                                        appearance: appearance,
                                        showCursor: false,
                                        header: rows,
                                        headerBackground:
                                            bg == null ? null : Color(bg))),
                                if (clipped)
                                  Positioned(
                                      bottom: 0,
                                      right: 0,
                                      height: metrics.height,
                                      child: ColoredBox(
                                          color: bg == null
                                              ? palette.background
                                              : Color(bg),
                                          child: Center(
                                              child: Text(' …',
                                                  style: TextStyle(
                                                      color: palette.foreground,
                                                      fontFamily:
                                                          metrics.fontFamily,
                                                      fontSize:
                                                          metrics.fontSize,
                                                      height: 1))))),
                              ])))));
            }));
  }
}

/// Delay only first appearance. Subsequent scrolls move the already
/// visible header immediately. Removing it cancels any outstanding show.
class _StickyReveal extends StatefulWidget {
  const _StickyReveal({super.key, required this.builder});
  final Widget Function(bool) builder;
  @override
  State<_StickyReveal> createState() => _StickyRevealState();
}

class _StickyRevealState extends State<_StickyReveal> {
  Timer? _timer;
  bool _hovered = false;
  @override
  void initState() {
    super.initState();
    _timer = Timer(
        const Duration(milliseconds: 100), () => setState(() => _timer = null));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _timer != null
      ? const SizedBox.shrink()
      : MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: widget.builder(_hovered));
}
