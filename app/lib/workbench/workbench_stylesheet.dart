part of 'workbench_page.dart';

final _stylesheetResourceSettings = Expando<String>();

const _stylesheetLintRules = [
  'compatibleVendorPrefixes',
  'vendorPrefix',
  'duplicateProperties',
  'emptyRules',
  'importStatement',
  'boxModel',
  'universalSelector',
  'zeroUnits',
  'fontFaceProperties',
  'hexColorLength',
  'argumentsInColorFunction',
  'unknownProperties',
  'validProperties',
  'ieHack',
  'unknownVendorSpecificProperties',
  'propertyIgnoredDueToDisplay',
  'important',
  'float',
  'idSelector',
  'unknownAtRules',
];

const _stylesheetFormattingSettings = [
  'enable',
  'newlineBetweenSelectors',
  'newlineBetweenRules',
  'spaceAroundSelectorSeparator',
  'braceStyle',
  'preserveNewLines',
  'maxPreserveNewLines',
];

extension _WorkbenchStylesheet on _WorkbenchPageState {
  Future<List<WorkspaceTextEdit>?> _formatWithStylesheet(
    LanguageFormattingRequest request,
  ) async {
    final doc =
        _allDocs.where((doc) => doc.id == request.documentId).firstOrNull;
    if (doc == null || doc._shared.lspRoot?.stylesheet != true) return null;
    final configuration = _stylesheetResourceSettings[doc._shared];
    final edits = await _formatWithLanguageServer(request);
    if (doc._shared.lspRoot?.stylesheet != true ||
        _stylesheetResourceSettings[doc._shared] != configuration) {
      return null;
    }
    return edits;
  }

  void _configureStylesheetDocuments() {
    for (final doc in _allDocs) {
      if (doc._shared.lspRoot?.stylesheet == true) {
        _configureStylesheetDocument(doc);
      }
    }
    if (_active?._shared.lspRoot?.stylesheet == true) {
      _syncCommandContext();
    }
  }

  void _configureStylesheetDocument(OpenDoc doc, {bool force = false}) {
    final language = _documentLanguage(doc);
    final configuration = _currentExplorerSettings.configuration;
    final settings = configuration.forResource(doc.uri);
    final options = jsonEncode({
      'customData':
          _workspaceLanguageDataSources(configuration, 'css.customData'),
      'validate': settings.getValue('$language.validate') != false,
      'lint': {
        for (final rule in _stylesheetLintRules)
          if (settings.getValue('$language.lint.$rule') case final value?)
            rule: value,
      },
      'completion': {
        'triggerPropertyValueCompletion': settings.getValue(
                '$language.completion.triggerPropertyValueCompletion') !=
            false,
        'completePropertyWithSemicolon': settings.getValue(
                '$language.completion.completePropertyWithSemicolon') !=
            false,
      },
      'format': {
        for (final name in _stylesheetFormattingSettings)
          if (settings.getValue('$language.format.$name') case final value?)
            name: value,
      },
      'hover': {
        'documentation':
            settings.getValue('$language.hover.documentation') != false,
        'references': settings.getValue('$language.hover.references') != false,
      },
    });
    if (!force && _stylesheetResourceSettings[doc._shared] == options) return;
    try {
      doc.doc.core.lsp.configureStylesheet(doc.id, options);
      _stylesheetResourceSettings[doc._shared] = options;
    } on AlulaException catch (error) {
      debugPrint('无法更新样式表语言设置：$error');
    }
  }
}
