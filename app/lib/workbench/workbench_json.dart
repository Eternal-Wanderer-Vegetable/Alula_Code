part of 'workbench_page.dart';

final _jsonResourceSettings = Expando<String>();
final _jsonSettingsCatalogs = Expando<_JsonSettingsCatalog>();
const _jsonSchemaCacheSlots = 64;

class _JsonSettingsCatalog {
  String? profile;
  int revision = 0;
  String encoded = '[{},{}]';
  Map<String, Map<String, Object?>> contributed = const {};
  Map<String, Object?> extensionSchemas = const {};
  final projections = <SettingsDocumentScope, Map<String, Object?>>{};
  Future<void>? pending;
  String? pendingProfile;
  bool refreshAfterPending = false;
}

extension _WorkbenchJson on _WorkbenchPageState {
  _JsonSettingsCatalog get _jsonSettingsCatalog =>
      _jsonSettingsCatalogs[this] ??= _JsonSettingsCatalog();

  SettingsJsonSchema _projectedSettingsSchema(SettingsDocumentScope scope,
      {Set<String> sharedProfileKeys = const {}}) {
    final catalog = _jsonSettingsCatalog;
    return SettingsJsonSchema(
      scope,
      ConfigurationDefaults.current,
      sharedProfileKeys: sharedProfileKeys,
      contributed:
          catalog.profile == _activeProfileId ? catalog.contributed : const {},
    );
  }

  Future<void> _refreshJsonSettingsCatalog({bool afterPending = false}) {
    final catalog = _jsonSettingsCatalog;
    final profile = _activeProfileId;
    if (catalog.pendingProfile == profile && catalog.pending != null) {
      if (afterPending) catalog.refreshAfterPending = true;
      return catalog.pending!;
    }
    catalog.pendingProfile = profile;
    catalog.refreshAfterPending = false;
    final future = () async {
      final extensions = await _snippetExtensionState();
      final contributed = await readLocalExtensionConfiguration(
        _profileStore.localExtensionsDirectory,
        extensions,
      );
      if (!mounted || _disposing || profile != _activeProfileId) return;
      final encoded = jsonEncode([contributed.settings, contributed.schemas]);
      final changed = catalog.encoded != encoded ||
          (catalog.profile != profile &&
              (contributed.settings.isNotEmpty ||
                  contributed.schemas.isNotEmpty));
      catalog
        ..profile = profile
        ..encoded = encoded
        ..contributed = contributed.settings
        ..extensionSchemas = contributed.schemas;
      if (!changed) return;
      catalog.revision++;
      catalog.projections.clear();
      for (final doc in _allDocs) {
        if (doc._shared.lspRoot?.jsonLanguage == true) {
          _configureJsonDocument(doc);
        }
      }
      _settingsSchemaDidChange();
    }();
    catalog.pending = future;
    return future.whenComplete(() {
      if (!identical(catalog.pending, future)) return;
      catalog.pending = null;
      if (catalog.refreshAfterPending && mounted && !_disposing) {
        unawaited(_refreshJsonSettingsCatalog());
      }
    });
  }

  bool _isUserSnippetFile(String path) =>
      p.extension(path).toLowerCase() == '.json' &&
      _pathsEqual(p.dirname(path), _userSnippetsDirectory);

  String? _configurationSchemaKind(OpenDoc doc) {
    final path = doc.path;
    if (path == null) return null;
    if (_isUserSnippetFile(path)) return 'snippets';
    if (p.extension(path).toLowerCase() == '.code-snippets') {
      return 'global-snippets';
    }
    if (_pathsEqual(path, _userTasksPath)) return 'tasks';
    final root = containingWorkspaceRoot(_workspaceRoots, path);
    if (root == null) return null;
    final directory = p.join(root, '.vscode');
    if (_pathsEqual(path, p.join(directory, 'tasks.json'))) return 'tasks';
    if (_pathsEqual(path, p.join(directory, 'launch.json'))) return 'launch';
    return null;
  }

  bool _hasScopedJsonSchema(OpenDoc doc) =>
      _settingsDocumentScope(doc) != null ||
      _configurationSchemaKind(doc) != null;

  bool _usesProfileJsonSchema(OpenDoc doc) {
    final name = p.basename(doc.path ?? '');
    return _hasScopedJsonSchema(doc) ||
        name == 'package.json' ||
        name == 'bower.json';
  }

