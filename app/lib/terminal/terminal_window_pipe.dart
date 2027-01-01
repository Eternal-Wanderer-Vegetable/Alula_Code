import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A private, full-duplex connection between the workbench and one child.
/// Lines contain [id, method, arguments] or [id, success, result]. The type of
/// the second element distinguishes calls from replies even when ids collide.
class TerminalWindowPipe {
  TerminalWindowPipe(Stream<List<int>> input, IOSink output, this._onRequest)
      : _output = output is Stdout ? output.nonBlocking : output {
    _input = input.listen(_read, onError: (Object _) => close(), onDone: close);
    _output.done.then<void>((_) => close(), onError: (Object _) => close());
  }

  static const _prefix = 'ALULA_TERMINAL_PIPE_V1 ';
  static const _limit = 16 * 1024 * 1024;
  static const _inFlight = 32;
  final Future<Object?> Function(String, Object?) _onRequest;
  final IOSink _output;
  late final StreamSubscription<List<int>> _input;
  final _done = Completer<void>();
  final _pending = <int, Completer<Object?>>{};
  final _line = BytesBuilder();
  int _matched = 0;
  int _next = 0;
  int _lastRequest = 0;
  int _handling = 0;
  int _handlingBytes = 0;
  int _queuedBytes = 0;
  int _queuedWrites = 0;
  Future<void> _writes = Future.value();

  Future<void> get done => _done.future;

  Future<Object?> invoke(String method, Object? arguments) async {
    if (_done.isCompleted || _pending.length >= _inFlight) {
      throw StateError('Terminal pipe unavailable');
    }
    final id = ++_next;
    _send([id, method, arguments]);
    final reply = Completer<Object?>();
    _pending[id] = reply;
    return reply.future;
  }

  // IOSink forbids adding bytes during a flush. Serialize only the writes,
  // never the time spent waiting for a remote handler or its response.
  void _send(List<Object?> message) {
    final Uint8List bytes;
    try {
      bytes = utf8.encode('$_prefix${jsonEncode(message)}\n');
    } on Object {
      throw StateError('Invalid terminal pipe message');
    }
    if (_queuedBytes + bytes.length > _limit ||
        _queuedWrites >= 2 * _inFlight) {
      throw StateError('Terminal pipe capacity exceeded');
    }
    _queuedBytes += bytes.length;
    _queuedWrites++;
    _writes = _writes.then((_) async {
      try {
        if (_done.isCompleted) return;
        _output.add(bytes);
        await _output.flush();
      } on Object {
        close();
      } finally {
        _queuedBytes -= bytes.length;
        _queuedWrites--;
      }
    });
  }

  void _read(List<int> chunk) {
    try {
      var start = 0;
      while (start < chunk.length && !_done.isCompleted) {
        final lf = chunk.indexOf(10, start);
        final end = lf < 0 ? chunk.length : lf;
        // Discard ordinary Flutter and plugin output without decoding it or
        // retaining an unterminated log line. A prefix may span many reads.
        while (_matched >= 0 && _matched < _prefix.length && start < end) {
          if (chunk[start++] != _prefix.codeUnitAt(_matched)) {
            _matched = -1;
            break;
          }
          _matched++;
        }
        if (_matched == _prefix.length) {
          if (_line.length + end - start + _prefix.length + 1 > _limit) {
            close();
            return;
          }
          if (start < end) _line.add(chunk.sublist(start, end));
          if (lf >= 0) _receive(_line.takeBytes());
        }
        if (lf < 0) return;
        _matched = 0;
        start = lf + 1;
      }
    } on Object {
      close();
    }
  }

  void _receive(Uint8List bytes) {
    final message = jsonDecode(utf8.decode(bytes));
    switch (message) {
      // Writes are ordered on this pipe. A repeated input must never reach
      // the session twice. Replies, in contrast, may arrive out of order.
      case [int id, String method, final args] when id > _lastRequest:
        _lastRequest = id;
        if (_handling >= _inFlight || _handlingBytes + bytes.length > _limit) {
          close();
          return;
        }
        _handling++;
        _handlingBytes += bytes.length;
        unawaited(_respond(id, method, args, bytes.length));
      case [int id, bool ok, final result]:
        final reply = _pending.remove(id);
        if (reply == null) {
          close();
        } else if (ok) {
          reply.complete(result);
        } else {
          reply.completeError(StateError('Terminal pipe request failed'));
        }
      default:
        close();
    }
  }

  Future<void> _respond(int id, String method, Object? args, int length) async {
    Object? result;
    var ok = false;
    try {
      result = await _onRequest(method, args);
      ok = true;
    } on Object {
      // Never send exception text, stack traces or request data back on error.
    } finally {
      _handling--;
      _handlingBytes -= length;
    }
    if (_done.isCompleted) return;
    try {
      _send([id, ok, result]);
    } on Object {
      close();
    }
  }

  void close() {
    if (_done.isCompleted) return;
    _done.complete();
    _line.clear();
    for (final reply in _pending.values) {
      reply.completeError(StateError('Terminal pipe closed'));
    }
    _pending.clear();
    _input.cancel().ignore();
    _writes.then((_) => _output.close()).ignore();
  }
}
