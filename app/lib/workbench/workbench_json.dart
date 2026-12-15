part of 'workbench_page.dart';

final _jsonResourceSettings = Expando<String>();
const _jsonSchemaCacheSlots = 64;

extension _WorkbenchJson on _WorkbenchPageState {
  Future<List<WorkspaceTextEdit>?> _formatWithJson(
    LanguageFormattingRequest request,
  ) async {
    final doc =
        _allDocs.where((doc) => doc.id == request.documentId).firstOrNull;
    if (doc == null || doc._shared.lspRoot?.jsonLanguage != true) return null;
    final configuration = _jsonResourceSettings[doc._shared];
    final edits = await _formatWithLanguageServer(request);
    if (doc._shared.lspRoot?.jsonLanguage != true ||
        _jsonResourceSettings[doc._shared] != configuration) {
      return null;
    }
    return edits;
  }

  void _configureJsonDocuments() {
    for (final doc in _allDocs) {
      if (doc._shared.lspRoot?.jsonLanguage == true) {
        _configureJsonDocument(doc);
      }
    }
    if (_active?._shared.lspRoot?.jsonLanguage == true) {
      _syncCommandContext();
    }
  }

  void _configureJsonDocument(OpenDoc doc, {bool force = false}) {
    final root = doc._shared.lspRoot?.path;
    if (root == null) return;
    final configuration = _currentExplorerSettings.configuration;
    final settings = configuration.forResource(doc.uri);
    final options = jsonEncode({
      'schemas': _jsonSchemaAssociations(
        settings.inspect('json.schemas').layerValues,
        root,
      ),
      'validate': _settingsDocumentScope(doc) == null &&
          settings.getValue('json.validate.enable') != false,
      'format': settings.getValue('json.format.enable') != false,
      'keepLines': settings.getValue('json.format.keepLines') == true,
      'remoteSchemas': {
        'enabled': settings.getValue('json.schemaDownload.enable') != false,
        'trusted': _languageServicesTrusted,
        'domains': settings.getValue('json.schemaDownload.trustedDomains'),
        'proxy': settings.getValue('http.proxy'),
        'proxySupport': settings.getValue('http.proxySupport'),
        'cacheDirectory': _jsonSchemaCacheDirectory,
      },
    });
    if (!force && _jsonResourceSettings[doc._shared] == options) return;
    try {
      doc.doc.core.lsp.configureJson(doc.id, options);
      _jsonResourceSettings[doc._shared] = options;
    } on AlulaException catch (error) {
      debugPrint('无法更新 JSON 语言设置：$error');
    }
  }

  String get _jsonSchemaCacheDirectory =>
      p.join(p.dirname(_userSettingsPath), 'cache', 'json-schemas');

  Future<void> _clearJsonSchemaCache() async {
    final directory = Directory(_jsonSchemaCacheDirectory);
    try {
      await directory.create(recursive: true);
      for (var slot = 0; slot < _jsonSchemaCacheSlots; slot++) {
        final suffix = slot.toRadixString(16).padLeft(2, '0');
        final cached = File(p.join(directory.path, 'slot-$suffix.json'));
        try {
          await cached.delete();
        } on PathNotFoundException {
          // Another window may have cleared the same profile cache.
        }
      }
      final generation = '${DateTime.now().microsecondsSinceEpoch}-$pid';
      await File(p.join(directory.path, 'generation'))
          .writeAsString(generation, flush: true);
      if (mounted && !_disposing) {
        _notifications.notify(
          severity: WorkbenchNotificationSeverity.info,
          message: '已清理 JSON 架构缓存',
          source: 'JSON',
          sourceId: 'json.clearCache',
        );
      }
    } on FileSystemException catch (error) {
      if (mounted && !_disposing) {
        _notifications.notify(
          severity: WorkbenchNotificationSeverity.error,
          message: '清理 JSON 架构缓存失败：${error.message}',
          source: 'JSON',
          sourceId: 'json.clearCache',
        );
      }
    }
  }

  List<Map<String, Object?>> _jsonSchemaAssociations(
    Map<ConfigurationLayer, Object?> layers,
    String root,
  ) {
    final associations = <Map<String, Object?>>[];
    final folderUri = localFileUri(root);
    final workspaceFile = _workspaceFile;

    void add(Object? layer,
        {String? base, bool folder = false, bool expand = false}) {
      if (layer is! List) return;
      for (final entry in layer) {
        if (associations.length >= 32) return;
        if (entry is! Map) continue;
        final rawUrl = entry['url'];
        final schema = entry['schema'];
        final inlined = schema is Map || schema is bool;
        if (rawUrl is! String && !inlined) continue;
        final url = switch (rawUrl) {
          final String value
              when base != null &&
                  (value.startsWith('.') || value.startsWith('/')) =>
            localFileUri(p.normalize(
                p.join(base, value.replaceFirst(RegExp(r'^/+'), '')))),
          final String value when p.isAbsolute(value) => localFileUri(value),
          final String value => value,
          _ => null,
        };
        associations.add({
          if (url != null) 'url': url,
          if (inlined) 'schema': schema,
          if (entry['fileMatch'] case final List patterns)
            'fileMatch': patterns.whereType<String>().toList(growable: false),
          if (folder) 'folderUri': folderUri,
          if (expand) 'workspaceFolder': folderUri,
        });
      }
    }

    add(layers[ConfigurationLayer.user]);
    add(
      layers[ConfigurationLayer.workspace],
      base: workspaceFile == null ? root : p.dirname(workspaceFile.path),
      expand: workspaceFile == null,
    );
    add(layers[ConfigurationLayer.folder],
        base: root, folder: true, expand: true);
    return associations;
  }
}
