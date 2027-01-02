import 'dart:async';
import 'dart:convert' show base64Encode;
import 'dart:io' show Platform, Process;
import 'package:path/path.dart' as path;
import '../theme/workbench_typography.dart';
import '../workbench/product_icon_theme.dart';
import 'terminal_run.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:material_ui/material_ui.dart'
    show
        PopupMenuItem,
        PopupMenuDivider,
        showMenu,
        Tooltip,
        AlertDialog,
        TextButton,
        showDialog;

import 'terminal_clipboard.dart';
import 'terminal_echo.dart';
import 'terminal_grid_painter.dart';
import 'terminal_find.dart';
import 'terminal_find_bar.dart';
import 'terminal_ime.dart';
import 'terminal_keys.dart';
import 'terminal_links.dart';
import 'terminal_pointer.dart';
import 'terminal_paste.dart';
import 'terminal_paste_prompt.dart';
import 'terminal_renderer.dart';
import 'terminal_sticky_settings.dart';
import 'terminal_view_controller.dart';

part 'terminal_selection.dart';
part 'terminal_link_hover.dart';
part 'terminal_marks.dart';
part 'terminal_decorations.dart';
part 'terminal_command_guide.dart';
part 'terminal_sticky_scroll.dart';

/// The owning session outlives this widget when hidden or reparented.
class TerminalViewport extends StatefulWidget {
  const TerminalViewport(
      {super.key,
      required this.controller,
      this.links,
      this.openLink,
      this.visible = true,
      this.workbenchGutter = false,
      this.focusNode,
      this.isWindowActive,
      this.onZoom,
      this.appearance,
      this.keyHandler,
      this.onRecent,
      this.tabFocus,
      this.metrics = const TerminalMetrics(),
      this.onSelection});
  final TerminalSurface controller;
  final TerminalLinkHints? links;
  final ValueChanged<TerminalPosition>? openLink;
  final bool visible;
  final bool workbenchGutter;
  final FocusNode? focusNode;
  final bool Function()? isWindowActive;
  final TerminalMetrics metrics;
  final TerminalAppearance? appearance;
  final TerminalKeyHandler? keyHandler;
  final ValueChanged<bool>? onRecent;
  final bool? tabFocus;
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

  static _TerminalViewportState? _findOwner(FocusNode node) {
    final context = node.context;
    if (context == null || !context.mounted) return null;
    final view = context.findAncestorStateOfType<_TerminalViewportState>();
    return view?._focus == node ? view : null;
  }

  // Reserve both lanes before the first shell output. Detecting OSC 633 or
  // toggling decorations must not reflow an already running ConPTY session.
  static const workbenchInsets = EdgeInsets.only(left: 20, right: 6);

  // Quick input owns focus during preview. Only paint while the original
  // viewport is still showing the command's buffer generation.
  static void previewRecent(FocusNode node, int content,
      {int? start, int? last}) {
    final state = _findOwner(node);
    if (state == null ||
        !state.mounted ||
        !state.widget.visible ||
        state._screen.content != content) {
      return;
    }
    final marks = state._marks..reset();
    marks.content = content;
    marks.highlight = start == null ? null : (row: start, last: last ?? start);
    state._refreshMarks();
  }

  static bool findVisible(FocusNode node) => _findOwner(node)?._find != null;
  static void findCommand(FocusNode node, String id) {
    final state = _findOwner(node);
    if (state != null) unawaited(state._findCommand(id));
  }

  static bool canMark(FocusNode node, String id) {
    final view = _focusedState(node);
    return view != null && _canNavigate(view._screen, id);
  }

  static Future<bool> markCommand(FocusNode node, String id) =>
      _focusedState(node)?._markCommand(id) ?? Future.value(false);

  static Future<bool> scrollToMark(FocusNode node, String start,
          {String? end, bool highlight = false}) =>
      _focusedState(node)
          ?._markCommand(null, start: start, end: end, highlight: highlight) ??
      Future.value(false);

  static Future<bool> copyAndClear(FocusNode node) =>
      _focusedState(node)?._copy(clear: true) ?? Future.value(false);

  static bool changeSelection(FocusNode node, {required bool all}) {
    final view = _focusedState(node);
    if (view == null || !view._canUseClipboard) return false;
    view._resetPointer();
    if (all) {
      view._selectAll();
      view._selectionFinished();
    } else {
      view._clearRange();
    }
    return true;
  }

