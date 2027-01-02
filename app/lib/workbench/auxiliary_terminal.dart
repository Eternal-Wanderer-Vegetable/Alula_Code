import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../terminal/terminal_grid_painter.dart';
import '../terminal/terminal_view_controller.dart';
import '../terminal/terminal_viewport.dart';
import '../terminal/terminal_keys.dart';
import '../terminal/terminal_links.dart';
import '../terminal/terminal_paste.dart';
import 'context_keys.dart';
import 'keybindings.dart';
import 'desktop_window.dart';

/// The child engine owns only a view. The PTY and all close decisions stay in
/// the workbench that issued [token].
Future<void> runAuxiliaryTerminalEngine({
  required String windowId,
  required void Function(Future<Object?> Function(Object?)) bind,
  required Future<Object?> Function(Map<String, Object>) request,
  required String token,
  required String name,
  required bool compact,
}) async {
  await windowManager.ensureInitialized();
  try {
    await windowManager.setPreventClose(true);
    await windowManager.waitUntilReadyToShow(
      WindowOptions(
        title: name,
        titleBarStyle: TitleBarStyle.normal,
        minimumSize: const Size(320, 180),
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: _AuxiliaryTerminalWindow(
        windowId: windowId,
        bind: bind,
        request: request,
        token: token,
        compact: compact,
      ),
    ));
  } on Object {
    await windowManager.destroy();
  }
}

class _AuxiliaryTerminalSurface extends ChangeNotifier
    implements
        TerminalSurface,
        TerminalLinkHints,
        TerminalMouseInput,
        TerminalSelectionSource,
        TerminalPasteSink {
  _AuxiliaryTerminalSurface(
      this.screen, this.closed, this._queue, this.selectionQuery);
  final Future<Map<String, Object?>?> Function(Map<String, Object?>)
      selectionQuery;
  @override
  Future<Map<String, Object?>?> selection(Map<String, Object?> query) =>
      selectionQuery(query);

  @override
  final TerminalScreen screen;
  int _hoverGeneration = 0;
  @override
  TerminalSurface get owner => this;
  @override
  void cancel() {
    _hoverGeneration++;
  }

  @override
  Future<List<TerminalLinkSpan>> hint(TerminalPosition cell) async {
    final generation = ++_hoverGeneration;
    final revision = screen.revision;
    final data = await selectionQuery({
      'linkCell': [cell.x, cell.y],
      'revision': revision
    });
    if (closed ||
        generation != _hoverGeneration ||
        screen.revision != revision ||
        data?['revision'] != revision) {
      return const [];
    }
    return [
      for (final raw in data?['spans'] as List? ?? const [])
        if (raw case [int row, int left, int right, int start, int end])
          (row: row, left: left, right: right, start: start, end: end)
    ];
  }

  @override
  bool closed;
  final bool Function(String, Map<String, Object>) _queue;

  void apply(Map<String, Object?> frame, bool exited) {
    final changed = screen.apply(frame);
    final wasClosed = closed;
    closed = exited;
    if (changed || wasClosed != closed) notifyListeners();
  }

  @override
  bool send(String text) =>
      !closed && text.isNotEmpty && _queue('input', {'text': text});

  @override
  bool sendPaste(String text, {required bool bracketed}) =>
      !closed && _queue('paste', {'value': text, 'bracketed': bracketed});

  @override
  bool sendMouse(String report) =>
      !closed && _queue('input', {'text': report, 'binaryMouse': true});

  @override
  void resize(int cols, int rows) {
    if (!closed) _queue('resize', {'cols': cols, 'rows': rows});
  }

  @override
  void scroll(int lines) {
    if (!closed) _queue('scroll', {'lines': lines});
  }
}

class _AuxiliaryTerminalWindow extends StatefulWidget {
  const _AuxiliaryTerminalWindow({
    required this.windowId,
    required this.bind,
    required this.request,
    required this.token,
    required this.compact,
  });

  final String windowId;
  final void Function(Future<Object?> Function(Object?)) bind;
  final Future<Object?> Function(Map<String, Object>) request;
  final String token;
  final bool compact;

  @override
  State<_AuxiliaryTerminalWindow> createState() =>
      _AuxiliaryTerminalWindowState();
}

