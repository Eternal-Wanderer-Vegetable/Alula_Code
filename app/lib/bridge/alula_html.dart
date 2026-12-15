part of 'alula_core.dart';

extension AlulaHtmlLanguage on AlulaLsp {
  void configureHtml(int id, String settingsJson) =>
      _check(_core._ffi.htmlConfigureJson(id, settingsJson));
}

extension AlulaStylesheetLanguage on AlulaLsp {
  void configureStylesheet(int id, String settingsJson) =>
      _check(_core._ffi.stylesheetConfigureJson(id, settingsJson));
}

extension AlulaJsonLanguage on AlulaLsp {
  void configureJson(int id, String settingsJson) =>
      _check(_core._ffi.jsonConfigureJson(id, settingsJson));
}

extension AlulaMarkdownLanguage on AlulaLsp {
  void configureMarkdown(int id, String settingsJson) =>
      _check(_core._ffi.markdownConfigureJson(id, settingsJson));
}

extension AlulaPhpLanguage on AlulaLsp {
  void configurePhp(int id, String settingsJson) =>
      _check(_core._ffi.phpConfigureJson(id, settingsJson));
}

Future<List<DocumentLink>?> readLspDocumentLinks(int id, int version) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final raw = ffi.documentLinksJson(id, version);
      _check(raw);
      final result = jsonDecode(raw) as Map<String, Object?>;
      final items = result['links'] as List<Object?>?;
      return items
          ?.cast<Map<String, Object?>>()
          .map((row) => DocumentLink(
                version: version,
                uri: row['uri'] as String,
                isWeb: row['isWeb'] as bool,
                startUtf16: row['startUtf16'] as int,
                endUtf16: row['endUtf16'] as int,
              ))
          .toList(growable: false);
    });

enum HtmlEditingOperation { linkedRanges, closingTag }

Future<Object?> readHtmlEditing(
  int id,
  int version,
  int offsetUtf16,
  HtmlEditingOperation operation,
) =>
    Isolate.run(() {
      final ffi = AlulaFfi(loadAlulaCore());
      AlulaCore.validateAbiVersion(ffi.abiVersion());
      final raw =
          ffi.htmlEditingJson(id, version, offsetUtf16, operation.index);
      _check(raw);
      return (jsonDecode(raw) as Map<String, Object?>)['result'];
    });
