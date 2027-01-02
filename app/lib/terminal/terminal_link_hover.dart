part of 'terminal_viewport.dart';

/// Hover detects and underlines only. Selection, IME and pointer reporting
/// remain owned by the grid. No target is opened by this layer.
class _LinkHover extends StatefulWidget {
  const _LinkHover(
      {required this.detector,
      required this.metrics,
      required this.active,
      required this.child});
  final TerminalLinkHints detector;
  final TerminalMetrics metrics;
  final bool Function() active;
  final Widget child;
  @override
  State<_LinkHover> createState() => _LinkHoverState();
}

class _LinkHoverState extends State<_LinkHover> {
  Timer? _timer;
  TerminalPosition? _cell;
  List<TerminalLinkSpan>? _hit;
  int _generation = 0;
  int _revision = -1;
  void _clear(TerminalLinkHints detector) {
    _generation++;
    _timer?.cancel();
    _timer = null;
    if (_cell != null) detector.cancel();
    _cell = null;
    _hit = null;
  }

  @override
  void didUpdateWidget(_LinkHover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.detector != oldWidget.detector ||
        oldWidget.metrics != widget.metrics ||
        widget.detector.owner.screen.revision != _revision ||
        !widget.active()) {
      _clear(oldWidget.detector);
    }
  }

  @override
  void dispose() {
    _clear(widget.detector);
    super.dispose();
  }

  void _exit() {
    final repaint = _hit != null;
    _clear(widget.detector);
    if (repaint) setState(() {});
  }

  void _hover(PointerHoverEvent event) {
    if (!widget.active()) return _exit();
    final pos = event.localPosition;
    final cell = (
      x: (pos.dx / widget.metrics.width).floor(),
      y: (pos.dy / widget.metrics.height).floor()
    );
    if (cell == _cell ||
        _hit?.any((s) =>
                s.row == cell.y && s.left <= cell.x && cell.x < s.right) ==
            true) {
      return;
    }
    _exit();
    final detector = widget.detector;
    _revision = detector.owner.screen.revision;
    _cell = cell;
    final generation = _generation;
    _timer = Timer(const Duration(milliseconds: 100), () async {
      if (!mounted ||
          !widget.active() ||
          detector.owner.screen.revision != _revision) {
        return;
      }
      final results = await detector.hint(cell);
      if (!mounted ||
          !widget.active() ||
          _cell != cell ||
          results.isEmpty ||
          generation != _generation ||
          detector.owner.screen.revision != _revision) {
        return;
      }
      setState(() => _hit = results);
    });
  }

  @override
  Widget build(BuildContext context) {
    final metrics = widget.metrics;
    final hit = _hit;
    return MouseRegion(
        opaque: false,
        onHover: _hover,
        onExit: (_) => _exit(),
        child: Stack(fit: StackFit.passthrough, children: [
          widget.child,
          if (hit != null && widget.detector.owner.screen.revision == _revision)
            for (final span in hit)
              Positioned(
                  left: span.left * metrics.width,
                  width: (span.right - span.left) * metrics.width,
                  top: (span.row + 1) * metrics.height - 1 / metrics.dpr,
                  height: 1 / metrics.dpr,
                  child: IgnorePointer(
                      child: ColoredBox(
                          key: ValueKey(
                              'terminal-link-${span.row}-${span.left}'),
                          color: const Color(0xff609fcc)))),
        ]));
  }
}
