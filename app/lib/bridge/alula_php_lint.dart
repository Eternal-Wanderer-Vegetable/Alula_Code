part of 'alula_core.dart';

class AlulaPhpLint {
  AlulaPhpLint(AlulaCore core, this.owner) : _ffi = core._ffi {
    _control(const {'action': 'open'});
  }

  final AlulaFfi _ffi;
  final int owner;

  void begin(int ticket) => _control({'action': 'begin', 'ticket': ticket});
  void cancel() => _control(const {'action': 'cancel'});
  void discard(String uri) => _control({'action': 'discard', 'uri': uri});
  void close() => _control(const {'action': 'close'});

  void _control(Map<String, Object?> request) =>
      _check(_ffi.phpLintJson(owner, jsonEncode(request)));
}

Future<String> runPhpLint(int owner, Map<String, Object?> options) {
  final request = jsonEncode({'action': 'run', ...options});
  return Isolate.run(() {
    final ffi = AlulaFfi(loadAlulaCore());
    AlulaCore.validateAbiVersion(ffi.abiVersion());
    final raw = ffi.phpLintJson(owner, request);
    _check(raw);
    return (jsonDecode(raw) as Map<String, Object?>)['status'] as String;
  });
}
