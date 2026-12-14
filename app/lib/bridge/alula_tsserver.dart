part of 'alula_core.dart';

typedef TypeScriptDocumentBinding = ({
  String root,
  String file,
  String language,
});

typedef TypeScriptAcquisitionOptions = ({bool enabled, String? npmPath});

typedef TypeScriptWorkspaceSymbolOptions = ({
  bool allProjects,
  bool excludeLibraries
});

typedef TypeScriptRequest = ({int generation, int version, int seq});

typedef TypeScriptCompletionOptions = ({
  Map<String, Object?> preferences,
  Map<String, Object?> formatOptions,
});

Map<String, Object?> _typeScriptReply(String raw) {
  _check(raw);
  return jsonDecode(raw) as Map<String, Object?>;
}

Future<Map<String, Object?>> attachTypeScriptDocument(
  int id,
  int owner,
  TypeScriptDocumentBinding document,
  String runtime, {
  String? sdkDirectory,
  TypeScriptAcquisitionOptions? typeAcquisition,
}) {
  final request = jsonEncode({
    'owner': owner,
    'root': document.root,
    'file': document.file,
    'language': document.language,
    'runtime': runtime,
    if (sdkDirectory != null) 'sdk_directory': sdkDirectory,
    if (typeAcquisition != null)
      'type_acquisition': {
        'enabled': typeAcquisition.enabled,
        'npmPath': typeAcquisition.npmPath,
      },
  });
  return Isolate.run(() {
    final ffi = AlulaFfi(loadAlulaCore());
    AlulaCore.validateAbiVersion(ffi.abiVersion());
    return _typeScriptReply(ffi.typescript.attach(id, request))['status']
        as Map<String, Object?>;
  });
}

Future<void> stopTypeScriptWorkspace(int id) => Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      _check(ffi.typescript.stop(id));
    });

Future<bool> collectTypeScriptDiagnostics(int id, Map<String, Object?> input) {
  final request = jsonEncode(input);
  return Isolate.run(() {
    final ffi = AlulaFfi(loadAlulaCore());
    AlulaCore.validateAbiVersion(ffi.abiVersion());
    return _typeScriptReply(
            ffi.typescript.collectDiagnostics(id, request))['published'] ==
        true;
  });
}

final class TypeScriptExitSubscription {
  TypeScriptExitSubscription._(
      this._ffi, this._handle, this._callback, this._typingsCallback);
  final AlulaTsServerFfi _ffi;
  Pointer<Void> _handle;
  final NativeCallable<LspDiagnosticsChangedNative> _callback;
  final NativeCallable<LspDiagnosticsChangedNative>? _typingsCallback;

  void close() {
    if (_handle == nullptr) return;
    _ffi.unsubscribe(_handle);
    _handle = nullptr;
    _callback.close();
    _typingsCallback?.close();
  }
}

final class AlulaTypeScript {
  AlulaTypeScript._(this._ffi);
  final AlulaTsServerFfi _ffi;

  int newOwner() => _ffi.newOwner();

  ({int generation, int epoch}) diagnosticTicket(int id,
      {required bool clear}) {
    final result = _typeScriptReply(_ffi.diagnosticTicket(id, clear: clear));
    return (
      generation: result['generation'] as int,
      epoch: result['epoch'] as int,
    );
  }

  Map<String, Object?>? status(int id) =>
      _typeScriptReply(_ffi.status(id))['status'] as Map<String, Object?>?;

  Map<String, Object?> trace(int id) => _typeScriptReply(_ffi.trace(id));

  List<Map<String, Object?>> takeEvents(int id) =>
      (_typeScriptReply(_ffi.takeEvents(id))['events'] as List<Object?>)
          .cast<Map<String, Object?>>();

  List<Map<String, Object?>> configurationEvents(int id) =>
      (_typeScriptReply(_ffi.configurationEvents(id))['events']
              as List<Object?>)
          .cast<Map<String, Object?>>();

  void configureInferredProject(int id, Map<String, Object?> options) =>
      _check(_ffi.configureInferredProject(id, jsonEncode(options)));

  void detach(int id) => _check(_ffi.detach(id));

  void reloadProjects(int id) => _check(_ffi.reloadProjects(id));

  TypeScriptExitSubscription? subscribeToExit(
    int id,
    void Function() onExit, {
    void Function()? onTypingsChanged,
  }) {
    final callback =
        NativeCallable<LspDiagnosticsChangedNative>.listener(onExit)
          ..keepIsolateAlive = false;
    final typings = onTypingsChanged == null
        ? null
        : (NativeCallable<LspDiagnosticsChangedNative>.listener(
            onTypingsChanged)
          ..keepIsolateAlive = false);
    final handle = typings == null
        ? _ffi.subscribe(id, callback.nativeFunction)
        : _ffi.subscribeWithTypings(
            id, callback.nativeFunction, typings.nativeFunction);
    if (handle == nullptr) {
      callback.close();
      typings?.close();
      return null;
    }
    return TypeScriptExitSubscription._(_ffi, handle, callback, typings);
  }

  TypeScriptRequest request(
    int id,
    String command, {
    required int version,
    Map<String, Object?> arguments = const {},
    TypeScriptWorkspaceSymbolOptions? workspaceSymbols,
    TypeScriptCompletionOptions? completion,
    TypeScriptOrganizeImportsOptions? organizeImports,
    TypeScriptCompletionOptions? rename,
    TypeScriptCompletionOptions? codeAction,
    TypeScriptCompletionOptions? editorFeature,
  }) {
    final result = _typeScriptReply(_ffi.start(
        id,
        jsonEncode({
          'version': version,
          'command': command,
          'arguments': arguments,
          if (editorFeature != null)
            'editor_feature_options': {
              'preferences': editorFeature.preferences,
              'format_options': editorFeature.formatOptions,
            },
          if (codeAction != null)
            'code_action_options': {
              'preferences': codeAction.preferences,
              'format_options': codeAction.formatOptions,
            },
          if (rename != null)
            'rename_options': {
              'preferences': rename.preferences,
              'format_options': rename.formatOptions,
            },
          if (organizeImports != null)
            'organize_imports_options': {
              'mode': organizeImports.mode,
              'configuration': {
                'preferences': organizeImports.configuration.preferences,
                'format_options': organizeImports.configuration.formatOptions,
              },
            },
          if (completion != null)
            'completion_options': {
              'preferences': completion.preferences,
              'format_options': completion.formatOptions,
            },
          if (workspaceSymbols != null)
            'workspace_symbol_options': {
              'all_projects': workspaceSymbols.allProjects,
              'exclude_libraries': workspaceSymbols.excludeLibraries,
            },
        })));
    return (
      seq: result['seq'] as int,
      generation: result['generation'] as int,
      version: result['version'] as int,
    );
  }

  Map<String, Object?> poll(int id, TypeScriptRequest request) =>
      _typeScriptReply(_ffi.poll(
              id, request.generation, request.version, request.seq))['result']
          as Map<String, Object?>;

  bool cancel(int id, TypeScriptRequest request) => _typeScriptReply(
          _ffi.cancel(id, request.generation, request.version, request.seq))[
      'cancelled'] as bool;
}
