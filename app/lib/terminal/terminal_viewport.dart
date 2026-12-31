import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'terminal_grid_painter.dart';
import 'terminal_view_controller.dart';

/// The owning session outlives this widget when hidden or reparented.
class TerminalViewport extends StatefulWidget {
  const TerminalViewport(
      {super.key,
      required this.controller,
      this.visible = true,
      this.focusNode,
      this.metrics = const TerminalMetrics(),
      this.onSelection});
  final TerminalViewController controller;
  final bool visible;
  final FocusNode? focusNode;
  final TerminalMetrics metrics;
  final ValueChanged<String>? onSelection;
  @override
  State<TerminalViewport> createState() => _TerminalViewportState();
}

class _TerminalViewportState extends State<TerminalViewport> {
  final _local = FocusNode(debugLabel: 'terminal');
  final _glyphs = TerminalGlyphs();
  TerminalPosition? _anchor;
  GridSelection? _selection;
  TerminalDimensions? _pending;
  FocusNode get _focus => widget.focusNode ?? _local;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(TerminalViewport old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
    if (old.controller != widget.controller ||
        !widget.visible ||
        widget.metrics != old.metrics) {
      _anchor = null;
      _selection = null;
      _pending = null;
      _glyphs.clear();
    }
    if (!widget.visible && _focus.hasFocus) _focus.unfocus();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _local.dispose();
    _glyphs.clear();
    super.dispose();
  }

  void _changed() {
    if (!mounted || !widget.visible) return;
    if (_selection != null) widget.onSelection?.call('');
    setState(() {
      _selection = null;
      _anchor = null;
    });
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !widget.visible || widget.controller.closed) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isMetaPressed || keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final prefix =
        widget.controller.screen.modes['cursor'] == true ? '\x1bO' : '\x1b[';
    final data = keyboard.isControlPressed
        ? (event.logicalKey == LogicalKeyboardKey.keyC && _selection == null
            ? '\x03'
            : null)
        : switch (event.logicalKey) {
            LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => '\r',
            LogicalKeyboardKey.backspace => '\x7f',
            LogicalKeyboardKey.tab => '\t',
            LogicalKeyboardKey.escape => '\x1b',
            LogicalKeyboardKey.arrowUp => '${prefix}A',
            LogicalKeyboardKey.arrowDown => '${prefix}B',
            LogicalKeyboardKey.arrowRight => '${prefix}C',
            LogicalKeyboardKey.arrowLeft => '${prefix}D',
            _ => event.character,
          };
    if (data == null || !widget.controller.send(data)) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    if (HardwareKeyboard.instance.isShiftPressed &&
        Scrollable.maybeOf(context, axis: Axis.horizontal) != null) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || !widget.visible) return;
      final dy = event.scrollDelta.dy;
      widget.controller
          .scroll((dy.abs() / widget.metrics.height).ceil() * dy.sign.toInt());
    });
  }

  void _layout(Size size) {
    if (!size.isFinite || size.isEmpty) return;
    final next = widget.metrics.fit(size);
    if (next == _pending) return;
    _pending = next;
    final owner = widget.controller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          owner != widget.controller ||
          !widget.visible ||
          _pending != next) {
        return;
      }
      owner.resize(next.cols, next.rows);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    final screen = widget.controller.screen;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      onFocusChange: (_) {
        if (mounted) setState(() {});
      },
      child: LayoutBuilder(builder: (context, constraints) {
        _layout(constraints.biggest);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: _scroll,
          onPointerDown: (event) {
            if (event.buttons & kPrimaryButton == 0) return;
            _focus.requestFocus();
            _anchor = widget.metrics.hit(event.localPosition, screen);
            setState(() {
              _selection = null;
            });
            widget.onSelection?.call('');
          },
          onPointerMove: (event) {
            if (_anchor == null) return;
            final range = GridSelection(
                _anchor!, widget.metrics.hit(event.localPosition, screen));
            setState(() {
              _selection = range;
            });
            widget.onSelection?.call(range.text(screen));
          },
          onPointerUp: (_) => _anchor = null,
          onPointerCancel: (_) => _anchor = null,
          child: RepaintBoundary(
              child: CustomPaint(
            painter: TerminalGridPainter(screen, widget.metrics, _glyphs,
                focused: _focus.hasFocus, selection: _selection),
            size: constraints.constrain(Size(screen.cols * widget.metrics.width,
                screen.height * widget.metrics.height)),
          )),
        );
      }),
    );
  }
}
