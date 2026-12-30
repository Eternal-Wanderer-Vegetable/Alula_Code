part of 'alula_ffi.dart';

/// The terminal worker is the only caller. Ownership matches other JSON APIs.
extension AlulaTerminalFfi on AlulaFfi {
  String terminalJson(String request) {
    final call = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
        Pointer<Utf8> Function(Pointer<Utf8>)>('alula_terminal_json');
    final input = request.toNativeUtf8();
    try {
      return _takeJson(call(input));
    } finally {
      malloc.free(input);
    }
  }
}
