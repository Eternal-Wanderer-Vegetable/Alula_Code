part of 'workbench_page.dart';

final _phpBasicSuggestions = Expando<bool>();

extension _WorkbenchPhp on _WorkbenchPageState {
  void _configurePhpDocuments() {
    _phpLint.reconcile();
    for (final doc in _allDocs) {
      if (doc._shared.lspRoot?.family == WorkspaceLspFamily.php) {
        _configurePhpDocument(doc);
      }
    }
  }

  void _configurePhpDocument(OpenDoc doc, {bool force = false}) {
    final settings =
        _currentExplorerSettings.configuration.forResource(doc.uri);
    final enabled =
        settings.getValue('php.suggest.basic', languageId: 'php') != false;
    if (!force && _phpBasicSuggestions[doc._shared] == enabled) return;
    try {
      doc.doc.core.lsp.configurePhp(doc.id, jsonEncode({'basic': enabled}));
      _phpBasicSuggestions[doc._shared] = enabled;
    } on AlulaException catch (error) {
      debugPrint('无法更新 PHP 补全设置：$error');
    }
  }
}
