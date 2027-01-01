import 'dart:async';
import 'dart:io';

import '../terminal/terminal_window.dart';
import '../terminal/terminal_window_pipe.dart';
import 'auxiliary_terminal.dart';
import 'auxiliary_window.dart';
import 'desktop_window.dart';

const terminalWindowProcessFlag = '--alula-terminal-view';
const _open = 'alula_open_terminal_view_v1';

typedef OpenTerminalWindow = Future<TerminalWindowProcess> Function(
    String arguments, Future<Object?> Function(String, Object?) request);

/// A renderer borrows the workbench's session. Never launch a second workspace
/// or pass the shell command, token or visible buffer on the command line.
abstract interface class TerminalWindowProcess {
  String get windowId;
  String get arguments;
  int get processId;
  Future<int> get exitCode;
  bool kill();
  Future<Object?> invoke(String method, Object? arguments);

  static Future<TerminalWindowProcess> start(String arguments,
      Future<Object?> Function(String, Object?) request) async {
    // The Flutter 3.50 Windows engines share an ANGLE display in-process.
    // Concurrent draws can crash both views (flutter/flutter#197347).
    final process = await Process.start(
        Platform.resolvedExecutable, const [terminalWindowProcessFlag],
        workingDirectory: File(Platform.resolvedExecutable).parent.path);
    unawaited(process.stderr.drain<void>().catchError((Object _) {}));
    final pipe = TerminalWindowPipe(process.stdout, process.stdin, request);
    final child = _Renderer(process, pipe, arguments);
    unawaited(child.exitCode.then((_) => pipe.close()));
    unawaited(pipe.done.then((_) => retireTerminalRenderer(child)));
    try {
      if (await child
              .invoke(_open, arguments)
              .timeout(const Duration(seconds: 10)) !=
          true) {
        throw StateError('Terminal view rejected startup');
      }
      return child;
    } on Object {
      pipe.close();
      await retireTerminalRenderer(child);
      rethrow;
    }
  }
}

class _Renderer implements TerminalWindowProcess {
  _Renderer(this.process, this.pipe, this.arguments);
  final Process process;
  final TerminalWindowPipe pipe;
  @override
  final String arguments;
  @override
  String get windowId => _windowId(processId);
  @override
  int get processId => process.pid;
  @override
  Future<int> get exitCode => process.exitCode;
  @override
  bool kill() => process.kill();
  @override
  Future<Object?> invoke(String method, Object? arguments) =>
      pipe.invoke(method, arguments);
}

String _windowId(int id) => 'terminal-view-$id';

/// Only a detached renderer may be forced to exit. Normal disposal can finish
/// after its final method reply, including a child-initiated drop or close.
Future<bool> retireTerminalRenderer(TerminalWindowProcess process) async {
  try {
    await process.exitCode.timeout(const Duration(seconds: 4));
  } on TimeoutException {
    process.kill();
    try {
      await process.exitCode.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      return false;
    }
  }
  return true;
}

/// Dedicated entry point. A standalone launch without the owner's anonymous
/// pipes must never fall through to a new workbench.
Future<void> runTerminalWindowProcess({
  Future<Object?> Function(String, Object?)? probe,
}) async {
  if (!Platform.isWindows ||
      stdioType(stdin) != StdioType.pipe ||
      stdioType(stdout) != StdioType.pipe) {
    exit(2);
  }
  var opened = false;
  Future<Object?> Function(Object?)? update;
  final startup = Timer(const Duration(seconds: 15), () => exit(2));
  late final TerminalWindowPipe pipe;
  pipe = TerminalWindowPipe(stdin, stdout, (method, value) async {
    if (method == _open && !opened && value is String) {
      final payload = AuxiliaryWindowPayload.fromArguments(value);
      final token = payload.terminalToken;
      if (!payload.isAuxiliary ||
          payload.mainWindowId == null ||
          token == null ||
          token.isEmpty ||
          payload.documentId != null ||
          payload.path != null ||
          payload.text.isNotEmpty) {
        return false;
      }
      opened = true;
      await runAuxiliaryTerminalEngine(
        windowId: _windowId(pid),
        token: token,
        name: payload.name,
        compact: payload.terminalCompact,
        bind: (handler) => update = handler,
        request: (data) => pipe.invoke(terminalWindowRequestMethod, data),
      );
      startup.cancel();
      return true;
    }
    if (method == terminalWindowUpdateMethod) {
      final handler = update;
      return handler == null ? false : await handler(value);
    }
    if (opened && probe != null) return probe(method, value);
    return false;
  });
  // No reconnect or persistent shell. Losing the owner retires this view even
  // when the workbench died before it could send a dispose request.
  await pipe.done;
  Timer(const Duration(seconds: 2), () => exit(0));
  try {
    await windowManager.destroy();
  } on Object {
    exit(0);
  }
}
