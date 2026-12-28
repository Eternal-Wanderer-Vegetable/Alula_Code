part of 'alula_core.dart';

/// Only sanitized display data crosses into the workbench. The opaque ticket
/// and request ID stay in the bridge and are never looked up by active root.
class GitAskpassPrompt {
  const GitAskpassPrompt({
    required this.root,
    required this.pid,
    required this.kind,
    required this.host,
    required this.closed,
    this.fingerprint = '',
    this.terminal = false,
    this.https = false,
    this.operation,
  });

  final String root;
  // The terminal owns its Git child. Only the helper PID is known there.
  final bool terminal;
  final bool https;
  // Opaque identity for a username/password pair, independent of PID reuse.
  final Object? operation;
  final int pid;
  final String kind;
  final String host;
  final String fingerprint;
  final Future<void> closed;
}

String _askpassExecutable() {
  final exe = File(Platform.resolvedExecutable);
  final name = Platform.isWindows ? 'alula-askpass.exe' : 'alula-askpass';
  // Never search PATH or the opened repository for a credential helper.
  final tester = Platform.isWindows ? 'flutter_tester.exe' : 'flutter_tester';
  if (exe.uri.pathSegments.last == tester) {
    return File('native/$name').absolute.path;
  }
  return File.fromUri(exe.parent.uri.resolve(name)).path;
}

/// One owner per window. Entries are bounded by the native command slots
/// (eight in the process) and are dropped with their individual tickets.
class GitAskpass {
  GitAskpass({required this.enabled, required this.prompt});

  static String get helperExecutable => _askpassExecutable();

  final bool Function(String root) enabled;
  final Future<String?> Function(GitAskpassPrompt) prompt;
  final _requests = <int, _GitAskpassRequest>{};

  void cancelWhere(bool Function(String root) matches) {
    for (final request in _requests.values.toList()) {
      if (matches(request.root)) request.cancel();
    }
  }

  String? _start(
      AlulaFfi ffi, int ticket, String root, void Function() cancel) {
    if (!enabled(root)) return null;
    final request = _GitAskpassRequest(this, ffi, ticket, root, cancel);
    _requests[ticket] = request;
    request.listen();
    return _askpassExecutable();
  }

  void _retire(int ticket) => _requests.remove(ticket)?.close();
}

class _GitAskpassRequest {
  _GitAskpassRequest(
      this.window, this.ffi, this.ticket, this.root, this.cancel);

  final GitAskpass window;
  final _operation = Object();
  final AlulaFfi ffi;
  final int ticket;
  final String root;
  final void Function() cancel;
  Timer? _timer;
  Completer<void>? _pending;
  bool _closed = false;

  void close() {
    _closed = true;
    _timer?.cancel();
    _pending?.complete();
    _pending = null;
  }

  // Only while the command is alive. Stop polling while a reply is pending.
  void listen() {
    if (_closed) return;
    _timer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      try {
        final raw = ffi
            .gitProbe(jsonEncode({'action': 'readAskpass', 'ticket': ticket}));
        _check(raw);
        final data = (jsonDecode(raw) as Map)['prompt'];
        if (data == null) return;
        timer.cancel();
        unawaited(_answer(data as Map).catchError((Object _) => cancel()));
      } catch (_) {
        cancel();
      }
    });
  }

  Future<void> _answer(Map data) async {
    if (_closed || !window.enabled(root)) return cancel();
    final done = _pending = Completer<void>();
    final request = GitAskpassPrompt(
      root: root,
      pid: data['pid'] as int,
      kind: data['kind'] as String,
      host: data['host'] as String,
      fingerprint: data['fingerprint'] as String? ?? '',
      closed: done.future,
      https: data['https'] == true,
      operation: _operation,
    );
    final answer = await Future.any<String?>([
      window.prompt(request),
      done.future.then<String?>((_) => null),
    ]);
    if (_closed) return;
    _pending = null;
    done.complete();
    if (answer == null || !window.enabled(root)) return cancel();
    final raw = ffi.gitProbe(jsonEncode({
      'action': 'finishAskpass',
      'ticket': ticket,
      'id': data['id'],
      'answer': answer,
    }));
    _check(raw);
    if ((jsonDecode(raw) as Map)['accepted'] != true) return cancel();
    listen();
  }
}
