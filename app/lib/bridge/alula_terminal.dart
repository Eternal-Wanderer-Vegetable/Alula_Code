import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'alula_core.dart';
import 'alula_ffi.dart';

typedef TerminalJson = Map<String, Object?>;

class TerminalFailure implements Exception {
  const TerminalFailure(this.code);
  final String code;

  @override
  String toString() => 'TerminalFailure($code)';
}

TerminalJson _request(AlulaFfi ffi, TerminalJson request) {
  final raw =
      ffi.terminalJson(jsonEncode({'abi': expectedAbiVersion, ...request}));
  final response = jsonDecode(raw) as TerminalJson;
  if (response['ok'] != true) {
    throw TerminalFailure(
        (response['error'] as TerminalJson)['code'] as String);
  }
  return response['data'] as TerminalJson;
}

AlulaFfi _library() {
  final ffi = AlulaFfi(loadAlulaCore());
  AlulaCore.validateAbiVersion(ffi.abiVersion());
  return ffi;
}

Future<bool> terminalSupported() => Isolate.run(() {
      final hello = _request(_library(), {'action': 'hello'});
      AlulaCore.validateAbiVersion(hello['abi'] as int);
      return hello['supported'] as bool;
    });

// A single serial receiver per launch preserves write/resize/read ordering.
// It sleeps on its port until the owner requests work.
void _worker(SendPort client) async {
  final inbox = ReceivePort();
  AlulaFfi? ffi;
  TerminalJson? identity;
  try {
    ffi = _library();
    client.send(inbox.sendPort);
    await for (final message in inbox) {
      final (id, request) = message as (int, TerminalJson);
      final action = request['action'];
      try {
        final bytes = request.remove('input') as Uint8List?;
        if (bytes != null) request['bytes'] = base64Encode(bytes);
        final response = _request(ffi, {...request, ...?identity});
        if (action == 'open') {
          identity = {
            for (final k in ['window', 'terminal', 'generation', 'handle'])
              k: response[k]
          };
        }
        client.send((id, response, null));
        if (action == 'release' ||
            (response['result'] as TerminalJson)['event'] == 'exit') {
          identity = null;
          break;
        }
      } on TerminalFailure catch (e) {
        client.send((id, null, e.code));
        if (action == 'open' || action == 'release') break;
      }
    }
  } finally {
    inbox.close();
    if (identity != null && ffi != null) {
      _request(ffi, {...identity, 'action': 'release'});
    }
  }
}

/// Updates contain complete changed rows. Text spans are [column start,
/// column end, UTF-16 start, UTF-16 end]. Byte acknowledgements are separate.
class TerminalEvent {
  const TerminalEvent._(this.generation, this.data, this._handle);
  final int _handle;
  final int generation;
  final TerminalJson data;
  String get kind => data['event'] as String;
  int? get end => data['end'] as int?;
  TerminalJson? get frame => data['frame'] as TerminalJson?;
  List<TerminalJson> get changedRows =>
      (frame?['rows'] as List? ?? const []).cast<TerminalJson>();
}

/// One generation of a terminal. Dispose on workspace change, even while
/// awaiting a read. The native host additionally validates the launch handle.
class TerminalBridge {
  TerminalBridge._(this.window, this.terminal, this.generation, this.workspace);

  final int window;
  final int terminal;
  final int generation;
  final String workspace;
  final _inbox = ReceivePort();
  final _connected = Completer<SendPort>();
  final _done = Completer<void>();
  final _pending = <int, Completer<TerminalEvent>>{};
  late final SendPort _workerPort;
  late final TerminalEvent ready;
  int? _handle;
  int _nextId = 0;
  bool _closing = false;
  bool get closing => _closing;
  bool _reading = false;
  Future<void>? _release;

  static Future<TerminalBridge> open({
    required int window,
    required int terminal,
    required int generation,
    required String workspace,
    required String executable,
    required String cwd,
    String arguments = '',
    Map<String, String>? environment,
    bool inject = false,
    int cols = 80,
    int rows = 24,
    int scrollback = 1000,
  }) async {
    final owner = TerminalBridge._(window, terminal, generation, workspace);
    final port = owner._inbox.sendPort;
    owner._inbox.listen(owner._receive);
    try {
      await Isolate.spawn(_worker, port,
          onError: port, onExit: port, debugName: 'alula-terminal');
      owner._workerPort = await owner._connected.future;
      owner.ready = await owner._send({
        'action': 'open',
        'window': window,
        'terminal': terminal,
        'generation': generation,
        'workspace': workspace,
        'executable': executable,
        'arguments': arguments,
        if (environment != null) 'environment': environment,
        if (inject) 'inject': true,
        'cwd': cwd,
        'cols': cols,
        'rows': rows,
        'scrollback': scrollback,
      });
      return owner;
    } catch (_) {
      owner._inbox.close();
      rethrow;
    }
  }