  Future<List<SettingsCompletion>> _nativeSettingsCompletions(
    OpenDoc doc,
    int version,
    int caret,
    bool Function() current,
  ) async {
    if (doc._shared.lspRoot?.jsonLanguage != true || !current()) {
      return const [];
    }
    CompletionResult? result;
    try {
      result = await doc.doc.core.lsp.completion(
        doc.id,
        caret,
        timeoutMs: 1200,
        isCurrent: current,
      );
    } on AlulaException {
      return const [];
    }
    if (result == null || result.version != version || !current()) {
      return const [];
    }
    final items = <SettingsCompletion>[];
    final knownLabels = <String>{};
    for (final row in result.candidates) {
      if (!current()) return const [];
      if (knownLabels.contains(row.label)) continue;
      final candidate = SuggestCandidate.lsp(row);
      try {
        final edit = completionEdit(
          candidate,
          doc.doc,
          version: version,
          fallback: (start: caret, end: caret),
          caret: caret,
          replace: true,
        );
        if (edit.additional.isNotEmpty || edit.command != null) continue;
        final expansion = candidate.isSnippet
            ? await expandSnippetTemplate(edit.main.text)
            : null;
        final text = expansion?.text ?? edit.main.text;
        final tabstop = expansion?.tabstopOrder.firstOrNull;
        final position = tabstop == null
            ? text.length
            : expansion?.rangesFor(tabstop).firstOrNull?.startUtf16 ??
                text.length;
        if (!knownLabels.add(row.label)) continue;
        items.add((
          label: row.label,
          text: text,
          start: edit.main.range.start,
          end: edit.main.range.end,
          caret: edit.main.range.start + position,
        ));
      } on CompletionApplyException {
        continue;
      } on SnippetTemplateException {
        continue;
      } on AlulaException {
        return const [];
      }
    }
    return items;
  }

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
    if (_allDocs.any(_usesProfileJsonSchema)) {
      unawaited(_refreshJsonSettingsCatalog());
    }
    for (final doc in _allDocs) {
      if (doc._shared.lspRoot?.jsonLanguage == true) {
        _configureJsonDocument(doc);
      } else if (_hasScopedJsonSchema(doc)) {
        unawaited(_ensureLanguageService(doc, allowStart: true));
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
    final scope = _settingsDocumentScope(doc);
    final kind = scope == SettingsDocumentScope.workspaceFile
        ? 'workspace'
        : _configurationSchemaKind(doc);
    final catalog = _jsonSettingsCatalog;
    final profile = _activeProfileId;
    if (_usesProfileJsonSchema(doc) && catalog.profile != profile) {
      catalog.projections.clear();
      unawaited(_refreshJsonSettingsCatalog());
    }
    final extensionSchemas = catalog.profile == profile
        ? catalog.extensionSchemas
        : const <String, Object?>{};
    final disabled = extensionSchemas['disabledBuiltIns'];
    final validate = settings.getValue('json.validate.enable') != false;
    int resultLimit(String key, [String? languageId]) {
      final value = settings.getValue(key, languageId: languageId);
      final limit = value is num && value.isFinite && value >= 1
          ? value.toInt()
          : 5000;
      return limit + 1;
    }
    final options = <String, Object?>{
      'schemas': _jsonSchemaAssociations(
        settings.inspect('json.schemas').layerValues,
        root,
      ),
      'validate': validate,
      // The JSON client asks for one extra item to detect truncation.
      'resultLimit': resultLimit('json.maxItemsComputed'),
      'jsonFoldingLimit': resultLimit('editor.foldingMaximumRegions', 'json'),
      'jsoncFoldingLimit': resultLimit('editor.foldingMaximumRegions', 'jsonc'),
      'jsonColorDecoratorLimit': resultLimit('editor.colorDecoratorsLimit', 'json'),
      'jsoncColorDecoratorLimit': resultLimit('editor.colorDecoratorsLimit', 'jsonc'),
      'format': settings.getValue('json.format.enable') != false,
      'keepLines': settings.getValue('json.format.keepLines') == true,
      'packageSchemas': disabled is! List || !disabled.contains('vscode.npm'),
      'remoteSchemas': {
        'enabled': settings.getValue('json.schemaDownload.enable') != false,
        'trusted': _languageServicesTrusted,
        'domains': settings.getValue('json.schemaDownload.trustedDomains'),
        'proxy': settings.getValue('http.proxy'),
        'proxySupport': settings.getValue('http.proxySupport'),
        'cacheDirectory': _jsonSchemaCacheDirectory,
      },
    };
    final schemaName = kind ?? scope?.name;
    final schemaKey =
        schemaName == null ? null : '$schemaName-${catalog.revision}-$profile';
    final signature = jsonEncode([options, schemaKey]);
    if (!force && _jsonResourceSettings[doc._shared] == signature) return;
    if (schemaKey != null) {
      final uri = switch (kind) {
        'workspace' => 'vscode://schemas/workspaceConfig',
        'tasks' || 'launch' || 'snippets' || 'global-snippets' =>
          'vscode://schemas/$kind',
        _ => 'vscode://schemas/settings/$schemaName',
      };
      options['configurationSchema'] = {
        'key': schemaKey,
        'uri': uri,
        if (kind != null) 'kind': kind,
        if (kind != null &&
            kind != 'snippets' &&
            kind != 'global-snippets' &&
            extensionSchemas.isNotEmpty)
          'contributions': extensionSchemas,
        if (scope != null)
          'schema': catalog.projections.putIfAbsent(
              scope, () => _projectedSettingsSchema(scope).nativeSchema()),
      };
    }
    try {
      doc.doc.core.lsp.configureJson(doc.id, jsonEncode(options));
      _jsonResourceSettings[doc._shared] = signature;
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
