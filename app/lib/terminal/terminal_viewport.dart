import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'terminal_echo.dart';
import 'terminal_grid_painter.dart';
import 'terminal_ime.dart';
import 'terminal_keys.dart';
import 'terminal_renderer.dart';
import 'terminal_view_controller.dart';

/// The owning session outlives this widget when hidden or reparented.
class TerminalViewport extends StatefulWidget {
  const TerminalViewport(
      {super.key,
      required this.controller,
      this.visible = true,
      this.focusNode,
      this.isWindowActive,
      this.onZoom,
      this.appearance,
      this.keyHandler,
      this.metrics = const TerminalMetrics(),
      this.onSelection});
  final TerminalSurface controller;
  final bool visible;
  final FocusNode? focusNode;
  final bool Function()? isWindowActive;
  final TerminalMetrics metrics;
  final TerminalAppearance? appearance;
  final TerminalKeyHandler? keyHandler;
  final ValueChanged<int>? onZoom;
  final ValueChanged<String>? onSelection;

  // Resolve commands in the engine hosting this node. A detached view must
  // not forward clipboard contents to another session that now has focus.
  static _TerminalViewportState? _focusedState(FocusNode node) {
    final context = node.context;
    if (!node.hasPrimaryFocus || context == null || !context.mounted) {
      return null;
    }
    final state = context.findAncestorStateOfType<_TerminalViewportState>();
    return state?._focus == node ? state : null;
  }

  static Future<bool> copyAndClear(FocusNode node) =>
      _focusedState(node)?._copy(clear: true) ?? Future.value(false);

  static bool sendSequence(FocusNode node, String text) {
    final view = _focusedState(node);
    return view != null &&
        view._acceptsInput &&
        view._ime?.composing != true &&
        view._sendInput(text);
  }

  static Future<bool> paste(FocusNode node) =>
      _focusedState(node)?._paste() ?? Future.value(false);

  static Future<bool> copySelection(FocusNode node) =>
      _focusedState(node)?._copy() ?? Future.value(false);

  @override
  State<TerminalViewport> createState() => _TerminalViewportState();
}

