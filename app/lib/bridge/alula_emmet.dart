part of 'alula_core.dart';

Future<bool> startEmmetLanguageService(
  int owner,
  String root,
  List<String> command,
) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final raw = ffi.emmetWorkspaceJson(
        owner,
        root,
        jsonEncode({'action': 'start', 'command': command}),
      );
      _check(raw);
      return (jsonDecode(raw) as Map<String, Object?>)['attached'] == true;
    });

Future<void> stopEmmetLanguageService(String root) => Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      _check(ffi.emmetWorkspaceJson(0, root, '{"action":"shutdown"}'));
    });

Future<List<Map<String, Object?>>> readEmmetAbbreviations(
  int owner,
  Map<String, Object?> fields,
) {
  final request = jsonEncode(fields);
  return Isolate.run(() {
    final ffi = AlulaFfi(loadAlulaCore());
    AlulaCore.validateAbiVersion(ffi.abiVersion());
    final result = ffi.emmetAbbreviationJson(owner, request);
    _check(result);
    final response = jsonDecode(result) as Map<String, Object?>;
    return (response['items'] as List).cast<Map<String, Object?>>();
  });
}