class _AuxiliaryTerminalWindowState extends State<_AuxiliaryTerminalWindow>
    with WindowListener {
  final _focus = FocusNode(debugLabel: 'auxiliary-terminal');
  final _pending = Queue<Map<String, Object>>();
  late final Timer _firstFrame;
  _AuxiliaryTerminalSurface? _surface;
  int? _id, _pid, _cols, _rows;
  TerminalFontSettings? _font;
  TerminalAppearance? _appearance;
  final _keys = KeybindingSet.load();
  final _keyContext = ContextKeyService();
  String? _shellType;
  bool? _tabOverride;
  String? _title, _waitMessage;
  bool _nativeFocus = false;
  bool _ending = false;
  bool _sending = false;
  bool _deciding = false;
  int _queuedBytes = 0;
  bool _pasteQueued = false;
  PointerDownEvent? _drag;

  bool get _active => !_ending && _nativeFocus && _focus.hasFocus;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _focus.addListener(_publishFocus);
    FocusManager.instance.addEarlyKeyEventHandler(_cancelDrag);
    _firstFrame = Timer(const Duration(seconds: 15), _finish);
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      _nativeFocus = await windowManager.isFocused();
      if (_ending) return;
      widget.bind(_update);
    } on Object {
      await _finish();
    }
  }

  @override
  void dispose() {
    _ending = true;
    _firstFrame.cancel();
    _pending.clear();
    windowManager.removeListener(this);
    FocusManager.instance.removeEarlyKeyEventHandler(_cancelDrag);
    _keyContext.dispose();
    _focus.dispose();
    _surface?.dispose();
    super.dispose();
  }

  Future<Object?> _update(Object? args) async {
    if (_ending || args is! Map || args['token'] != widget.token) {
      return false;
    }
    switch (args['op']) {
      case 'ready':
        return true;
      case 'status':
        final surface = _surface;
        return {
          'focused': _nativeFocus,
          'terminalEditorFocus': _active,
          'id': _id,
          'pid': _pid,
          'cols': surface?.screen.cols,
          'rows': surface?.screen.height,
          'title': _title,
          'dpr': View.of(context).devicePixelRatio,
          'revision': surface?.screen.revision,
          'closed': surface?.closed ?? false,
        };
      case 'focus':
        await _activate();
        return !_ending;
      case 'dispose':
        await _finish();
        return true;
      case 'frame':
        try {
          final data =
              jsonDecode(args['data'] as String) as Map<String, Object?>;
          _apply(data);
          return true;
        } on Object {
          await _finish();
          return false;
        }
    }
    return false;
  }

  void _apply(Map<String, Object?> data) {
    final frame = data['frame'] as Map<String, Object?>;
    final id = data['id'] as int;
    final pid = data['pid'] as int;
    if (frame['full'] != true || _id != null && (_id != id || _pid != pid)) {
      throw const FormatException('Invalid terminal window frame');
    }
    final title = data['title'] as String;
    _shellType = data['shellType'] as String?;
    final wire = data['font'] as String;
    final theme = data['appearance'] as String;
    final colorsChanged = _appearance?.wire != theme;
    if (colorsChanged) {
      final next = TerminalAppearance.decode(theme, toggleSticky: () {
        if (_active && !_deciding) _queue('toggleSticky', const {});
      }, changeDecorations: (mode) {
        if (_active && !_deciding) _queue('decorations', {'mode': mode});
      }, neverWarn: () {
        if (_active && !_deciding) _queue('neverWarn', const {});
      });
      if (_appearance?.pointer.tabFocus != next.pointer.tabFocus) {
        _tabOverride = null;
      }
      _appearance = next;
    }
    final fontChanged = _font?.wire != wire;
    if (fontChanged) _font = TerminalFontSettings.decode(wire);
    final closed = data['closed'] as bool;
    final wait = closed ? data['waitMessage'] as String? : null;
    final cols = data['fixedCols'] as int?;
    final rows = data['fixedRows'] as int?;
    final surface = _surface;
    if (surface == null) {
      _surface = _AuxiliaryTerminalSurface(
          TerminalScreen(frame), closed, _queue, (query) async {
        if (!_active || _deciding) return null;
        try {
          final result = await widget.request({
            'windowId': widget.windowId,
            'token': widget.token,
            'op': 'selection',
            'query': query
          }).timeout(const Duration(seconds: 5));
          return _active && !_deciding && result is Map<String, Object?>
              ? result
              : null;
        } on Object {
          return null;
        }
      });
      _firstFrame.cancel();
      _id = id;
      _pid = pid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_ending) return;
        _focusTerminal();
      });
    } else {
      final wasClosed = surface.closed;
      surface.apply(frame, closed);
      // Ordinary output invalidates only TerminalViewport.
      if (!colorsChanged &&
          !fontChanged &&
          wasClosed == closed &&
          (_title, _waitMessage, _cols, _rows) == (title, wait, cols, rows)) {
        return;
      }
    }
    if (_title != title) {
      unawaited(windowManager.setTitle(title).catchError((Object _) {}));
    }
    setState(() {
      _title = title;
      _waitMessage = wait;
      _cols = cols;
      _rows = rows;
    });
  }

  /// Keep one request in flight, including ownership changes. An accepted move
  /// must not overtake earlier keystrokes. Coalesce repeated geometry events.
  bool _queue(String op, Map<String, Object> values) {
    if (_ending || _surface == null) return false;
    if (op == 'paste') {
      final text = values['value'] as String;
      if (!_active ||
          _deciding ||
          _pasteQueued ||
          _pending.length >= 256 ||
          text.isEmpty ||
          text.length > TerminalPaste.maxUnits) {
        return false;
      }
      _pasteQueued = true;
    } else if (op == 'input') {
      final text = values['text'] as String;
      if (!_active ||
          _deciding ||
          text.length > 100000 ||
          _pending.length >= 256) {
        return false;
      }
      final bytes = utf8.encode(text).length;
      if (_queuedBytes + bytes > 100000) return false;
      _queuedBytes += bytes;
    } else if (op != 'zoom' &&
        _pending.isNotEmpty &&
        _pending.last['op'] == op) {
      final previous = _pending.removeLast();
      if (op == 'scroll') {
        values['lines'] =
            ((previous['lines'] as int) + (values['lines'] as int))
                .clamp(-100000, 100000);
      }
    } else if (_pending.length >= 260 && !_actions.contains(op)) {
      return false;
    }
    _pending.add({'op': op, ...values});
    if (!_sending) unawaited(_drain());
    return true;
  }

  static const _actions = {'restore', 'panel', 'drop', 'kill', 'close', 'new'};

  void _action(String op, [Map<String, Object> args = const {}]) {
    if (_ending || _deciding || _surface == null) return;
    _deciding = true;
    _drag = null;
    _queue(op, args);
  }

  Future<void> _drain() async {
    _sending = true;
    try {
      while (!_ending && _pending.isNotEmpty) {
        final message = _pending.removeFirst();
        final op = message['op'];
        final accepted = await widget.request({
          'windowId': widget.windowId,
          'token': widget.token,
          ...message,
        }).timeout(_actions.contains(op)
            ? const Duration(minutes: 5) // user confirmation may be open
            : const Duration(seconds: 5));
        if (_ending) return;
        if (op == 'paste') {
          // Only one paste can be outstanding. Its opt-out is queued
          // synchronously behind it, before the owner's response arrives.
          if (accepted != true) {
            _pending.removeWhere((next) => next['op'] == 'neverWarn');
          }
          _pasteQueued = false;
        }
        if (message['text'] case final String text) {
          _queuedBytes -= utf8.encode(text).length;
        }
        if (_actions.contains(op)) {
          if (accepted == true && op != 'new') {
            await _finish();
            return;
          }
          _deciding = false;
          if (accepted != true) await _activate();
        }
      }
    } on Object {
      // Never retry uncertain input or terminate the owner's PTY.
      await _finish();
    } finally {
      _sending = false;
    }
  }

  void _publishFocus() => _queue('focus', {'focused': _active});

  void _focusTerminal() {
    if (_ending || _surface == null) return;
    _focus.requestFocus();
    // A newly requested node gains primary focus in a microtask. Its listener
    // queues focus(true) before keyboard input. An already focused node will
    // not notify when only the native window regains focus.
    if (_focus.hasPrimaryFocus || !_nativeFocus) _publishFocus();
  }

  @override
  void onWindowFocus() {
    if (!mounted || _ending) return;
    setState(() => _nativeFocus = true);
    _focusTerminal();
  }

  @override
  void onWindowBlur() {
    if (!mounted || _ending) return;
    setState(() => _nativeFocus = false);
    _drag = null;
    _publishFocus();
  }

  @override
  void onWindowClose() {
    if (_surface == null) {
      unawaited(_finish());
    } else {
      _action('close');
    }
  }

  Future<void> _activate() async {
    await windowManager.show();
    if (_ending) return;
    await windowManager.focus();
    _focusTerminal();
  }

  Future<void> _finish() async {
    if (_ending) return;
    _ending = true;
    _firstFrame.cancel();
    _pending.clear();
    try {
      await windowManager.hide();
    } on Object {
      // A native close can arrive before the channel acknowledgement.
    }
    // Let the method reply leave this engine before destroying its window.
    Timer.run(() async {
      try {
        await windowManager.destroy();
      } on Object {
        // A failed native close must not leave a hidden, unclosable window.
        try {
          await windowManager.setPreventClose(false);
          await windowManager.show();
        } on Object {
          // This engine's window was already destroyed.
        }
      }
    });
  }

  KeyEventResult _cancelDrag(KeyEvent event) {
    if (_drag == null || event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _drag = null;
    return KeyEventResult.handled;
  }

  Future<void> _released(PointerUpEvent event) async {
    final start = _drag;
    if (start == null || event.pointer != start.pointer) return;
    _drag = null;
    if ((start.position - event.position).distance < kTouchSlop) return;
    try {
      final point = await windowManager.getCursorScreenPoint();
      final bounds = await windowManager.getBounds();
      if (!_ending && _nativeFocus && !bounds.contains(point)) {
        _action('drop', {'x': point.dx, 'y': point.dy});
      }
    } on Object {
      // Without screen coordinates the owner cannot validate the target.
    }
  }

  bool _localKey(KeyEvent event, TerminalKeySettings settings, bool selected) {
    final chord = KeyChord.fromEvent(event);
    final binding = _keys.bindingForChord(chord,
        matchesWhen: (when) => _keyContext.matches(when, overrides: {
              'terminalFocus': true,
              'terminalFocusInAny': true,
              'terminalEditorFocus': true,
              'terminalFindVisible': TerminalViewport.findVisible(_focus),
              'terminalTextSelected': selected,
              'terminalShellType': _shellType,
              'terminalShellIntegrationEnabled': _surface?.closed == false &&
                  _surface?.screen.integration.protocol == '633',
            }));
    final id = binding?.commandId;
    if (id == null || !settings.intercept(id, meta: chord.meta)) {
      // Ctrl+Shift+W is a native child-window operation.
      return !settings.sendToShell &&
          chord.shift &&
          chord.key == LogicalKeyboardKey.keyW &&
          _key(_focus, event) == KeyEventResult.handled;
    }
    if (terminalLinkCommands.containsKey(id)) {
      if (event is KeyDownEvent && _active && !_deciding) {
        _queue(
            'openLink', {'command': id, 'revision': _surface!.screen.revision});
      }
      return true;
    }
    if (terminalRecentCommands.containsKey(id)) {
      if (event is KeyDownEvent && _active && !_deciding) {
        _queue('recent', {'directories': id == terminalRecentDirectory});
      }
      return true;
    }
    if (terminalMarkCommands.containsKey(id)) {
      if (!TerminalViewport.canMark(_focus, id)) return false;
      if (event is KeyDownEvent) {
        unawaited(TerminalViewport.markCommand(_focus, id));
      }
      return true;
    }
    if (terminalFindCommands.containsKey(id)) {
      if (event is KeyDownEvent) TerminalViewport.findCommand(_focus, id);
      return true;
    }
    switch (id) {
      case terminalSelectAllCommand:
      case terminalClearSelectionCommand:
        if (event is KeyDownEvent) {
          TerminalViewport.changeSelection(_focus,
              all: id == terminalSelectAllCommand);
        }
      case terminalTabModeCommand:
        if (event is KeyDownEvent) {
          setState(() =>
              _tabOverride = !(_tabOverride ?? _appearance!.pointer.tabFocus));
        }
      case sendSequenceCommand:
        if (binding?.arguments case {'text': final String text}) {
          TerminalViewport.sendSequence(_focus, text);
        }
      case copyClearCommand:
        if (event is KeyDownEvent) {
          unawaited(TerminalViewport.copyAndClear(_focus));
        }
      case terminalCopyCommand:
        if (event is KeyDownEvent) {
          unawaited(TerminalViewport.copySelection(_focus));
        }
      case terminalHtmlCommand:
        if (event is KeyDownEvent) {
          unawaited(TerminalViewport.copyAsHtml(_focus));
        }
      case terminalPrimaryCommand:
        if (event is KeyDownEvent) {
          unawaited(TerminalViewport.pastePrimary(_focus));
        }
      case terminalPasteCommand:
        if (event is KeyDownEvent) unawaited(TerminalViewport.paste(_focus));
      case 'workbench.action.terminal.new':
      case 'workbench.action.terminal.killEditor':
        if (event is KeyDownEvent) _key(_focus, event);
      default:
        return false;
    }
    return true;
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent || !_active || _deciding) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final command =
        Platform.isMacOS ? keys.isMetaPressed : keys.isControlPressed;
    if (command && !keys.isAltPressed && key == LogicalKeyboardKey.keyW) {
      _action(keys.isShiftPressed ? 'close' : 'kill');
    } else if (command &&
        keys.isShiftPressed &&
        key == LogicalKeyboardKey.backquote) {
      _action('new');
    } else if (keys.isControlPressed &&
        !keys.isShiftPressed &&
        !keys.isAltPressed &&
        key == LogicalKeyboardKey.f4) {
      _action('kill');
    } else if (_surface?.closed == true &&
        !const [
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.shiftRight,
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.controlRight,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.metaRight,
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.altRight,
        ].contains(key)) {
      _action('kill');
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _viewport(BuildContext context, BoxConstraints box) {
    final metrics =
        TerminalMetrics.measure(_font!, MediaQuery.devicePixelRatioOf(context));
    Widget child = TerminalViewport(
      workbenchGutter: true,
      controller: _surface!,
      links: _surface!,
      openLink: (cell) {
        if (_active && !_deciding) {
          _queue('openLink', {
            'cell': [cell.x, cell.y],
            'revision': _surface!.screen.revision
          });
        }
      },
      metrics: metrics,
      appearance: _appearance,
      keyHandler: _localKey,
      onRecent: (directories) {
        if (_active && !_deciding) {
          _queue('recent', {'directories': directories});
        }
      },
      tabFocus: _tabOverride,
      onZoom: (delta) => _queue('zoom', {'delta': delta}),
      focusNode: _focus,
      isWindowActive: () => !_ending && _nativeFocus && !_deciding,
    );
    final extra = TerminalViewport.workbenchInsets.horizontal;
    final cols = _cols, rows = _rows;
    if (cols == null && rows == null) return child;
    final width = cols == null
        ? math.min(box.maxWidth, (32768 ~/ rows!) * metrics.width + extra)
        : cols * metrics.width + extra;
    final height = rows == null
        ? math.min(box.maxHeight, (32768 ~/ cols!) * metrics.height)
        : rows * metrics.height;
    child = SizedBox(width: width, height: height, child: child);
    if (height > box.maxHeight) {
      child = SingleChildScrollView(primary: false, child: child);
    }
    if (width > box.maxWidth) {
      child = SingleChildScrollView(
          primary: false, scrollDirection: Axis.horizontal, child: child);
    }
    return Align(alignment: Alignment.topLeft, child: child);
  }

  static const _tools = {
    'new': ('新建终端窗口', Icons.add),
    'restore': ('移回编辑器区域', Icons.tab),
    'panel': ('移到面板', Icons.vertical_align_bottom),
    'kill': ('终止终端', Icons.delete_outline),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xff1e1e1e),
        body: _surface == null
            ? const Center(child: CircularProgressIndicator())
            : Focus(
                canRequestFocus: false,
                onKeyEvent: _key,
                child: Column(children: [
                  if (!widget.compact)
                    Material(
                        color: const Color(0xff252526),
                        child: Row(children: [
                          Expanded(
                              child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (event) {
                              _drag = event.buttons == kPrimaryButton &&
                                      _drag == null
                                  ? event
                                  : null;
                              _focus.requestFocus();
                            },
                            onPointerCancel: (_) => _drag = null,
                            onPointerUp: _released,
                            child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(_title!,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1)),
                          )),
                          for (final entry in _tools.entries)
                            IconButton(
                                tooltip: entry.value.$1,
                                icon: Icon(entry.value.$2, size: 17),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _action(entry.key)),
                        ])),
                  Expanded(
                      child: Stack(fit: StackFit.expand, children: [
                    LayoutBuilder(builder: _viewport),
                    if (widget.compact)
                      Positioned(
                          right: 0,
                          top: 0,
                          child: PopupMenuButton<String>(
                            tooltip: '终端操作',
                            onSelected: _action,
                            itemBuilder: (_) => [
                              for (final entry in _tools.entries)
                                PopupMenuItem(
                                    value: entry.key,
                                    child: Text(entry.value.$1)),
                            ],
                          )),
                    if (_waitMessage case final message?)
                      Align(
                          alignment: Alignment.bottomLeft,
                          child: Material(
                              color: const Color(0xff252526),
                              child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Text(message)))),
                  ])),
                ])),
      );
}
