part of 'alula_core.dart';

/// One in-flight probe per window. Cancelling also retires queued isolate work.
class AlulaGitProbe {
  AlulaGitProbe(AlulaCore core) : _ffi = core._ffi;

  final AlulaFfi _ffi;
  int? _ticket;

  void cancel() {
    final ticket = _ticket;
    if (ticket == null) return;
    _ticket = null;
    _check(_ffi.gitProbe(jsonEncode({'action': 'cancel', 'ticket': ticket})));
  }

  Future<Map<String, Object?>> run({
    required bool enabled,
    required List<String> paths,
    required List<String> excludedRoots,
  }) async {
    cancel();
    final start = _ffi.gitProbe('{"action":"begin"}');
    _check(start);
    final ticket = (jsonDecode(start) as Map)['ticket'] as int;
    _ticket = ticket;
    try {
      return await _runGitProbe(jsonEncode({
        'action': 'run',
        'ticket': ticket,
        'enabled': enabled,
        'paths': paths,
        'excludedRoots': excludedRoots,
      }));
    } finally {
      if (_ticket == ticket) cancel();
    }
  }
}

Future<Map<String, Object?>> _runGitProbe(String request) => Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final raw = ffi.gitProbe(request);
      _check(raw);
      return jsonDecode(raw) as Map<String, Object?>;
    });

typedef GitExecution = ({
  int pid,
  int exitCode,
  Object stdout,
  String? diagnostic,
  String? retryStamp,
  String? stdoutPreview,
});

/// One clone only. A cancellation request keeps the ticket alive until the
/// worker reports whether publication won the race or the tree was reaped.
final class GitCloneControl {
  GitCloneControl({required this.onProgress, required this.current});
  final void Function(bool submodules, int? percent) onProgress;
  final bool Function() current;
  void Function()? _sendCancel;
  bool _cancelled = false;

  bool get cancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _sendCancel?.call();
  }
}

/// Owned by one workbench or refresh. Closing an owner also prevents a
/// request delayed by installation discovery from starting in a new root.
class AlulaGitRunner {
  AlulaGitRunner(AlulaCore core, {this.askpass}) : _ffi = core._ffi;

  final GitAskpass? askpass;

  final AlulaFfi _ffi;
  final _active = <int>{};
  bool _closed = false;

  void _retire(int ticket) {
    askpass?._retire(ticket);
    final raw =
        _ffi.gitProbe(jsonEncode({'action': 'cancel', 'ticket': ticket}));
    _check(raw);
  }

  void close() {
    _closed = true;
    for (final ticket in _active) {
      _retire(ticket);
    }
    _active.clear();
  }

  /// Directory enumeration shares the refresh lifetime but never consumes
  /// a process slot. Closing this owner also cancels a queued scan.
  Future<Map<String, Object?>> scan(Map<String, Object?> options) async {
    if (_closed) throw const GitRunFailure('cancelled');
    final raw = _ffi.gitProbe('{"action":"begin"}');
    _check(raw);
    final ticket = (jsonDecode(raw) as Map)['ticket'] as int;
    _active.add(ticket);
    try {
      final reply = await _runGitProbe(jsonEncode({
        'action': 'scan',
        'ticket': ticket,
        'options': options,
      }));
      if (!_active.contains(ticket) || reply['status'] != 'done') {
        throw const GitRunFailure('cancelled');
      }
      return reply['result'] as Map<String, Object?>;
    } finally {
      if (_active.remove(ticket)) _retire(ticket);
    }
  }

  // Only an interactive command schedules this check. The first offer
  // consumes the text, so an inactive tab never causes another editor.
  Future<void> _offerEditor(
      int ticket, Future<String?> Function(String) edit, Timer timer) async {
    if (!_active.contains(ticket)) return;
    final raw =
        _ffi.gitProbe(jsonEncode({'action': 'readEditor', 'ticket': ticket}));
    _check(raw);
    final text = (jsonDecode(raw) as Map)['text'] as String?;
    if (text == null || !_active.contains(ticket)) return;
    timer.cancel();
    String? reply;
    try {
      reply = await edit(text);
    } finally {
      if (_active.contains(ticket)) {
        final response = _ffi.gitProbe(jsonEncode({
          'action': 'finishEditor',
          'ticket': ticket,
          'text': reply,
        }));
        _check(response);
        if ((jsonDecode(response) as Map)['accepted'] != true) {
          if (_active.remove(ticket)) _retire(ticket);
        }
      }
    }
  }

