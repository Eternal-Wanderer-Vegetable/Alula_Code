import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../bridge/alula_terminal.dart';
import 'terminal_paste.dart';
import 'terminal_history.dart';
import 'terminal_integration.dart';

typedef TerminalPosition = ({int x, int y});
typedef TerminalDimensions = ({int cols, int rows});

class TerminalRow {
  TerminalRow(TerminalJson row)
      : text = row['text'] as String,
        printed = row['printed'] as int?,
        wrapped = row['wrapped'] as bool,
        spans = _runs(row['spans']),
        styles = _runs(row['styles']);
  final String text;
  final bool wrapped;
  final int? printed;
  // [first column, exclusive end, first UTF-16 unit, exclusive end].
  final List<List<int>> spans;
  // [exclusive column, style bits, foreground, background].
  final List<List<int>> styles;

  static List<List<int>> _runs(Object? raw) =>
      (raw as List).map((r) => (r as List).cast<int>()).toList(growable: false);

  List<int> hit(int column) =>
      spans.firstWhere((span) => column < span[1], orElse: () => spans.last);
}

/// A single visible page. History, cursor modes and wrapping remain native.
class TerminalScreen {
  TerminalScreen(TerminalJson initial) {
    apply(initial);
  }

  int revision = 0;
  int content = 0;
  int cols = 0;
  int height = 0;
  int base = 0;
  int viewport = 0;
  int fullFrames = 0;
  bool alternate = false;
  TerminalJson? sticky;
  TerminalJson? links;
  bool continues = false;
  List<TerminalJson> decorations = const [];
  ShellCapabilities integration = shellCapabilities(null);
  String title = '';
  late TerminalJson modes;
  late TerminalJson palette;
  late List<TerminalRow> rows;
  late TerminalPosition cursor;

  bool get cursorVisible =>
      modes['visible'] == true && cursor.y >= 0 && cursor.y < height;

  /// A self-contained full frame for a second view. Only the visible page
  /// crosses the window boundary. [apply] replaces changed rows and palettes,
  /// so unchanged runs can be serialized directly without copying history.
  TerminalJson snapshot() => {
        'revision': revision,
        'content': content,
        'full': true,
        'cols': cols,
        'height': height,
        'base': base,
        'viewport': viewport,
        'title': title,
        if (integration.detected) 'integration': integration.toJson(),
        'alternate': alternate,
        if (sticky != null) 'sticky': sticky,
        if (links != null) 'links': links,
        if (continues) 'continues': true,
        if (decorations.isNotEmpty) 'decorations': decorations,
        'modes': modes,
        'palette': palette,
        'cursor': [cursor.x, cursor.y - base + viewport],
        'rows': [
          for (final (index, row) in rows.indexed)
            {
              'row': index,
              'text': row.text,
              'wrapped': row.wrapped,
              if (row.printed != null) 'printed': row.printed,
              'spans': row.spans,
              'styles': row.styles,
            }
        ],
      };

  bool apply(TerminalJson frame) {
    final next = frame['revision'] as int;
    if (next <= revision) return false;
    final full = frame['full'] == true;
    if (!full &&
        (next != revision + 1 ||
            frame['height'] != height ||
            frame['cols'] != cols)) {
      throw const TerminalFailure('FrameGap');
    }
    final changes = (frame['rows'] as List).cast<TerminalJson>();
    if (full) {
      fullFrames++;
      cols = frame['cols'] as int;
      height = frame['height'] as int;
      if (changes.length != height) {
        throw const TerminalFailure('IncompleteFrame');
      }
      rows = changes.map(TerminalRow.new).toList(growable: false);
    } else {
      for (final row in changes) {
        rows[row['row'] as int] = TerminalRow(row);
      }
    }
    if (frame['palette'] case final TerminalJson colors) palette = colors;
    revision = next;
    content = frame['content'] as int? ?? next;
    base = frame['base'] as int;
    viewport = frame['viewport'] as int;
    title = frame['title'] as String;
    integration = shellCapabilities(frame['integration'] as TerminalJson?);
    alternate = frame['alternate'] as bool;
    links = frame['links'] as TerminalJson?;
    continues = frame['continues'] == true;
    sticky = alternate || !integration.commands
        ? null
        : frame['sticky'] as TerminalJson?;
    decorations = alternate
        ? const []
        : (frame['decorations'] as List? ?? const [])
            .cast<TerminalJson>()
            .take(257)
            .toList(growable: false);
    modes = frame['modes'] as TerminalJson;
    final pos = (frame['cursor'] as List).cast<int>();
    cursor = (x: pos[0].clamp(0, cols - 1), y: pos[1] + base - viewport);
    return true;
  }

