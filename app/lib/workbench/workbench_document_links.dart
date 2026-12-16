part of 'workbench_page.dart';

extension _WorkbenchDocumentLinks on _WorkbenchPageState {
  DocumentLink? _nativeDocumentLinkAt(OpenDoc doc, int offset) {
    if (_searchLanguage(doc)) return _searchResultLink(doc, offset);
    final source = doc._shared.nativeDocumentLinksSource;
    if (doc._shared.lspRoot?.supportsNativeDocumentLinks != true ||
        source == null ||
        source.uri != doc.uri ||
        source.version != doc.doc.version ||
        source.language != _documentLanguage(doc)) {
      return null;
    }
    return doc._shared.nativeDocumentLinks
        .where((link) => link.startUtf16 <= offset && offset < link.endUtf16)
        .firstOrNull;
  }

  Future<void> _refreshNativeDocumentLinks(OpenDoc doc) async {
    final root = doc._shared.lspRoot;
    final uri = doc.uri;
    if (root?.supportsNativeDocumentLinks != true || uri == null) return;
    final shared = doc._shared;
    final source =
        (uri: uri, version: doc.doc.version, language: _documentLanguage(doc));
    bool current() =>
        mounted &&
        !_disposing &&
        !shared.closed &&
        shared.lspRoot == root &&
        doc.uri == uri &&
        _documentLanguage(doc) == source.language;

    if (!current() || shared.nativeDocumentLinksSource == source) return;
    if (shared.nativeDocumentLinkRequest case final pending?) await pending;
    if (!current() ||
        doc.doc.version != source.version ||
        shared.nativeDocumentLinksSource == source) {
      return;
    }
    if (shared.nativeDocumentLinkRequest case final pending?) {
      await pending;
      return;
    }

    Future<void> read() async {
      try {
        final links = await readLspDocumentLinks(doc.id, source.version);
        if (links != null && current() && doc.doc.version == source.version) {
          shared.nativeDocumentLinks = links;
          shared.nativeDocumentLinksSource = source;
        }
      } on AlulaException catch (error) {
        if (current()) debugPrint('读取语言服务文档链接失败：$error');
      } finally {
        shared.nativeDocumentLinkRequest = null;
        if (current() && doc.doc.version != source.version) {
          _scheduleSyntaxRefresh(doc.id);
        }
      }
    }

    final pending = read();
    shared.nativeDocumentLinkRequest = pending;
    await pending;
  }
}