  Future<GitExecution> execute(
    String executable,
    String root,
    List<String> args, {
    bool binaryOutput = false,
    bool logStdout = false,
    bool nonInteractive = false,
    String? retryStamp,
    void Function(void Function())? onStarted,
    GitCloneControl? cloneControl,
    Future<String?> Function(String)? edit,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (_closed) throw const GitRunFailure('cancelled');
    if (cloneControl != null) {
      if (args.firstOrNull != 'clone' || cloneControl._sendCancel != null) {
        throw const GitRunFailure('invalid');
      }
      if (cloneControl.cancelled || !cloneControl.current()) {
        throw const GitRunFailure('cancelled');
      }
    }
    final raw = _ffi.gitProbe('{"action":"beginCommand"}');
    _check(raw);
    final start = jsonDecode(raw) as Map;
    if (start['status'] == 'busy') throw const GitRunFailure('busy');
    final ticket = start['ticket'] as int;
    _active.add(ticket);
    Timer? offer;
    Timer? samples;
    try {
      void cancel() {
        if (_active.remove(ticket)) _retire(ticket);
      }

      onStarted?.call(cancel);
      if (!_active.contains(ticket)) throw const GitRunFailure('cancelled');
      final askpassPath =
          nonInteractive ? null : askpass?._start(_ffi, ticket, root, cancel);
      if (edit != null) {
        offer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
          if (!_active.contains(ticket)) {
            timer.cancel();
            return;
          }
          unawaited(_offerEditor(ticket, edit, timer)
              .catchError((Object error, StackTrace stack) {
            if (_active.remove(ticket)) _retire(ticket);
          }));
        });
      }
      if (cloneControl != null) {
        cloneControl._sendCancel = () {
          if (_active.contains(ticket)) _retire(ticket);
        };
        samples = Timer.periodic(const Duration(milliseconds: 100), (timer) {
          if (!_active.contains(ticket) || cloneControl.cancelled) {
            timer.cancel();
            return;
          }
          try {
            if (!cloneControl.current()) {
              cloneControl.cancel();
              return;
            }
            final raw = _ffi.gitProbe(
                jsonEncode({'action': 'readCloneProgress', 'ticket': ticket}));
            _check(raw);
            final sample = (jsonDecode(raw) as Map)['progress'];
            if (sample is Map) {
              cloneControl.onProgress(
                  sample['phase'] == 'submodules', sample['percent'] as int?);
            }
          } catch (_) {
            cloneControl.cancel();
          }
        });
      }
      final result = await _executeGit(
          ticket,
          executable,
          root,
          args,
          binaryOutput,
          logStdout,
          timeout,
          retryStamp,
          edit != null,
          askpassPath,
          nonInteractive);
      if (!_active.contains(ticket)) throw const GitRunFailure('cancelled');
      return result;
    } finally {
      samples?.cancel();
      cloneControl?._sendCancel = null;
      offer?.cancel();
      if (_active.remove(ticket)) _retire(ticket);
    }
  }
}

/// Preserve the process error contract used by optional background queries.
/// Keep command arguments out of exceptions crossing isolate boundaries.
class GitRunFailure extends ProcessException {
  const GitRunFailure(this.status) : super('git', const [], status);
  final String status;

  @override
  String toString() => switch (status) {
        'busy' => 'Git 请求过多，请稍后重试。',
        'cancelled' => 'Git 请求已取消。',
        'outputLimit' => 'Git 输出超过大小限制，未使用不完整结果。',
        'timeout' => 'Git 请求超时。',
        'writeChanged' => '仓库、文件或提交输入已变化，已停止重试，请核对后重新操作。',
        'writeUnknown' => 'Git 写入结果不明，请核对仓库状态后再操作。',
        _ => '无法执行 Git 命令。',
      };
}

Future<GitExecution> _executeGit(
        int ticket,
        String executable,
        String root,
        List<String> args,
        bool binaryOutput,
        bool logStdout,
        Duration timeout,
        String? retryStamp,
        bool editor,
        String? askpassPath,
        bool nonInteractive) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final raw = ffi.gitProbe(jsonEncode({
        'action': 'execute',
        if (editor) 'editor': true,
        if (askpassPath != null) 'askpassPath': askpassPath,
        if (nonInteractive) 'nonInteractive': true,
        'logStdout': logStdout,
        if (retryStamp != null) 'retryStamp': retryStamp,
        'ticket': ticket,
        'executable': executable,
        'root': root,
        'args': args,
        'timeoutMs': timeout.inMilliseconds,
      }));
      _check(raw);
      final result = jsonDecode(raw) as Map;
      if (result['status'] != 'done') {
        throw GitRunFailure(result['status'] as String);
      }
      final bytes = base64Decode(result['stdout'] as String);
      return (
        pid: result['pid'] as int,
        exitCode: result['exitCode'] as int,
        stdout: binaryOutput ? bytes : utf8.decode(bytes),
        diagnostic: result['diagnostic'] as String?,
        retryStamp: result['retryStamp'] as String?,
        stdoutPreview: result['stdoutPreview'] as String?,
      );
    });