class _TerminalViewportState extends State<TerminalViewport>
    with WidgetsBindingObserver {
  final _local = FocusNode(debugLabel: 'terminal');
  final _glyphs = TerminalGlyphs();
  final _renderer = TerminalRenderer();

  void _configureRenderer() {
    unawaited(_renderer
        .configure(widget.appearance?.gpu ?? 'off', visible: widget.visible)
        .then((changed) {
      if (changed && mounted) setState(() {});
    }));
  }

  @override
  void didHaveMemoryPressure() {
    _renderer.contextLost();
    _glyphs.clear();
    if (mounted) setState(() {});
  }

  TerminalPosition? _anchor;
  GridSelection? _selection;
  TerminalDimensions? _pending;
  Timer? _blink;
  bool _showCursor = true;
  bool _resumed = true;
  TerminalPosition? _blinkPosition;

  void _stopBlink() {
    _blink?.cancel();
    _blink = null;
    _showCursor = true;
    _blinkPosition = null;
  }

  bool get _active =>
      _resumed &&
      _focus.hasPrimaryFocus &&
      (widget.isWindowActive?.call() ?? true);

  void _syncBlink(bool enabled) {
    final screen = widget.controller.screen;
    if (!enabled ||
        widget.controller.closed ||
        !screen.cursorVisible ||
        screen.cursor.x < 0 ||
        screen.cursor.x >= screen.cols) {
      _stopBlink();
      return;
    }
    if (_blinkPosition != screen.cursor) _stopBlink();
    _blinkPosition = screen.cursor;
    _blink ??= Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (!mounted || !_active || widget.controller.closed) {
        _stopBlink();
        if (mounted) setState(() {});
        return;
      }
      setState(() => _showCursor = !_showCursor);
    });
  }

  TerminalIme? _ime;
  TerminalEcho? _echo;

  void _discardEcho() {
    _echo?.reset();
    _echo = null;
  }

  void _cancelEcho() {
    final visible = _echo?.prediction != null;
    _echo?.reset();
    if (visible && mounted) setState(() {});
  }

  bool _sendInput(String text) {
    final owner = widget.controller;
    final accepted = owner.send(text);
    final settings = widget.appearance?.echo;
    if (!accepted ||
        _ime?.composing == true ||
        settings == null ||
        !settings.enabled()) {
      _cancelEcho();
      return accepted;
    }
    final echo = _echo ??= TerminalEcho(settings, () {
      if (mounted) setState(() {});
    });
    final previous = echo.prediction;
    echo.input(owner.screen, text);
    if (mounted && previous != echo.prediction) setState(() {});
    return true;
  }

  bool get _acceptsInput =>
      mounted && widget.visible && _active && !widget.controller.closed;

  void _dropInput() {
    _discardEcho();
    _ime?.close();
    _ime = null;
  }

  void _syncInput() {
    if (!_acceptsInput) {
      _dropInput();
      return;
    }
    if (_ime?.attached == true) return;
    _ime = TerminalIme(View.of(context).viewId, () => _acceptsInput, _sendInput,
        () {
      if (_ime?.composing == true) _echo?.reset();
      if (mounted) setState(() {});
    });
  }

  // Fixed dimensions may wrap the viewport in two scrollables. Their
  // paint transforms change without a terminal rebuild or cursor change.
  final _scrolls = <ScrollPosition>{};
  bool _positionPending = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final position in _scrolls) {
      position.removeListener(_schedulePosition);
    }
    _scrolls.clear();
    for (final axis in Axis.values) {
      final position = Scrollable.maybeOf(context, axis: axis)?.position;
      if (position != null && _scrolls.add(position)) {
        position.addListener(_schedulePosition);
      }
    }
  }

  void _schedulePosition() {
    if (_positionPending || !_acceptsInput) return;
    _positionPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _positionPending = false;
      if (!mounted) return;
      _syncInput();
      if (_ime != null) _positionInput();
    });
  }

  void _positionInput() {
    final box = context.findRenderObject();
    if (box is RenderBox) {
      _ime?.position(box, widget.metrics, widget.controller.screen.cursor);
    }
  }

  int _focusGeneration = 0;
  bool _pastePending = false;
  FocusNode get _focus => widget.focusNode ?? _local;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_changed);
    _configureRenderer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _focusGeneration++;
    _resumed = state == AppLifecycleState.resumed;
    if (!_resumed) _stopBlink();
    _syncInput();
    if (state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(
          _renderer.configure(widget.appearance?.gpu ?? 'off', visible: false));
    } else if (_resumed && !_renderer.accelerated) {
      _configureRenderer();
    }
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(TerminalViewport old) {
    super.didUpdateWidget(old);
    final replaced = !identical(old.controller, widget.controller);
    if (replaced || old.focusNode != widget.focusNode || !widget.visible) {
      _focusGeneration++;
      _dropInput();
    }
    if (replaced ||
        old.appearance != widget.appearance ||
        old.focusNode != widget.focusNode) {
      _stopBlink();
    }
    if (replaced) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
    if (replaced ||
        old.visible != widget.visible ||
        widget.metrics != old.metrics ||
        old.appearance?.wire != widget.appearance?.wire) {
      _discardEcho();
      _configureRenderer();
    }
    if (replaced || !widget.visible || widget.metrics != old.metrics) {
      _anchor = null;
      _selection = null;
      _pending = null;
      _glyphs.clear();
    }
    if (!widget.visible && _focus.hasFocus) _focus.unfocus();
  }

  @override
  void dispose() {
    _stopBlink();
    _dropInput();
    for (final position in _scrolls) {
      position.removeListener(_schedulePosition);
    }
    _scrolls.clear();
    _renderer.dispose();
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_changed);
    _local.dispose();
    _glyphs.clear();
    super.dispose();
  }

  void _changed() {
    if (!mounted || !widget.visible) return;
    if (widget.controller.closed) _dropInput();
    _echo?.observe(widget.controller.screen);
    if (_selection != null) widget.onSelection?.call('');
    setState(() {
      _selection = null;
      _anchor = null;
    });
  }

  bool get _canUseClipboard {
    if (_ime?.composing == true ||
        !mounted ||
        !widget.visible ||
        !_focus.hasPrimaryFocus ||
        widget.controller.closed) {
      return false;
    }
    final state = WidgetsBinding.instance.lifecycleState;
    return widget.isWindowActive?.call() ??
        (state == null || state == AppLifecycleState.resumed);
  }

  Future<bool> _copy({bool clear = false}) async {
    final selection = _selection;
    if (selection == null || !_canUseClipboard) return false;
    try {
      final text = selection.text(widget.controller.screen);
      await Clipboard.setData(ClipboardData(text: text));
      if (clear && mounted && identical(selection, _selection)) {
        setState(() => _selection = null);
        widget.onSelection?.call('');
      }
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> _paste() async {
    if (_pastePending || !_canUseClipboard) return false;
    _pastePending = true;
    final owner = widget.controller;
    final generation = _focusGeneration;
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text == null ||
          text.isEmpty ||
          text.length > 100000 ||
          !mounted ||
          generation != _focusGeneration ||
          !identical(owner, widget.controller) ||
          !_canUseClipboard) {
        return false;
      }
      final input = text.replaceAll('\r\n', '\r').replaceAll('\n', '\r');
      _cancelEcho();
      if (owner.screen.modes['paste'] != true) return owner.send(input);
      // A pasted escape must not end the bracketed block prematurely.
      final safe = input.replaceAll('\x1b', '\u241b');
      return owner.send('\x1b[200~$safe\x1b[201~');
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } finally {
      _pastePending = false;
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_acceptsInput) return KeyEventResult.ignored;
    _syncInput();
    if (_ime?.composing == true) {
      if (event.logicalKey != LogicalKeyboardKey.escape) {
        return KeyEventResult.skipRemainingHandlers;
      }
      _dropInput();
      setState(() {});
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final alt = keyboard.isAltPressed;
    final control = keyboard.isControlPressed;
    final shift = keyboard.isShiftPressed;
    final meta = keyboard.isMetaPressed;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final settings = widget.appearance?.keys ?? const TerminalKeySettings();
    // Windows may deliver the character after the physical AltGr event.
    if (key == LogicalKeyboardKey.process ||
        keyboard.isLogicalKeyPressed(LogicalKeyboardKey.altGraph) ||
        control &&
            keyboard.isLogicalKeyPressed(LogicalKeyboardKey.altRight) &&
            !keyboard.isLogicalKeyPressed(LogicalKeyboardKey.altLeft)) {
      return KeyEventResult.skipRemainingHandlers;
    }
    final handler = widget.keyHandler;
    if (handler != null) {
      if (handler(event, settings, _selection != null)) {
        return KeyEventResult.handled;
      }
    } else if (control && !alt && !meta) {
      // An embedded viewport without a workbench retains its clipboard keys.
      if (key == LogicalKeyboardKey.keyV &&
          settings.intercept(terminalPasteCommand)) {
        if (event is KeyDownEvent) unawaited(_paste());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC &&
          _selection != null &&
          settings.intercept(terminalCopyCommand)) {
        if (event is KeyDownEvent) unawaited(_copy());
        return KeyEventResult.handled;
      }
    }
    if (alt &&
        (!mac && settings.mnemonics ||
            defaultTargetPlatform == TargetPlatform.windows &&
                !control &&
                key == LogicalKeyboardKey.f4)) {
      return KeyEventResult.skipRemainingHandlers;
    }
    if (shift &&
        (key == LogicalKeyboardKey.pageUp ||
            key == LogicalKeyboardKey.pageDown)) {
      final lines = widget.controller.screen.height;
      widget.controller
          .scroll(key == LogicalKeyboardKey.pageUp ? -lines : lines);
      return KeyEventResult.handled;
    }
    final data = terminalKeySequence(key,
        cursor: widget.controller.screen.modes['cursor'] == true,
        control: control,
        alt: alt,
        shift: shift,
        meta: meta,
        mac: mac,
        optionIsMeta: settings.optionIsMeta);
    // Once resolved, never dispatch the same event again in an editor or
    // parent Focus, including on PTY backpressure. Native text commits are
    // owned by TerminalIme, not event.character.
    if (data == null) return KeyEventResult.skipRemainingHandlers;
    _sendInput(data);
    return KeyEventResult.handled;
  }

  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final keys = HardwareKeyboard.instance;
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? (keys.isMetaPressed || keys.isControlPressed)
        : keys.isControlPressed && !keys.isMetaPressed;
    if (modifier &&
        !keys.isAltPressed &&
        !keys.isShiftPressed &&
        widget.metrics.font?.wheelZoom == true &&
        widget.onZoom != null) {
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (!mounted ||
            !widget.visible ||
            widget.isWindowActive?.call() == false) {
          return;
        }
        widget.onZoom!(event.scrollDelta.dy < 0 ? 1 : -1);
      });
      return;
    }
    if (HardwareKeyboard.instance.isShiftPressed &&
        Scrollable.maybeOf(context, axis: Axis.horizontal) != null) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || !widget.visible) return;
      _cancelEcho();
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
    final focused = widget.visible && _active;
    if (!_acceptsInput) _dropInput();
    _schedulePosition();
    final input = _ime;
    final composing = input != null && input.composing;
    _syncBlink(focused &&
        widget.appearance?.blink == true &&
        TickerMode.valuesOf(context).enabled);
    if (!widget.visible) return const SizedBox.shrink();
    final screen = widget.controller.screen;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      onFocusChange: (_) {
        _focusGeneration++;
        if (mounted) {
          _syncInput();
          _schedulePosition();
        }
        if (mounted) setState(() {});
      },
      child: LayoutBuilder(builder: (context, constraints) {
        _layout(constraints.biggest);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: _scroll,
          onPointerDown: (event) {
            if (event.buttons & kPrimaryButton == 0) return;
            _cancelEcho();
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
                prediction: composing || !focused ? null : _echo?.prediction,
                renderer: _renderer,
                focused: focused,
                appearance: widget.appearance,
                showCursor: _showCursor && !composing,
                selection: _selection),
            foregroundPainter: composing
                ? TerminalPreedit(input.currentTextEditingValue, widget.metrics,
                    screen.cursor)
                : null,
            size: constraints.constrain(Size(screen.cols * widget.metrics.width,
                screen.height * widget.metrics.height)),
          )),
        );
      }),
    );
  }
}