  String get visibleText => rows.map((r) => r.text.trimRight()).join('\n');
}

/// A viewport can display either the session owner or a remote view of it.
/// Closing the process and reading its bridge remain owner-only operations.
abstract interface class TerminalSurface implements Listenable {
  TerminalScreen get screen;
  bool get closed;
  bool send(String text);
  void resize(int cols, int rows);
  void scroll(int lines);
}

/// The owning session checks the mode again at admission and applies one
/// bracket pair around the entire ordered write.
abstract interface class TerminalPasteSink {
  bool sendPaste(String text, {required bool bracketed});
}

/// Stateless queries are scoped to one content revision. A view never
/// takes ownership of the retained scrollback or a native history handle.
abstract interface class TerminalSelectionSource {
  Future<TerminalJson?> selection(TerminalJson request);
}

/// Legacy CSI M is binary. Coordinates above 95 cannot pass through the
/// normal UTF-8 text encoder. Accept only a single six-byte mouse report.
abstract interface class TerminalMouseInput {
  bool sendMouse(String report);
}

/// Exclusive consumer of one bridge. Keep this controller when moving or
/// hiding the view. The session owner must close it on workspace teardown.
class TerminalViewController extends ChangeNotifier
    implements
        TerminalSurface,
        TerminalMouseInput,
        TerminalSelectionSource,
        TerminalPasteSink {
  TerminalViewController(TerminalBridge bridge,
      {IntegrationLaunch? launch, this.history})
      : _bridge = bridge,
        screen = TerminalScreen(bridge.ready.frame!) {
    if (launch != null && launch.injected && !screen.integration.detected) {
      _handshake = Timer(launch.timeout, () {
        if (_stop || screen.integration.detected) return;
        _timedOut = true;
        notifyListeners();
      });
    }
    _worker = _run();
  }

  /// Metadata is private to this live session and absolute buffer version.
  Future<TerminalJson?> commands() async {
    if (_stop) return null;
    try {
      final result = await _bridge.commands(screen.content);
      return !_stop && result['content'] == screen.content ? result : null;
    } on TerminalFailure {
      return null;
    }
  }

  @override
  Future<TerminalJson?> selection(TerminalJson request) async {
    if (_stop || request['content'] != screen.content) return null;
    // Reuse the focused renderer's read-only channel for mark navigation.
    if (request['commands'] == true) return commands();
    try {
      final result = await _bridge.selection(request);
      return !_stop && result['content'] == screen.content ? result : null;
    } on TerminalFailure {
      return null;
    }
  }

  Timer? _handshake;
  bool _timedOut = false;
  bool get integrationTimedOut => _timedOut;
  bool get integrationEnabled => !_stop && screen.integration.protocol == '633';
  final TerminalBridge _bridge;
  final TerminalHistorySession? history;
  @override
  final TerminalScreen screen;
  final _input = TerminalInputQueue();
  late final Future<void> _worker;
  TerminalDimensions? _size;
  int _scroll = 0;
  int? _previewRow;
  int _inputVersion = 0;
  int get inputVersion => _inputVersion;

  /// Coalesce picker moves by absolute row. A frame can still be in flight
  /// when the picker closes and requests the original viewport.
  void previewScroll(int row) {
    if (_stop) return;
    _scroll = 0;
    _previewRow = row;
  }

  bool _stop = false;
  TerminalJson? _exit;
  String? _error;
  int resizeCount = 0;

  TerminalJson? get exit => _exit;
  String? get error => _error;
  @override
  bool get closed => _stop;
  Future<void> get done => _worker;
  int get pendingBytes => _input.pendingBytes;
  bool _hasWrittenData = false;
  bool get hasWrittenData => _hasWrittenData;

  /// Inspect the native buffer on demand, without changing the current page.
  Future<int> contentWidth() => _bridge.contentWidth();

  /// Unknown status must not silently bypass a configured confirmation.
  Future<bool> hasChildProcesses([Set<String> ignore = const {}]) async {
    if (_stop) return false;
    try {
      final status = await _bridge.status();
      final name = status['childName'];
      return !_stop &&
          status['hasChildProcesses'] != false &&
          !(name is String && ignore.contains(name));
    } on TerminalFailure {
      return !_stop;
    }
  }

  @override
  bool send(String text) {
    if (_stop || text.isEmpty || text.length > 100000 || _input.length >= 256) {
      return false;
    }
    return _enqueue(utf8.encode(text),
        typed: onInputAccepted != null && !_nonTyping.hasMatch(text));
  }

  @override
  bool sendMouse(String report) {
    if (_stop ||
        _input.length >= 256 ||
        report.length != 6 ||
        !report.startsWith('\x1b[M') ||
        report.codeUnits.skip(3).any((b) => b < 32 || b > 255)) {
      return false;
    }
    return _enqueue(Uint8List.fromList(report.codeUnits));
  }

  @override
  bool sendPaste(String text, {required bool bracketed}) {
    if (_stop ||
        (screen.modes['paste'] == true) != bracketed ||
        !_input.addPaste(text, bracketed)) {
      return false;
    }
    _acceptedInput();
    return true;
  }

  /// Admit the complete command including Enter as one ordered queue item.
  bool sendExecution(String data) {
    if (_stop ||
        data.isEmpty ||
        data.length > TerminalPaste.maxUnits + 13 ||
        !_input.add(utf8.encode(data), paste: true)) {
      return false;
    }
    _acceptedInput();
    return true;
  }

  // No input content is retained by this notification.
  ValueChanged<bool>? onInputAccepted;
  static final _nonTyping = RegExp(r'[\x00-\x1f\x7f-\x9f]');
  bool _enqueue(Uint8List bytes, {bool typed = false}) {
    if (!_input.add(bytes)) return false;
    _acceptedInput(typed: typed);
    return true;
  }

  void _acceptedInput({bool typed = false}) {
    _inputVersion++;
    _previewRow = null;
    if (screen.viewport != screen.base) _scroll = 100000;
    _hasWrittenData = true;
    try {
      onInputAccepted?.call(typed);
    } on Object {
      // A failed suggestion observer must never turn admitted input into
      // a failed send: a caller could retry and duplicate it in the shell.
    }
  }

  @override
  void resize(int cols, int rows) {
    if (_stop) return;
    cols = cols.clamp(1, 512);
    rows = rows.clamp(1, (32768 ~/ cols).clamp(1, 256));
    _size = (cols: cols, rows: rows);
  }

  @override
  void scroll(int lines) {
    if (!_stop) _scroll = (_scroll + lines).clamp(-100000, 100000);
  }

  void _accept(TerminalEvent event) {
    if (_stop) return;
    if (event.kind == 'exit') {
      _exit = event.data['exit'] as TerminalJson;
      _stop = true;
    }
    if (screen.apply(event.frame!)) {
      if (event.data['history'] case final List changes) {
        history?.record(changes);
      }
      if (screen.integration.detected) {
        _handshake?.cancel();
        _timedOut = false;
      }
      notifyListeners();
    }
  }

  Future<void> _run() async {
    try {
      while (!_stop) {
        final size = _size;
        _size = null;
        if (size != null &&
            (size.cols != screen.cols || size.rows != screen.height)) {
          resizeCount++;
          history?.invalidateRanges();
          _accept(await _bridge.resize(size.cols, size.rows));
          if (_stop) break;
        }
        final preview = _previewRow;
        _previewRow = null;
        final delta = preview == null
            ? _scroll
            : preview.clamp(0, screen.base) - screen.viewport;
        _scroll = 0;
        if (delta != 0) {
          _accept(await _bridge.scroll(delta));
          if (_stop) break;
        }
        var blocked = false;
        for (var count = 0;
            count < 16 && _input.isNotEmpty && !_stop;
            count++) {
          try {
            final data = _input.head;
            await _bridge.write(data);
            _input.accept(data.length);
          } on TerminalFailure catch (e) {
            if (e.code != 'WouldBlock') rethrow;
            blocked = true;
            break;
          }
        }
        if (_stop) break;
        // One outstanding blocking read on the bridge isolate. No screen
        // snapshots, repaint callbacks or status requests when idle.
        final event = await _bridge.read(
            history: history != null,
            timeoutMs: blocked
                ? 12
                : _input.isEmpty
                    ? 48
                    : 0);
        if (_stop || event == null && _bridge.closing) break;
        if (event == null) continue;
        _accept(event);
        if (_stop) break;
        await _bridge.acknowledge(event);
        final reply = event.data['replies'] as String;
        if (reply.isNotEmpty && !send(reply)) {
          throw const TerminalFailure('ReplyOverflow');
        }
      }
    } on TerminalFailure catch (error) {
      if (!_stop) {
        _error = error.code;
        _stop = true;
        notifyListeners();
      }
    } finally {
      _stop = true;
      _handshake?.cancel();
      _input.clear();
      await _bridge.release();
    }
  }

  Future<void> close() {
    _handshake?.cancel();
    _stop = true;
    return _worker;
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}