  static bool sendSequence(FocusNode node, String text) {
    final view = _focusedState(node);
    return view != null &&
        view._acceptsInput &&
        view._ime?.composing != true &&
        view._sendInput(text);
  }

  static Future<bool> paste(FocusNode node) =>
      _focusedState(node)?._paste() ?? Future.value(false);

  static Future<bool> copyAsHtml(FocusNode node) =>
      _focusedState(node)?._copy(styled: true) ?? Future.value(false);

  static Future<bool> pastePrimary(FocusNode node) =>
      _focusedState(node)?._paste(primary: true) ?? Future.value(false);

  static Future<bool> copySelection(FocusNode node) =>
      _focusedState(node)?._copy() ?? Future.value(false);

  @override
  State<TerminalViewport> createState() => _TerminalViewportState();
}

class _TerminalViewportState extends State<TerminalViewport>
    with WidgetsBindingObserver, _TerminalSelection {
  final _local = FocusNode(debugLabel: 'terminal');
  final _glyphs = TerminalGlyphs();
  final _renderer = TerminalRenderer();
  final _marks = _MarkState();
  final _gridKey = GlobalKey();
  double? _guideY;

  void _hoverGuide(double? y) {
    if (!mounted || y == _guideY) return;
    final height = widget.metrics.height;
    final oldRow = _guideY == null ? null : (_guideY! / height).floor();
    _guideY = y;
    if (oldRow != (y == null ? null : (y / height).floor())) {
      setState(() {});
    }
  }

  void _refreshMarks() => setState(() {});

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
    if (accepted) {
      _marks.reset();
      _hoverGuide(null);
    }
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

  @override
  bool get _acceptsInput =>
      mounted &&
      widget.visible &&
      _active &&
      _prompt == null &&
      !widget.controller.closed;

  void _dropInput() {
    _resetPointer();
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
    final box = _gridKey.currentContext?.findRenderObject();
    if (box is RenderBox) {
      _ime?.position(box, widget.metrics, widget.controller.screen.cursor);
    }
  }

  TerminalFind? _find;

  void _releaseFind() {
    _find?.dispose();
    _find = null;
  }

  void _hideFind() {
    if (_find == null) return;
    setState(_releaseFind);
    _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _find == null) _syncInput();
    });
  }

  Future<void> _findCommand(String id) async {
    if (!widget.visible ||
        widget.controller.closed ||
        _prompt != null ||
        widget.controller is! TerminalSelectionSource) {
      return;
    }
    if (id == terminalFindHide) {
      _hideFind();
      return;
    }
    final old = _find;
    if (old != null) {
      old.command(id);
      return;
    }
    _dropInput();
    final selection = _selection;
    final state = _find = TerminalFind(widget.controller, () {
      if (mounted) setState(() {});
    });
    setState(() {});
    state.command(terminalFindFocus);
    if (id != terminalFindFocus &&
        id != terminalFindNext &&
        id != terminalFindPrevious) {
      state.command(id);
    }
    if (selection == null) return;
    final content = _screen.content;
    final text = await _readRange(selection);
    if (!mounted ||
        state != _find ||
        content != _screen.content ||
        text == null ||
        text.isEmpty ||
        text.length > 4096 ||
        text.contains('\n') ||
        text.contains('\r') ||
        state.input.text.isNotEmpty) {
      return;
    }
    state.input.text = text;
    state.command(terminalFindFocus);
    state.refresh(first: id == terminalFindNext);
  }

  int _focusGeneration = 0;
  bool _pastePending = false;
  TerminalPastePrompt? _prompt;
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
    if (!_resumed) {
      _guideY = null;
      _prompt?.cancel();
      _stopBlink();
    }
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
      _guideY = null;
      _marks.reset();
      _focusGeneration++;
      _prompt?.cancel();
      _releaseFind();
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
      _resetPointer();
      _forgetSelection();
      _pending = null;
      _glyphs.clear();
    }
    if (!widget.visible && _focus.hasFocus) _focus.unfocus();
  }

  @override
  void dispose() {
    _marks.reset();
    _stopBlink();
    _forgetSelection();
    _prompt?.cancel();
    _releaseFind();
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
    if (widget.controller.closed) {
      _prompt?.cancel();
      _releaseFind();
      _dropInput();
    } else {
      _find?.frame();
    }
    _checkMouseMode();
    _echo?.observe(widget.controller.screen);
    if (widget.controller.closed || _marks.content != _screen.content) {
      _marks.reset();
    }
    _selectionFrame();
    if (_origin == null) _anchor = null;
    setState(() {});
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

  TerminalClipboardOptions get _options =>
      widget.appearance?.clipboard ?? const TerminalClipboardOptions();

  bool get _linux => defaultTargetPlatform == TargetPlatform.linux;

  void _selectionFinished() {
    if (_find == null && _hasRange && (_options.auto || _linux)) {
      unawaited(_copy(automatic: true));
    }
  }

  Future<bool> _copy(
      {bool clear = false, bool styled = false, bool automatic = false}) async {
    if (!_hasRange || !_canUseClipboard) return false;
    final serial = _serial, generation = _focusGeneration;
    bool current() =>
        mounted &&
        generation == _focusGeneration &&
        serial == _serial &&
        _canUseClipboard;
    try {
      if (_expanding) await _resolution;
      final selection = _selection;
      if (selection == null || !current()) return false;
      if (styled) {
        final source = widget.controller;
        if (source is! TerminalSelectionSource) return false;
        final result = await (source as TerminalSelectionSource).selection({
          ..._query(selection.start, selection.end,
              selection.column ? 'column' : 'character', true),
          'styled': true,
        });
        if (!current() || result == null || !identical(selection, _selection)) {
          return false;
        }
        final text = result['text'], styles = result['styles'];
        if (text is! String || styles is! List) return false;
        final html = TerminalClipboard.html(text, styles,
            TerminalPalette(_screen.palette, widget.appearance, true));
        if (html == null) return false;
        return await TerminalClipboard.writeRich(text, html);
      }
      final text = await _readRange(selection);
      if (text == null || !current() || !identical(selection, _selection)) {
        return false;
      }
      if (automatic && _linux) {
        try {
          await TerminalClipboard.writePrimary(text);
        } on Object {
          // A missing PRIMARY backend does not disable explicit copy-on-selection.
        }
        if (!_options.auto || !current()) return false;
      }
      await Clipboard.setData(ClipboardData(text: text))
          .timeout(TerminalClipboard.timeout);
      if (clear && current() && identical(selection, _selection)) {
        _clearRange();
      }
      return true;
    } on Object {
      // Busy clipboard, unavailable native provider or stale session.
      return false;
    }
  }

  Future<bool> _paste({bool primary = false}) async {
    if (_pastePending || !_canUseClipboard || primary && !_linux) return false;
    _pastePending = true;
    final owner = widget.controller;
    final generation = _focusGeneration;
    try {
      final text = primary
          ? await TerminalClipboard.readPrimary()
          : (await Clipboard.getData(Clipboard.kTextPlain)
                  .timeout(TerminalClipboard.timeout))
              ?.text;
      bool current() =>
          mounted &&
          generation == _focusGeneration &&
          identical(owner, widget.controller) &&
          _canUseClipboard;
      if (!current()) return false;
      final bracketed = owner.screen.modes['paste'] == true;
      final options = _options;
      final plan = TerminalPaste.prepare(text,
          bracketed: bracketed, policy: options.warning);
      if (plan == null) return false;
      TerminalPasteChoice? choice;
      if (plan.preview != null) {
        if (!mounted) return false;
        final prompt = _prompt = TerminalPastePrompt();
        _dropInput();
        try {
          choice = await prompt.show(context, plan,
              canRemember: options.neverWarn != null);
        } finally {
          _prompt = null;
          if (mounted) _syncInput();
        }
        if (choice == null ||
            !current() ||
            bracketed != (owner.screen.modes['paste'] == true)) {
          return false;
        }
      }
      final input = plan.normalized(singleLine: choice?.singleLine == true);
      if (input.isEmpty) return false;
      _cancelEcho();
      final accepted = owner is TerminalPasteSink
          ? (owner as TerminalPasteSink).sendPaste(input, bracketed: bracketed)
          : owner.send(TerminalPaste.wrap(input, bracketed));
      if (accepted) _hoverGuide(null);
      if (accepted && choice?.remember == true) options.neverWarn?.call();
      return accepted;
    } on Object {
      return false;
    } finally {
      _pastePending = false;
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (_prompt case final prompt?) {
      prompt.key(event);
      return KeyEventResult.handled;
    }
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
    if (widget.keyHandler == null) {
      if ((mac ? meta && !control : control && !meta) &&
          !alt &&
          (shift ||
              MediaQuery.maybeOf(context)?.accessibleNavigation != true) &&
          (key == LogicalKeyboardKey.arrowUp ||
              key == LogicalKeyboardKey.arrowDown)) {
        final up = key == LogicalKeyboardKey.arrowUp;
        final id = shift
            ? (up ? terminalSelectPreviousCommand : terminalSelectNextCommand)
            : (up ? terminalPreviousCommand : terminalNextCommand);
        if (settings.intercept(id, meta: meta) && _canNavigate(_screen, id)) {
          if (event is KeyDownEvent) unawaited(_markCommand(id));
          return KeyEventResult.handled;
        }
      }
      String? find;
      if ((mac ? meta : control) &&
          !shift &&
          !alt &&
          key == LogicalKeyboardKey.keyF) {
        find = terminalFindFocus;
      } else if (key == LogicalKeyboardKey.f3) {
        find = shift ? terminalFindPrevious : terminalFindNext;
      } else if (_find != null && key == LogicalKeyboardKey.escape) {
        find = terminalFindHide;
      }
      if (find != null && settings.intercept(find, meta: meta)) {
        if (event is KeyDownEvent) unawaited(_findCommand(find));
        return KeyEventResult.handled;
      }
    }
    final handler = widget.keyHandler;
    if (handler != null) {
      if (handler(event, settings, _hasRange)) {
        return KeyEventResult.handled;
      }
    } else if (!alt &&
        !control &&
        !shift &&
        (mac &&
                meta &&
                key == LogicalKeyboardKey.keyA &&
                settings.intercept(terminalSelectAllCommand) ||
            !meta &&
                key == LogicalKeyboardKey.escape &&
                _hasRange &&
                settings.intercept(terminalClearSelectionCommand))) {
      if (event is KeyDownEvent) {
        TerminalViewport.changeSelection(node, all: meta);
      }
      return KeyEventResult.handled;
    } else if (control && !alt && !meta) {
      // An embedded viewport without a workbench retains its clipboard keys.
      if (key == LogicalKeyboardKey.keyV &&
          settings.intercept(terminalPasteCommand)) {
        if (event is KeyDownEvent) unawaited(_paste());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC &&
          _hasRange &&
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
    if (key == LogicalKeyboardKey.tab &&
        (widget.tabFocus ?? _pointerSettings.tabFocus) &&
        !control &&
        !meta &&
        !alt) {
      if (event is KeyDownEvent) {
        if (shift) {
          node.previousFocus();
        } else {
          node.nextFocus();
        }
      }
      return KeyEventResult.handled;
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

  TerminalPointerSettings get _pointerSettings =>
      widget.appearance?.pointer ?? const TerminalPointerSettings();
  (Object?, Object?, bool, int, int)? _mouseMode;
  int? _pressedPointer;
  int? _pressedButton;
  Duration? _altDown;
  (int, TerminalPosition)? _linkDown;
  bool get _linkModifier => _pointerSettings.altLink
      ? HardwareKeyboard.instance.isAltPressed
      : defaultTargetPlatform == TargetPlatform.macOS
          ? HardwareKeyboard.instance.isMetaPressed
          : HardwareKeyboard.instance.isControlPressed;
  String? _lastMove;
  double _fraction = 0;

  bool get _tracking => const ['x10', 'vt200', 'drag', 'any']
      .contains(widget.controller.screen.modes['mouse']);
  bool get _forceSelection => defaultTargetPlatform == TargetPlatform.macOS
      ? _pointerSettings.forceOption && HardwareKeyboard.instance.isAltPressed
      : HardwareKeyboard.instance.isShiftPressed;
  @override
  bool get _pointerAvailable =>
      mounted &&
      widget.visible &&
      _resumed &&
      widget.isWindowActive?.call() != false &&
      _ime?.composing != true;

  void _resetPointer() {
    _linkDown = null;
    _stopScrolling();
    _pressedPointer = null;
    _pressedButton = null;
    _altDown = null;
    _anchor = null;
    _lastMove = null;
    _fraction = 0;
  }

  void _checkMouseMode() {
    final s = widget.controller.screen;
    final mode =
        (s.modes['mouse'], s.modes['encoding'], s.alternate, s.cols, s.height);
    if (mode != _mouseMode) {
      _mouseMode = mode;
      _resetPointer();
    }
  }

  bool _report(PointerEvent event, TerminalMouseAction action,
      {int button = 3}) {
    _checkMouseMode();
    if (!_tracking || !_pointerAvailable || !_acceptsInput) return false;
    final keyboard = HardwareKeyboard.instance;
    final owner = widget.controller;
    final screen = owner.screen;
    final point = event.localPosition;
    final metrics = widget.metrics;
    final cell = metrics.hit(point, screen);
    final pixel = (
      x: point.dx.clamp(0, screen.cols * metrics.width - 0.000001).floor(),
      y: point.dy.clamp(0, screen.height * metrics.height - 0.000001).floor()
    );
    final report = terminalMouseReport(screen, action,
        cell: cell,
        pixel: pixel,
        button: button,
        control: keyboard.isControlPressed,
        alt: keyboard.isAltPressed,
        shift: keyboard.isShiftPressed);
    final moving = action == TerminalMouseAction.move;
    if (report == null || moving && _lastMove == report) return false;
    _cancelEcho();
    final sent = report.startsWith('\x1b[M') && owner is TerminalMouseInput
        ? (owner as TerminalMouseInput).sendMouse(report)
        : owner.send(report);
    if (sent) _lastMove = moving ? report : null;
    return sent;
  }

  void _pointerDown(PointerDownEvent event) {
    _checkMouseMode();
    if (!_pointerAvailable || _pressedPointer != null) return;
    final button = switch (event.buttons) {
      kPrimaryButton => 0,
      kMiddleMouseButton => 1,
      kSecondaryButton => 2,
      _ => null
    };
    if (button == null) return;
    _cancelEcho();
    _focus.requestFocus();
    final screen = widget.controller.screen;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (_tracking && !_forceSelection && !(button == 2 && shift)) {
      final mode = _mouseMode;
      _pressedPointer = event.pointer;
      void press() {
        if (!mounted ||
            _pressedPointer != event.pointer ||
            mode != _mouseMode) {
          return;
        }
        if (_report(event, TerminalMouseAction.press, button: button)) {
          _pressedButton = button;
        }
      }

      if (_focus.hasPrimaryFocus) {
        press();
      } else {
        scheduleMicrotask(press);
      }
      return;
    }
    if (button != 0) {
      final owner = widget.controller;
      scheduleMicrotask(() {
        if (mounted &&
            identical(owner, widget.controller) &&
            _canUseClipboard &&
            _pointerAvailable) {
          unawaited(_clipboardButton(button, event, shift));
        }
      });
      return;
    }
    _pressedPointer = event.pointer;
    final cell = widget.metrics.hit(event.localPosition, screen);
    if (!_tracking &&
        widget.openLink != null &&
        _linkModifier &&
        _find == null) {
      _linkDown = (screen.revision, cell);
      return;
    }
    _anchor = cell;
    if (!_tracking &&
        HardwareKeyboard.instance.isAltPressed &&
        _pointerSettings.altClick &&
        screen.base == screen.viewport) {
      _altDown = event.timeStamp;
    }
    final keyboard = HardwareKeyboard.instance;
    _beginSelection(_anchor!, event.timeStamp,
        column: keyboard.isAltPressed &&
            !(defaultTargetPlatform == TargetPlatform.macOS &&
                _pointerSettings.forceOption),
        extend: keyboard.isShiftPressed && !_tracking);
  }

  bool _menuOpen = false;

  Future<void> _clipboardButton(
      int button, PointerDownEvent event, bool shift) async {
    if (_menuOpen) return;
    if (button == 1) {
      if (_options.middlePaste || _linux) {
        await _paste(primary: !_options.middlePaste);
      }
      return;
    }
    final action = shift ? 'default' : _options.right;
    switch (action) {
      case 'nothing':
        return;
      case 'copyPaste':
        if (_hasRange) {
          await _copy(clear: true);
          return;
        }
        await _paste();
        return;
      case 'paste':
        final selected = _selection;
        if (await _paste() &&
            mounted &&
            defaultTargetPlatform == TargetPlatform.macOS &&
            identical(selected, _selection) &&
            selected != null) {
          _clearRange();
        }
        return;
    }

    if (!mounted || Navigator.maybeOf(context) == null) return;
    final owner = widget.controller;
    final epoch = _focusGeneration;
    bool valid() =>
        mounted &&
        identical(owner, widget.controller) &&
        epoch == _focusGeneration &&
        _canUseClipboard;
    _menuOpen = true;
    try {
      if (action == 'selectWord') {
        final cell = widget.metrics.hit(event.localPosition, _screen);
        if (await _wordForMenu(cell) && valid()) _selectionFinished();
      }
      if (!mounted || !valid()) return;
      final serial = _serial;
      final overlay =
          Overlay.of(context).context.findRenderObject()! as RenderBox;
      final selected = _hasRange;
      final command = await showMenu<String>(
          context: context,
          requestFocus: false,
          position: RelativeRect.fromRect(
              overlay.globalToLocal(event.position) & Size.zero,
              Offset.zero & overlay.size),
          items: [
            PopupMenuItem(
                value: terminalCopyCommand,
                enabled: selected,
                child: const Text('复制')),
            PopupMenuItem(
                value: terminalHtmlCommand,
                enabled: selected,
                child: const Text('复制为 HTML')),
            const PopupMenuItem(value: terminalPasteCommand, child: Text('粘贴')),
            if (_linux)
              const PopupMenuItem(
                  value: terminalPrimaryCommand, child: Text('粘贴选择剪贴板')),
            const PopupMenuDivider(),
            const PopupMenuItem(
                value: terminalSelectAllCommand, child: Text('全选')),
          ]);
      if (!valid()) return;
      switch (command) {
        case terminalCopyCommand:
        case terminalHtmlCommand:
          if (serial == _serial) {
            await _copy(styled: command == terminalHtmlCommand);
          }
        case terminalPasteCommand:
        case terminalPrimaryCommand:
          await _paste(primary: command == terminalPrimaryCommand);
        case terminalSelectAllCommand:
          TerminalViewport.changeSelection(_focus, all: true);
      }
    } finally {
      _menuOpen = false;
    }
  }

  void _pointerMove(PointerMoveEvent event) {
    _checkMouseMode();
    if (event.pointer != _pressedPointer || !_pointerAvailable) return;
    if (_linkDown case (_, final cell)) {
      if (widget.metrics.hit(event.localPosition, widget.controller.screen) !=
          cell) {
        _linkDown = null;
      }
      return;
    }
    if (_pressedButton case final button?) {
      _report(event, TerminalMouseAction.move, button: button);
      return;
    }
    final anchor = _anchor;
    if (anchor == null) return;
    final screen = widget.controller.screen;
    final target = widget.metrics.hit(event.localPosition, screen);
    if (target != anchor) _altDown = null;
    _dragSelection(event.localPosition, target);
  }

  void _pointerUp(PointerUpEvent event) {
    _checkMouseMode();
    if (event.pointer != _pressedPointer) return;
    if (_linkDown case (final revision, final cell)) {
      _resetPointer();
      final screen = widget.controller.screen;
      if (_pointerAvailable &&
          _linkModifier &&
          !_tracking &&
          !widget.controller.closed &&
          screen.revision == revision &&
          widget.metrics.hit(event.localPosition, screen) == cell) {
        widget.openLink?.call(cell);
      }
      return;
    }
    _stopScrolling();
    final button = _pressedButton, down = _altDown, anchor = _anchor;
    _pressedPointer = null;
    _pressedButton = null;
    _altDown = null;
    _anchor = null;
    if (!_pointerAvailable || !_acceptsInput) return;
    if (button != null) {
      _report(event, TerminalMouseAction.release, button: button);
      return;
    }
    if (anchor != null) _selectionFinished();
    if (down == null ||
        _tracking ||
        !_pointerSettings.altClick ||
        !HardwareKeyboard.instance.isAltPressed ||
        event.timeStamp - down >= const Duration(milliseconds: 500)) {
      return;
    }
    final screen = widget.controller.screen;
    final target = widget.metrics.hit(event.localPosition, screen);
    if (target != anchor) return;
    final data = terminalMoveTo(screen, target);
    if (data.isNotEmpty) _sendInput(data);
  }

  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dy == 0 ||
        !_pointerAvailable) {
      return;
    }
    _checkMouseMode();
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
      if (!_pointerAvailable) return;
      _cancelEcho();
      final dy = event.scrollDelta.dy;
      final screen = widget.controller.screen;
      final wheel = _tracking && screen.modes['mouse'] != 'x10';
      final options = _pointerSettings;
      final fast =
          keys.isAltPressed || keys.isControlPressed || keys.isShiftPressed;
      final lines = dy /
          widget.metrics.height *
          options.sensitivity *
          (fast ? options.fast : 1);
      if (!lines.isFinite || lines == 0) return;
      if (wheel || screen.alternate) {
        if (!_acceptsInput || keys.isShiftPressed) return;
        _fraction += lines * (dy.abs() < 50 ? 0.3 : 1);
        if (_fraction.abs() < 1) return;
        _fraction = _fraction.remainder(1.0);
        if (wheel) {
          _report(
              event,
              dy < 0
                  ? TerminalMouseAction.wheelUp
                  : TerminalMouseAction.wheelDown);
        } else {
          _sendInput((screen.modes['cursor'] == true ? '\x1bO' : '\x1b[') +
              (dy < 0 ? 'A' : 'B'));
        }
        return;
      }
      widget.controller.scroll(lines.abs().ceil() * lines.sign.toInt());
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
      onFocusChange: (focused) {
        if (!focused) {
          _prompt?.cancel();
          _releaseFind();
        }
        _focusGeneration++;
        if (mounted) {
          _syncInput();
          _schedulePosition();
        }
        if (mounted) setState(() {});
      },
      child: LayoutBuilder(builder: (context, constraints) {
        final insets = widget.workbenchGutter
            ? TerminalViewport.workbenchInsets
            : EdgeInsets.zero;
        final inner = constraints.deflate(insets);
        _layout(inner.biggest);
        final grid = Listener(
          key: _gridKey,
          behavior: HitTestBehavior.opaque,
          onPointerSignal: _scroll,
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerHover: (event) => _report(event, TerminalMouseAction.move),
          onPointerUp: _pointerUp,
          onPointerCancel: (_) => _resetPointer(),
          child: RepaintBoundary(
              child: CustomPaint(
            painter: TerminalGridPainter(screen, widget.metrics, _glyphs,
                prediction: composing || !focused ? null : _echo?.prediction,
                renderer: _renderer,
                focused: focused,
                appearance: widget.appearance,
                showCursor: _showCursor && !composing,
                selection: _selection?.projected(screen.viewport)),
            foregroundPainter: _find != null
                ? TerminalFindPainter(_find!, widget.metrics, widget.appearance)
                : composing
                    ? TerminalPreedit(input.currentTextEditingValue,
                        widget.metrics, screen.cursor)
                    : _markPainter(),
            size: inner.constrain(Size(screen.cols * widget.metrics.width,
                screen.height * widget.metrics.height)),
          )),
        );
        final search = _find;
        final detector = widget.links;
        final content = detector == null ||
                composing ||
                search != null ||
                widget.controller.closed
            ? grid
            : _LinkHover(
                detector: detector,
                modifier: widget.openLink == null
                    ? null
                    : _pointerSettings.altLink
                        ? defaultTargetPlatform == TargetPlatform.macOS
                            ? 'Option'
                            : 'Alt'
                        : defaultTargetPlatform == TargetPlatform.macOS
                            ? 'Cmd'
                            : 'Ctrl',
                metrics: widget.metrics,
                active: () => _pointerAvailable && !_tracking,
                child: grid);
        final decorated =
            insets.horizontal == 0 ? content : _decorate(content, insets);
        final header = search == null &&
                !composing &&
                _resumed &&
                !widget.controller.closed &&
                TickerMode.valuesOf(context).enabled
            ? _stickyHeader(inner.biggest, insets)
            : null;
        if (search == null) {
          return header == null
              ? decorated
              : Stack(fit: StackFit.passthrough, children: [decorated, header]);
        }
        final top = search.active?.start.y;
        final below =
            top != null && top - screen.viewport < 3 && screen.height > 4;
        return Stack(fit: StackFit.passthrough, children: [
          decorated,
          Positioned(
              right: 0,
              top: below ? null : 0,
              bottom: below ? 0 : null,
              width: constraints.maxWidth.clamp(0.0, 440.0),
              child: TerminalFindBar(search, _hideFind)),
        ]);
      }),
    );
  }
}
