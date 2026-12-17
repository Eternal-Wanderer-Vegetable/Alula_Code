part of 'workbench_page.dart';

final _markdownResourceSettings = Expando<String>();

const _markdownLinkSettings = [
  'occurrencesHighlight.enabled',
  'suggest.paths.enabled',
  'suggest.paths.includeWorkspaceHeaderCompletions',
  'preferredMdPathExtensionStyle',
  'validate.enabled',
  'validate.fileLinks.enabled',
  'validate.fileLinks.markdownFragmentLinks',
  'validate.fragmentLinks.enabled',
  'validate.referenceLinks.enabled',
  'validate.unusedLinkDefinitions.enabled',
  'validate.duplicateLinkDefinitions.enabled',
  'validate.ignoredLinks',
];

extension _WorkbenchMarkdown on _WorkbenchPageState {
  void _configureMarkdownDocuments() {
    for (final doc in _allDocs) {
      if (doc._shared.lspRoot?.markdown == true) {
        _configureMarkdownDocument(doc);
      }
    }
  }

  void _configureMarkdownDocument(OpenDoc doc, {bool force = false}) {
    final settings =
        _currentExplorerSettings.configuration.forResource(doc.uri);
    final options = jsonEncode({
      for (final name in _markdownLinkSettings)
        name: settings.getValue('markdown.$name'),
    });
    if (!force && _markdownResourceSettings[doc._shared] == options) return;
    try {
      doc.doc.core.lsp.configureMarkdown(doc.id, options);
      _markdownResourceSettings[doc._shared] = options;
    } on AlulaException catch (error) {
      debugPrint('无法更新 Markdown 链接设置：$error');
    }
  }

  void _refreshMarkdownLinks() {
    final doc = _allDocs
        .where((doc) => doc._shared.lspRoot?.markdown == true)
        .firstOrNull;
    if (doc == null) return;
    // The Markdown worker shares the workspace roots and receives each batch
    // once, independent of how many Markdown tabs are open.
    try {
      doc.doc.core.lsp.configureMarkdown(doc.id, '{"refresh":true}');
    } on AlulaException catch (error) {
      debugPrint('无法刷新 Markdown 链接：$error');
    }
  }
}
