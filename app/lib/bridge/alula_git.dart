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
