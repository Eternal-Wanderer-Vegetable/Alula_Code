import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_terminal.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _both = GitTerminalSettings(authentication: true, editor: true);
const _auth = GitTerminalSettings(authentication: true, editor: false);
const _edit = GitTerminalSettings(authentication: false, editor: true);
const _off = GitTerminalSettings(authentication: false, editor: false);
const _token = 'ALULA_GIT_TERMINAL_TOKEN';
const _port = 'ALULA_GIT_TERMINAL_PORT';
const _root = 'ALULA_GIT_TERMINAL_ROOT';
const _timeout = Duration(seconds: 4);
final _a = p.join(Directory.systemTemp.path, r"终端 O'Brien $ 😀");
final _b = p.join(Directory.systemTemp.path, 'other');

GitTerminalSessions _window({
  GitTerminalSettings? Function(String)? settings,
  Future<String?> Function(GitAskpassPrompt)? prompt,
  Future<String?> Function(String, String, Future<void>)? edit,
}) {
  final window = GitTerminalSessions(
    settings: settings ?? (_) => _both,
    prompt: prompt ?? (r) async => r.kind,
    edit: edit ?? (root, text, closed) async => text,
  );
  addTearDown(window.dispose);
  return window;
}

Map<String, Object> _ask(String root) =>
    {'root': root, 'kind': 'password', 'pid': 22, 'host': '[::1]:443'};

Map<String, Object> _message(String text) =>
    {'root': _a, 'kind': 'editor', 'pid': 33, 'host': '', 'text': text};

