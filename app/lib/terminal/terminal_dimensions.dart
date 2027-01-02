part of 'terminal_panel.dart';

const fixedTerminalDimensionsCommand =
    'workbench.action.terminal.setDimensions';
const terminalContentWidthCommand =
    'workbench.action.terminal.sizeToContentWidth';
const terminalTabContentWidthCommand =
    'workbench.action.terminal.sizeToContentWidthActiveTab';

bool validTerminalDimensions(int? cols, int? rows) =>
    (cols == null || cols >= 1 && cols <= 512) &&
    (rows == null || rows >= 1 && rows <= 256) &&
    (cols ?? 1) * (rows ?? 1) <= 32768;

/// Keep the enclosing split's extent independent of the terminal grid.
/// Only the existing viewport sends resize requests to the native owner.
class _DimensionedViewport extends StatefulWidget {
  const _DimensionedViewport(
      {super.key,
      required this.item,
      required this.colors,
      required this.showDimensions});
  final PanelTerminal item;
  final Map<String, int?> colors;
  final bool showDimensions;

  @override
  State<_DimensionedViewport> createState() => _DimensionedViewportState();
}

class _DimensionedViewportState extends State<_DimensionedViewport> {
  final _horizontal = ScrollController();
  final _vertical = ScrollController();
  PanelTerminal get item => widget.item;
  TerminalDimensions get size =>
      (cols: item.controller.screen.cols, rows: item.controller.screen.height);
  late TerminalDimensions _applied;

  @override
  void initState() {
    super.initState();
    _applied = size;
    item.controller.addListener(_observe);
  }

  void _observe() {
    if (mounted && (_applied != size || item.controller.closed)) {
      setState(() => _applied = size);
    }
  }

  @override
  void dispose() {
    item.controller.removeListener(_observe);
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  Widget _scroll(Widget child, Axis axis, ScrollController controller) =>
      Scrollbar(
        key: PageStorageKey(axis),
        controller: controller,
        thumbVisibility: true,
        interactive: true,
        child: SingleChildScrollView(
          key: ValueKey('terminal-${axis.name}-${item.id}'),
          scrollDirection: axis,
          controller: controller,
          primary: false,
          child: child,
        ),
      );

  Widget _grid(BuildContext context, BoxConstraints box) {
    final font = item.readFont?.call();
    final metrics = font == null
        ? const TerminalMetrics()
        : TerminalMetrics.measure(font, MediaQuery.devicePixelRatioOf(context));
    final extra = TerminalViewport.workbenchInsets.horizontal;
    final view = TerminalViewport(
      workbenchGutter: true,
      metrics: metrics,
      appearance: item.readColors?.call(item),
      keyHandler: item.keyHandler,
      onRecent: item.onRecent == null
          ? null
          : (directories) => item.onRecent!(item, directories),
      onZoom: item.zoom,
      controller: item.controller,
      links: item.links,
      openLink:
          item.openLink == null ? null : (cell) => item.openLink!(item, cell),
      focusNode: item.focus,
      isWindowActive:
          item.isWindowActive == null ? null : () => item.isWindowActive!(item),
    );
    final cols = item.fixedCols;
    final rows = item.fixedRows;
    if (cols == null && rows == null) return view;
    var width = cols == null ? box.maxWidth : cols * metrics.width + extra;
    var height = rows == null ? box.maxHeight : rows * metrics.height;
    // If only one dimension is fixed, constrain the automatic axis first.
    if (cols == null && width > (32768 ~/ rows!) * metrics.width) {
      width =
          ((32768 ~/ rows) * metrics.width + extra).clamp(0.0, box.maxWidth);
    }
    if (rows == null && height > (32768 ~/ cols!) * metrics.height) {
      height = (32768 ~/ cols) * metrics.height;
    }
    Widget child = SizedBox(width: width, height: height, child: view);
    if (height > box.maxHeight) {
      child = _scroll(child, Axis.vertical, _vertical);
    }
    if (width > box.maxWidth) {
      child = _scroll(child, Axis.horizontal, _horizontal);
    }
    return PageStorage(
        bucket: item._gridScroll,
        child: ScrollConfiguration(
            behavior:
                ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: Align(alignment: Alignment.topLeft, child: child)));
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        LayoutBuilder(builder: _grid),
        if (widget.showDimensions && !item.controller.closed)
          _ResizeStatus(
              id: item.id, dimensions: _applied, colors: widget.colors),
      ]);
}

class _ResizeStatus extends StatefulWidget {
  const _ResizeStatus(
      {required this.id, required this.dimensions, required this.colors});
  final int id;
  final TerminalDimensions dimensions;
  final Map<String, int?> colors;
  @override
  State<_ResizeStatus> createState() => _ResizeStatusState();
}

class _ResizeStatusState extends State<_ResizeStatus> {
  late final Duration _showAfter;
  Timer? _hide;
  bool _shown = false;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _showAfter = WidgetsBinding.instance.currentFrameTimeStamp +
        const Duration(seconds: 1);
  }

  @override
  void didUpdateWidget(_ResizeStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (WidgetsBinding.instance.currentFrameTimeStamp < _showAfter ||
        oldWidget.dimensions == widget.dimensions) {
      return;
    }
    _shown = _visible = true;
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 500), () {
      setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    final palette = WorkbenchColors.of(context);
    final contrast = palette['contrastBorder'];
    Color color(String id, Color fallback) {
      final argb = widget.colors['editorWidget.$id'];
      return argb == null ? fallback : Color(argb);
    }

    final size = widget.dimensions;
    return IgnorePointer(
        child: Center(
            child: AnimatedOpacity(
      duration: const Duration(milliseconds: 80),
      curve: Curves.easeOut,
      opacity: _visible ? 1 : 0,
      onEnd: () {
        if (!_visible) setState(() => _shown = false);
      },
      child: Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
            decoration: BoxDecoration(
              color: color('background', palette.background),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                  color: contrast ?? color('border', Colors.transparent)),
              boxShadow: contrast == null
                  ? const [
                      BoxShadow(
                          color: Color(0x80000000),
                          offset: Offset(0, 2),
                          blurRadius: 8)
                    ]
                  : null,
            ),
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('${size.cols} x ${size.rows}',
                    key: ValueKey('terminal-dimensions-${widget.id}'),
                    style: TextStyle(
                        color: color('foreground', palette.foreground),
                        fontSize: 11))),
          )),
    )));
  }
}
