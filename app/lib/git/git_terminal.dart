import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';

class GitTerminalSettings {
  const GitTerminalSettings(
      {required this.authentication, required this.editor});

  final bool authentication;
  final bool editor;
}

const _token = 'ALULA_GIT_TERMINAL_TOKEN';
const _editorLimit = 1024 * 1024;

@visibleForTesting
String gitTerminalEditorCommand(String helper) {
  final path = Platform.isWindows ? helper.replaceAll('\\', '/') : helper;
  // GIT_EDITOR is a shell command. GIT_ASKPASS takes a literal executable.
  return "'${path.replaceAll("'", r"'\''")}' --terminal-editor";
}

/// Terminal environments are snapshots. A null policy also revokes previously
/// issued sessions, even when a reply is already on its way back from the UI.
class GitTerminalSessions {
  GitTerminalSessions(
      {required this.settings, required this.prompt, required this.edit});

  final GitTerminalSettings? Function(String root) settings;
  final Future<String?> Function(GitAskpassPrompt request) prompt;
  final Future<String?> Function(String root, String text, Future<void> closed)
      edit;

  final _sessions = <GitTerminalSession>{};
  bool _disposed = false;

  int get activeCount => _sessions.where((s) => s._server != null).length;
  int get pendingCount => _sessions.fold(0, (n, s) => n + s._peers.length);

  GitTerminalSettings? _policy(String root) {
    if (_disposed) return null;
    try {
      final value = settings(root);
      if (value != null) return value;
    } catch (_) {
      // Fail closed if the workspace is no longer available.
    }
    cancelWhere((path) => path == root);
    return null;
  }

  Future<GitTerminalSession?> open(String root,
      {bool strictEnv = false}) async {
    if (!p.isAbsolute(root) || root.contains(RegExp(r'[\x00\r\n]'))) {
      return null;
    }
    final config = _policy(root);
    if (strictEnv ||
        config == null ||
        (!config.authentication && !config.editor) ||
        _sessions.length >= 32) {
      return null;
    }
    // Reserve before binding so cancelWhere and dispose also win this race.
    final session = GitTerminalSession._(this, root, config);
    _sessions.add(session);
    try {
      final server =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0, backlog: 8);
      if (!session._valid) {
        await server.close();
        return null;
      }
      session._start(server);
      return session;
    } catch (_) {
      session.close();
      return null;
    } finally {
      if (session._server == null) _sessions.remove(session);
    }
  }

  void cancelWhere(bool Function(String root) matches) {
    for (final session in _sessions.toList()) {
      if (matches(session.root)) session.close();
    }
  }

  void dispose() {
    _disposed = true;
    cancelWhere((_) => true);
  }
}

class GitTerminalSession {
  GitTerminalSession._(this._owner, this.root, this._config);

  final GitTerminalSessions _owner;
  final GitTerminalSettings _config;
  final String root;
  final _peers = <_TerminalPeer>{};
  final _delta = <String, String>{};
  ServerSocket? _server;
  bool _closed = false;

  /// Only for the environment of this terminal's child process. Never persist.
  late final Map<String, String> environment = UnmodifiableMapView(_delta);

  bool get _valid => !_closed && _owner._policy(root) != null;

  void _start(ServerSocket server) {
    _server = server;
    final random = Random.secure();
    final helper = GitAskpass.helperExecutable;
    _delta.addAll({
      'ALULA_GIT_TERMINAL_PORT': server.port.toString(),
      _token: List.generate(
              64, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join(),
      'ALULA_GIT_TERMINAL_ROOT': root,
      if (_config.authentication) 'GIT_ASKPASS': helper,
      if (_config.editor) 'GIT_EDITOR': gitTerminalEditorCommand(helper),
    });
    server.listen((socket) {
      if (!_valid || _owner.pendingCount >= 8) {
        socket.destroy();
        return;
      }
      final peer = _TerminalPeer(this, socket);
      _peers.add(peer);
      peer.listen();
    }, onError: (Object _) => close(), onDone: close);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _delta.clear();
    for (final peer in _peers.toList()) {
      peer.close();
    }
    final server = _server;
    if (server != null) {
      _owner._sessions.remove(this);
      unawaited(server.close());
    }
  }
}

enum _Step { challenge, length, request, reply }

class _TerminalPeer {
  _TerminalPeer(this.session, this.socket);

  final GitTerminalSession session;
  final Socket socket;
  final _closed = Completer<void>();
  Timer? _timer;
  _Step _step = _Step.challenge;
  Uint8List _buffer = Uint8List(64);
  int _used = 0;
  bool _editor = false;

  void listen() {
    _deadline(5);
    unawaited(
        socket.done.then<void>((_) => close(), onError: (Object _) => close()));
    socket.listen(_read, onError: (Object _) => close(), onDone: close);
  }

  void _deadline(int seconds) {
    _timer?.cancel();
    _timer = Timer(Duration(seconds: seconds), close);
  }

  void close() {
    if (_closed.isCompleted) return;
    _timer?.cancel();
    session._peers.remove(this);
    _buffer = Uint8List(0);
    _closed.complete();
    socket.destroy();
  }