Uint8List _length(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();

List<int> _frame(Object request) {
  final bytes = utf8.encode(jsonEncode(request));
  return [..._length(bytes.length), ...bytes];
}

class _Client {
  _Client(this.socket) : chunks = StreamIterator(socket) {
    addTearDown(socket.destroy);
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
  }

  final Socket socket;
  final StreamIterator<Uint8List> chunks;

  Future<bool> next() async {
    try {
      return await chunks.moveNext().timeout(_timeout);
    } on SocketException {
      return false;
    }
  }

  static Future<_Client?> connect(GitTerminalSession session,
      {String? token}) async {
    final env = session.environment;
    token ??= env[_token]!;
    final socket = await Socket.connect(
        InternetAddress.loopbackIPv4, int.parse(env[_port]!),
        timeout: _timeout);
    final client = _Client(socket);
    socket.add(ascii.encode(token.substring(0, 11)));
    socket.add(ascii.encode(token.substring(11, 64)));
    final received = BytesBuilder();
    while (received.length < 64 && await client.next()) {
      received.add(client.chunks.current);
    }
    if (received.isEmpty) return null;
    // A failed assertion must not expose the challenge or response.
    expect(listEquals(received.takeBytes(), ascii.encode(token.substring(64))),
        isTrue);
    return client;
  }

  Future<String?> response() async {
    final body = BytesBuilder();
    while (await next()) {
      body.add(chunks.current);
    }
    if (body.isEmpty) return null;
    final bytes = body.takeBytes();
    expect(ByteData.sublistView(bytes).getUint32(0), bytes.length - 4);
    // Preserve a leading BOM as part of the editor text.
    return utf8.decode([0, ...bytes.skip(4)]).substring(1);
  }
}

Future<String?> _exchange(GitTerminalSession session, Object request,
    {List<int>? raw}) async {
  final client = (await _Client.connect(session))!;
  final frame = raw ?? _frame(request);
  client.socket.add(frame.sublist(0, 2));
  await client.socket.flush();
  client.socket.add(frame.sublist(2));
  return client.response();
}

void main() {
  test('environment deltas are snapshots and strict terminals receive nothing',
      () async {
    GitTerminalSettings? config = _auth;
    final window = _window(settings: (_) => config);
    expect(await window.open(_a, strictEnv: true), isNull);
    expect(await window.open('relative'), isNull);
    expect(window.activeCount, 0);
    final first = (await window.open(_a))!;
    expect(first.environment.keys,
        unorderedEquals([_token, _port, _root, 'GIT_ASKPASS']));
    expect(first.environment[_root], _a);
    expect(first.environment['GIT_ASKPASS'], GitAskpass.helperExecutable);
    expect(RegExp(r'^[0-9a-f]{128}$').hasMatch(first.environment[_token]!),
        isTrue);
    expect(first.environment.clear, throwsUnsupportedError);
    config = _edit;
    final second = (await window.open(_a))!;
    expect(second.environment.keys,
        unorderedEquals([_token, _port, _root, 'GIT_EDITOR']));
    expect(second.environment['GIT_EDITOR'],
        gitTerminalEditorCommand(GitAskpass.helperExecutable));
    expect(gitTerminalEditorCommand(r"/tmp/O'Brien $ helper"),
        r"'/tmp/O'\''Brien $ helper' --terminal-editor");
    expect(first.environment[_token] == second.environment[_token], isFalse);
    config = _off;
    expect(await window.open(_a), isNull);
    expect(await _exchange(first, _ask(_a)), 'password');
    expect(await _exchange(first, _message('disabled')), isNull);
    expect(await _exchange(second, _ask(_a)), isNull);
    expect(
        await _exchange(second, _message('\ufeff中文😀\r\n')), '\ufeff中文😀\r\n');
    expect(window.activeCount, 2);
    config = null;
    expect(await window.open(_a), isNull);
    expect(window.activeCount, 0);
    expect(first.environment.isEmpty && second.environment.isEmpty, isTrue);
  });

  test('two windows on the same root authenticate only their own helper',
      () async {
    final requests = <GitAskpassPrompt>[];
    final left = _window(prompt: (request) async {
      requests.add(request);
      return 'left';
    });
    final right = _window(prompt: (_) async => 'right');
    final a = (await left.open(_a))!;
    final b = (await right.open(_a))!;
    expect(await _Client.connect(a, token: b.environment[_token]), isNull);
    expect(await _exchange(a, _ask(_b)), isNull);
    expect(requests, isEmpty);
    expect(await Future.wait([_exchange(a, _ask(_a)), _exchange(b, _ask(_a))]),
        ['left', 'right']);
    final request = requests.single;
    expect(request.terminal, isTrue);
    expect(request.root, _a);
    expect(request.host, '[::1]:443');
    expect(request.pid, 22);
    await request.closed.timeout(_timeout);
    left.dispose();
    expect(await _exchange(b, _ask(_a)), 'right');
    expect(right.pendingCount, 0);
  });

  test(
      'editor preserves the original bytes, empty answers differ from cancellation',
      () async {
    const original = '\ufeff中文 😀\r\n[]{} \\" \t\r\n';
    final edits = <String>[];
    final window = _window(
        edit: (root, text, closed) async {
          edits.add(text);
          if (root != _a || text.isEmpty) return null;
          return text == original ? '$original尾' : '';
        },
        prompt: (_) async => '');
    final session = (await window.open(_a))!;
    expect(await _exchange(session, _message(original)..remove('host')),
        '$original尾');
    expect(await _exchange(session, _message('empty')), '');
    expect(await _exchange(session, _message('')), isNull);
    expect(
        await _exchange(session, {..._ask(_a), 'kind': 'username', 'host': ''}),
        '');
    expect(edits, [original, 'empty', '']);
    expect(window.pendingCount, 0);
  });

  test('invalid frames and forged identities never reach the UI', () async {
    var calls = 0;
    final window = _window(
        prompt: (_) async => (++calls).toString(),
        edit: (root, text, closed) async => (++calls).toString());
    final session = (await window.open(_a))!;
    for (final data in [
      {'pid': 0},
      {'pid': -1},
      {'pid': 1.5},
      {'pid': 0x100000000},
      {'kind': 'confirm'},
      {'host': 'user@example.test'},
      {'host': 'a.test:65536'},
      {'host': 'example.test\n'},
      {'text': 'untrusted'},
      {'file': 'other'},
    ]) {
      expect(await _exchange(session, {..._ask(_a), ...data}), isNull);
    }
    final duplicate =
        utf8.encode('{"pid":1,${jsonEncode(_ask(_a)).substring(1)}');
    for (final raw in [
      _length(0),
      _length(8 * 1024 * 1024 + 1),
      [..._length(2), 0xff, 0xff],
      [..._length(duplicate.length), ...duplicate],
      [..._frame(_ask(_a)), 1],
      _frame(_message('hidden\x00data')),
      _frame(_message('😀' * (256 * 1024 + 1))),
    ]) {
      expect(await _exchange(session, {}, raw: raw), isNull);
    }
    expect(calls, 0);
    expect(window.pendingCount, 0);
  });

  test('response limits apply to UTF8 bytes and never send a prefix', () async {
    String? answer;
    final window = _window(
        prompt: (_) async => answer,
        edit: (root, text, closed) async => answer);
    final session = (await window.open(_a))!;
    for (final invalid in [null, 'a\r', 'b\n', 'c\x00d', '😀' * 1025]) {
      answer = invalid;
      expect(await _exchange(session, _ask(_a)), isNull);
    }
    answer = '😀' * 1024;
    expect((await _exchange(session, _ask(_a)))?.length, 2048);
    answer = '😀' * (256 * 1024 + 1);
    expect(await _exchange(session, _message('commit')), isNull);
    answer = '\x00';
    expect(await _exchange(session, _message('commit')), isNull);
  });

  test('disconnect, extra data, close and revocation all retire outstanding UI',
      () async {
    for (final mode in [
      'disconnect',
      'extra',
      'session',
      'root',
      'dispose',
      'policy'
    ]) {
      final waiting = Completer<void>();
      late Future<void> closed;
      final result = Completer<String?>();
      GitTerminalSettings? config = _both;
      Future<String?> start(Future<void> done) {
        closed = done;
        waiting.complete();
        return result.future;
      }

      final window = _window(
          settings: (_) => config,
          prompt: (request) => start(request.closed),
          edit: (root, text, done) => start(done));
      final session = (await window.open(_a))!;
      final other = (await window.open(_b))!;
      final peer = (await _Client.connect(session))!;
      peer.socket.add(_frame(mode == 'root' || mode == 'disconnect'
          ? _message('open')
          : _ask(_a)));
      await waiting.future.timeout(_timeout);
      expect(window.pendingCount, 1);
      switch (mode) {
        case 'disconnect':
          peer.socket.destroy();
        case 'extra':
          peer.socket.add([1]);
        case 'session':
          session.close();
        case 'root':
          window.cancelWhere((root) => root == _a);
        case 'dispose':
          window.dispose();
        case 'policy':
          config = null;
          result.complete('withheld');
      }
      await closed.timeout(_timeout);
      if (!result.isCompleted) result.complete('late');
      if (mode != 'disconnect') expect(await peer.response(), isNull);
      expect(window.pendingCount, 0);
      expect(other.environment.isEmpty, mode == 'dispose');
      session.close();
      other.close();
    }
  });

  test('in-flight opens can be revoked and pending connections are bounded',
      () async {
    final window = _window();
    final opening = window.open(_a);
    window.cancelWhere((_) => true);
    expect(await opening, isNull);
    final session = (await window.open(_a))!;
    final clients = <_Client>[];
    for (var i = 0; i < 8; ++i) {
      clients.add((await _Client.connect(session))!);
    }
    expect(window.pendingCount, 8);
    expect(await _Client.connect(session), isNull);
    window.dispose();
    expect(window.activeCount, 0);
    expect(window.pendingCount, 0);
    expect(await window.open(_a), isNull);
    for (final client in clients) {
      expect(await client.response(), isNull);
    }
  });
}