  void _receive(dynamic message) {
    if (message is SendPort) {
      _connected.complete(message);
      return;
    }
    if (message == null || message is List) {
      final error =
          TerminalFailure(message == null ? 'Closed' : 'WorkerFailure');
      if (!_connected.isCompleted) _connected.completeError(error);
      for (final pending in _pending.values) {
        pending.completeError(error);
      }
      _pending.clear();
      if (message == null) {
        _inbox.close();
        _done.complete();
      }
      return;
    }
    final (id, response, error) = message as (int, TerminalJson?, String?);
    final pending = _pending.remove(id);
    if (pending == null) return;
    if (error != null || response == null) {
      pending.completeError(TerminalFailure(error ?? 'InvalidResponse'));
      return;
    }
    final result = response['result'] as TerminalJson;
    final handle = response['handle'] as int;
    if (response['window'] != window ||
        response['terminal'] != terminal ||
        response['generation'] != generation ||
        (_handle != null && handle != _handle) ||
        (_closing && result['event'] != 'released')) {
      pending.completeError(const TerminalFailure('StaleSession'));
      return;
    }
    _handle = handle;
    if (result['event'] == 'exit') _closing = true;
    pending.complete(TerminalEvent._(generation, result, handle));
  }

  Future<TerminalJson> commands(int content) async =>
      (await _send({'action': 'commands', 'content': content})).data;

  Future<TerminalJson> selection(TerminalJson request) async {
    // Both queries are read-only and tied to the same content generation.
    // Whitelist fields before crossing the session and ABI boundary.
    if (request['find'] case final String query) {
      return (await _send({
        'action': 'find',
        'content': request['content'],
        'query': query,
        'regex': request['regex'] == true,
        'whole': request['whole'] == true,
        'sensitive': request['sensitive'] == true,
      }))
          .data;
    }
    return (await _send({
      'action': request['styled'] == true ? 'copyStyled' : 'selection',
      if (request['styled'] == true) 'column': request['unit'] == 'column',
      for (final k in const [
        'content',
        'from',
        'to',
        'unit',
        'separators',
        'extract'
      ])
        k: request[k]
    }))
        .data;
  }

  Future<TerminalEvent> _send(TerminalJson request) {
    final releasing = request['action'] == 'release';
    if (_done.isCompleted || (_closing && !releasing)) {
      return Future.error(const TerminalFailure('Closed'));
    }
    if (!releasing && _pending.length >= 16) {
      return Future.error(const TerminalFailure('WouldBlock'));
    }
    final id = ++_nextId;
    final reply = Completer<TerminalEvent>();
    _pending[id] = reply;
    _workerPort.send((id, request));
    return reply.future;
  }

  /// A null read timed out or was invalidated by a workspace change.
  /// Consume each data event and acknowledge its end before reading again.
  Future<TerminalEvent?> read(
      {int timeoutMs = 100, bool history = false}) async {
    if (_reading) throw const TerminalFailure('ReadPending');
    _reading = true;
    try {
      final event = await _send({
        'action': 'read',
        'timeout': timeoutMs,
        if (history) 'history': true
      });
      return event.kind == 'idle' ? null : event;
    } on TerminalFailure catch (e) {
      if (_closing && (e.code == 'StaleSession' || e.code == 'Closed')) {
        return null;
      }
      rethrow;
    } finally {
      _reading = false;
    }
  }

  Future<void> acknowledge(TerminalEvent event) async {
    if (event.kind != 'data' ||
        event._handle != _handle ||
        event.generation != generation ||
        event.end == null) {
      throw const TerminalFailure('InvalidAck');
    }
    await _send({'action': 'acknowledge', 'end': event.end});
  }

  Future<void> write(Uint8List data) async {
    if (data.length > 100000) throw const TerminalFailure('TooLarge');
    await _send({'action': 'write', 'input': data});
  }

  Future<TerminalEvent> resize(int cols, int rows) =>
      _send({'action': 'resize', 'cols': cols, 'rows': rows});
  Future<TerminalEvent> scroll(int lines) =>
      _send({'action': 'scroll', 'lines': lines.clamp(-100000, 100000)});
  Future<int> contentWidth() async =>
      (await _send({'action': 'contentWidth'})).data['cols'] as int;
  Future<TerminalJson> status() async =>
      (await _send({'action': 'status'})).data['flow'] as TerminalJson;
  Future<void> workspaceChanged(String? active) async {
    if (workspace != active) await release();
  }

  Future<void> release() => _release ??= _close();
  Future<void> _close() async {
    if (!_closing && !_done.isCompleted) {
      _closing = true;
      try {
        await _send({'action': 'release'});
      } on TerminalFailure catch (e) {
        if (e.code != 'Closed') rethrow;
      }
    }
    await _done.future;
  }
}