  // Continue listening during the UI wait. EOF cancels the prompt and a
  // second request on this connection invalidates the first one.
  void _read(Uint8List chunk) {
    try {
      var offset = 0;
      while (offset < chunk.length && !_closed.isCompleted) {
        if (_step == _Step.reply) return close();
        final size = min(chunk.length - offset, _buffer.length - _used);
        _buffer.setRange(_used, _used + size, chunk, offset);
        offset += size;
        _used += size;
        if (_used != _buffer.length) return;
        _used = 0;
        switch (_step) {
          case _Step.challenge:
            if (offset != chunk.length || !session._valid) return close();
            final token = session._delta[_token]!;
            var mismatch = 0;
            for (var i = 0; i < 64; ++i) {
              mismatch |= _buffer[i] ^ token.codeUnitAt(i);
            }
            if (mismatch != 0) return close();
            socket.add(ascii.encode(token.substring(64)));
            _deadline(10);
            _step = _Step.length;
            _buffer = Uint8List(4);
          case _Step.length:
            final length = ByteData.sublistView(_buffer).getUint32(0);
            if (length == 0 || length > 8 * _editorLimit) return close();
            _step = _Step.request;
            _buffer = Uint8List(length);
          case _Step.request:
            if (offset != chunk.length || !session._valid) return close();
            _step = _Step.reply;
            final frame = _buffer;
            _buffer = Uint8List(0);
            _dispatch(frame);
          case _Step.reply:
            return close();
        }
      }
    } catch (_) {
      close();
    }
  }

  void _dispatch(Uint8List frame) {
    final fields = _fieldCount(frame);
    if (fields < 4) return close();
    final request = jsonDecode(utf8.decode(frame));
    if (request is! Map<String, dynamic> ||
        request.length != fields ||
        request['root'] != session.root ||
        request.keys.any((k) =>
            !const {'root', 'kind', 'pid', 'host', 'text'}.contains(k))) {
      return close();
    }
    final pid = request['pid'];
    final kind = request['kind'];
    if (pid is! int || pid < 1 || pid > 0xffffffff) return close();
    _editor = kind == 'editor';
    final owner = session._owner;
    final config = session._config;
    _deadline(300);
    final Future<String?> reply;
    if (_editor) {
      final text = request['text'];
      if (!config.editor ||
          request.containsKey('host') && request['host'] != '' ||
          text is! String ||
          _encoded(text, true) == null) {
        return close();
      }
      reply = owner.edit(session.root, text, _closed.future);
    } else {
      final host = request['host'];
      if (!config.authentication ||
          request.containsKey('text') ||
          kind is! String ||
          (kind != 'username' && kind != 'password') ||
          host is! String ||
          !_safeHost(host)) {
        return close();
      }
      reply = owner.prompt(GitAskpassPrompt(
          root: session.root,
          pid: pid,
          kind: kind,
          host: host,
          terminal: true,
          closed: _closed.future));
    }
    // A stalled UI future must not pin the socket, session or window.
    final weak = WeakReference(this);
    unawaited(reply.then<void>((s) => weak.target?._respond(s),
        onError: (Object _) => weak.target?.close()));
  }

  void _respond(String? answer) {
    if (_closed.isCompleted || answer == null || !session._valid) {
      return close();
    }
    try {
      final bytes = _encoded(answer, _editor);
      if (bytes == null) return close();
      _deadline(5);
      socket
          .add((ByteData(4)..setUint32(0, bytes.length)).buffer.asUint8List());
      socket.add(bytes);
      unawaited(socket
          .flush()
          .then<void>((_) => close(), onError: (Object _) => close()));
    } catch (_) {
      close();
    }
  }
}

Uint8List? _encoded(String text, bool editor) {
  final limit = editor ? _editorLimit : 4096;
  if (text.length > limit ||
      text.contains('\x00') ||
      !editor && (text.contains('\r') || text.contains('\n')) ||
      text.runes.any((r) => r >= 0xd800 && r <= 0xdfff)) {
    return null;
  }
  final bytes = utf8.encode(text);
  return bytes.length > limit ? null : bytes;
}

// Bound JSON expansion before decoding. The only valid shape is a single
// object of scalar fields. Count members before jsonDecode merges duplicate keys.
int _fieldCount(Uint8List bytes) {
  var quoted = false;
  var fields = 0;
  for (var i = 0; i < bytes.length; ++i) {
    final c = bytes[i];
    if (quoted && c == 92) {
      ++i;
    } else if (c == 34) {
      quoted = !quoted;
    } else if (!quoted) {
      if (c == 91 || (c == 123 && fields != 0)) return 0;
      if ((c == 123 || c == 44) && ++fields > 5) return 0;
    }
  }
  return fields;
}

bool _safeHost(String value) {
  if (value.isEmpty) return true;
  if (value.length > 259) return false;
  final match =
      RegExp(r'^(\[[a-fA-F0-9:.]+\]|[a-zA-Z0-9.-]+)(?::([1-9][0-9]{0,4}))?$')
          .firstMatch(value);
  if (match == null || int.parse(match[2] ?? '0') > 65535) return false;
  final name = match[1]!;
  if (name.startsWith('[')) {
    return InternetAddress.tryParse(name.substring(1, name.length - 1))?.type ==
        InternetAddressType.IPv6;
  }
  return name == 'localhost' ||
      (name.length <= 253 &&
          name.contains('.') &&
          name.split('.').every((s) =>
              s.isNotEmpty &&
              s.length <= 63 &&
              !s.startsWith('-') &&
              !s.endsWith('-')));
}
