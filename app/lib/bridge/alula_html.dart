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

/// Half-open UTF-16 range in the document version that produced it.
typedef DocumentHighlight = ({int start, int end, int kind});
typedef DocumentHighlights = ({int version, List<DocumentHighlight> items});

typedef FoldingRange = ({
  int startLine,
  int endLine,
  int startUtf16,
  String? kind,
});
typedef FoldingRanges = ({int version, List<FoldingRange> items});

typedef SelectionRanges = ({
  int version,
  List<List<({int start, int end})>> items,
});

extension AlulaDocumentHighlights on AlulaLsp {
  Future<SelectionRanges?> selectionRanges(
    int id,
    List<int> offsets, {
    required bool Function() isCurrent,
    int timeoutMs = 4000,
  }) {
    if (offsets.isEmpty || offsets.length > 256) return Future.value(null);
    final ffi = _core._ffi;
    return _readDocumentRanges(
      isCurrent,
      () => ffi.selectionRangesStartJson(id, jsonEncode(offsets), timeoutMs),
      ffi.selectionRangesPollJson,
      ffi.selectionRangesCancelJson,
      'chains',
      (List<Object?> chain) => chain
          .cast<Map<String, Object?>>()
          .map((row) => (start: row['start'] as int, end: row['end'] as int))
          .toList(growable: false),
    );
  }

  Future<DocumentHighlights?> documentHighlights(
    int id,
    int offsetUtf16, {
    required bool Function() isCurrent,
    int timeoutMs = 4000,
  }) {
    final ffi = _core._ffi;
    return _readDocumentRanges(
      isCurrent,
      () => ffi.documentHighlightsStartJson(id, offsetUtf16, timeoutMs),
      ffi.documentHighlightsPollJson,
      ffi.documentHighlightsCancelJson,
      'highlights',
      (Map<String, Object?> row) => (
        start: row['start'] as int,
        end: row['end'] as int,
        kind: row['kind'] as int,
      ),
    );
  }

  Future<FoldingRanges?> foldingRanges(
    int id, {
    required int limit,
    required bool Function() isCurrent,
    int timeoutMs = 4000,
  }) {
    final ffi = _core._ffi;
    return _readDocumentRanges(
      isCurrent,
      () => ffi.foldingRangesStartJson(id, limit, timeoutMs),
      ffi.foldingRangesPollJson,
      ffi.foldingRangesCancelJson,
      'ranges',
      (Map<String, Object?> row) => (
        startLine: row['startLine'] as int,
        endLine: row['endLine'] as int,
        startUtf16: row['startUtf16'] as int,
        kind: row['kind'] as String?,
      ),
    );
  }
}

// A null provider response allows a local fallback. An empty list is a
// successful answer and must not be replaced by a syntax heuristic.
Future<({int version, List<T> items})?> _readDocumentRanges<T, R>(
  bool Function() isCurrent,
  String Function() startRequest,
  String Function(int) poll,
  String Function(int) cancel,
  String field,
  T Function(R) decode,
) async {
  if (!isCurrent()) return null;
  final raw = startRequest();
  _check(raw);
  final start = jsonDecode(raw) as Map<String, Object?>;
  final request = start['requestId'];
  if (request is! int) return null;
  try {
    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (!isCurrent()) return null;
      final raw = poll(request);
      _check(raw);
      final value = jsonDecode(raw) as Map<String, Object?>;
      switch (value['status']) {
        case 'pending':
          continue;
        case 'completed':
          if (value['version'] != start['version']) return null;
          final rows = value[field] as List<Object?>?;
          if (rows == null) return null;
          return (
            version: value['version'] as int,
            items: rows.cast<R>().map(decode).toList(growable: false),
          );
        case 'stale':
        case 'timeout':
        case 'cancelled':
          return null;
        default:
          throw StateError('未知文档范围请求状态 ${value['status']}');
      }
    }
  } finally {
    cancel(request);
  }
}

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
