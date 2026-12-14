part of 'alula_ffi.dart';

typedef _TsJson = Pointer<Utf8> Function(int);
typedef _TsJsonRequest = Pointer<Utf8> Function(int, Pointer<Utf8>);
typedef _TsJsonTicket = Pointer<Utf8> Function(int, int, int, int);

final class AlulaTsServerFfi {
  AlulaTsServerFfi(this._library, this._take);

  final DynamicLibrary _library;
  final String Function(Pointer<Utf8>) _take;

  late final newOwner =
      _library.lookupFunction<Uint64 Function(), int Function()>(
    'alula_tsserver_new_owner',
  );
  late final _attach = _requestSymbol('alula_tsserver_attach');
  late final _start = _requestSymbol('alula_tsserver_request');
  late final _collectDiagnostics =
      _requestSymbol('alula_tsserver_collect_diagnostics');
  late final _diagnosticTicket = _library.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint8),
      Pointer<Utf8> Function(int, int)>('alula_tsserver_diagnostic_ticket');
  late final _detach = _documentSymbol('alula_tsserver_detach');
  late final _stop = _documentSymbol('alula_tsserver_stop');
  late final _reload = _documentSymbol('alula_tsserver_reload');
  late final _status = _documentSymbol('alula_tsserver_status');
  late final _trace = _documentSymbol('alula_tsserver_trace');
  late final _events = _documentSymbol('alula_tsserver_take_events');
  late final _configEvents = _documentSymbol('alula_tsserver_config_events');
  late final _configureInferred =
      _requestSymbol('alula_tsserver_configure_inferred');
  late final _poll = _ticketSymbol('alula_tsserver_poll');
  late final _cancel = _ticketSymbol('alula_tsserver_cancel');

  late final subscribe = _library.lookupFunction<
          Pointer<Void> Function(
              Uint64, Pointer<NativeFunction<LspDiagnosticsChangedNative>>),
          Pointer<Void> Function(
              int, Pointer<NativeFunction<LspDiagnosticsChangedNative>>)>(
      'alula_tsserver_subscribe');

  late final subscribeWithTypings = _library.lookupFunction<
      Pointer<Void> Function(
        Uint64,
        Pointer<NativeFunction<LspDiagnosticsChangedNative>>,
        Pointer<NativeFunction<LspDiagnosticsChangedNative>>,
      ),
      Pointer<Void> Function(
        int,
        Pointer<NativeFunction<LspDiagnosticsChangedNative>>,
        Pointer<NativeFunction<LspDiagnosticsChangedNative>>,
      )>('alula_tsserver_subscribe_with_typings');

  late final unsubscribe = _library.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('alula_tsserver_unsubscribe');

  _TsJson _documentSymbol(String symbol) =>
      _library.lookupFunction<Pointer<Utf8> Function(Uint64), _TsJson>(symbol);

  _TsJsonRequest _requestSymbol(String symbol) => _library.lookupFunction<
      Pointer<Utf8> Function(Uint64, Pointer<Utf8>), _TsJsonRequest>(symbol);

  _TsJsonTicket _ticketSymbol(String symbol) => _library.lookupFunction<
      Pointer<Utf8> Function(Uint64, Uint64, Uint64, Uint64),
      _TsJsonTicket>(symbol);

  String _call(_TsJsonRequest function, int id, String request) {
    final input = request.toNativeUtf8();
    try {
      return _take(function(id, input));
    } finally {
      malloc.free(input);
    }
  }

  String attach(int id, String request) => _call(_attach, id, request);
  String start(int id, String request) => _call(_start, id, request);
  String diagnosticTicket(int id, {required bool clear}) =>
      _take(_diagnosticTicket(id, clear ? 1 : 0));
  String collectDiagnostics(int id, String request) =>
      _call(_collectDiagnostics, id, request);
  String detach(int id) => _take(_detach(id));
  String stop(int id) => _take(_stop(id));
  String reloadProjects(int id) => _take(_reload(id));
  String status(int id) => _take(_status(id));
  String trace(int id) => _take(_trace(id));
  String takeEvents(int id) => _take(_events(id));
  String configurationEvents(int id) => _take(_configEvents(id));
  String configureInferredProject(int id, String options) =>
      _call(_configureInferred, id, options);
  String poll(int id, int generation, int version, int seq) =>
      _take(_poll(id, generation, version, seq));
  String cancel(int id, int generation, int version, int seq) =>
      _take(_cancel(id, generation, version, seq));
}
