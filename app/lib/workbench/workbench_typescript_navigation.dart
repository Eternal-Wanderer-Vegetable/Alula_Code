part of 'workbench_page.dart';

typedef _TypeScriptNavigationKey = ({String root, int service, int project});

extension _WorkbenchTypeScriptNavigation on _WorkbenchTypeScript {
  _TypeScriptNavigationKey? navigationKey(OpenDoc? doc) {
    if (doc == null || !_available) return null;
    final binding = _attached[doc.id];
    if (binding == null || binding != _binding(doc)) return null;
    final sdk = _sdkStates[binding.root];
    if (sdk == null) return null;
    return (
      root: binding.root,
      service: sdk.generation,
      project: _navigationRevisions[binding.root] ?? 0,
    );
  }

  bool navigationKeyIsCurrent(_TypeScriptNavigationKey key) =>
      _available &&
      _sdkStates[key.root]?.generation == key.service &&
      (_navigationRevisions[key.root] ?? 0) == key.project;

  bool supportsNavigation(OpenDoc? doc) => navigationKey(doc) != null;

  bool supportsSourceDefinition(OpenDoc? doc) {
    final key = navigationKey(doc);
    return key != null &&
        _typeScriptAtLeast(_sdkStates[key.root]?.version, 4, 7);
  }

  bool supportsFileReferences(OpenDoc? doc) {
    final key = navigationKey(doc);
    return key != null &&
        _typeScriptAtLeast(_sdkStates[key.root]?.version, 4, 2);
  }

  T _navigationSetting<T>(
    String root,
    String name,
    String legacySection,
    T fallback,
  ) {
    final settings = _sdkConfiguration(root);
    final unified = settings.inspect('js/ts.$name');
    final value = unified.source == ConfigurationLayer.defaults
        ? settings.getValue('$legacySection.$name')
        : unified.value;
    return value is T ? value : fallback;
  }

  Future<Object?> _positionRequest(
    OpenDoc doc,
    int offset,
    int version,
    String command, {
    Map<String, Object?> arguments = const {},
    TypeScriptCompletionOptions? completion,
    TypeScriptCompletionOptions? rename,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || doc.doc.version != version) return null;
    final position = doc.doc.positionAt(offset);
    if (position.version != version || position.offsetUtf16 != offset) {
      return null;
    }
    final reply = await _projectRequest(
      doc,
      command,
      arguments: {
        ...arguments,
        'line': position.line + 1,
        'offset': position.character + 1,
      },
      completion: completion,
      rename: rename,
      isCurrent: isCurrent,
    );
    return reply?['body'];
  }

  Future<DefinitionResult?> navigationDefinition(
    OpenDoc doc,
    int offset,
    int version,
    LocationPeekKind kind, {
    required bool sourceDefinition,
    required bool Function() isCurrent,
  }) async {
    final key = navigationKey(doc);
    if (key == null) return null;
    final command = sourceDefinition
        ? 'findSourceDefinition'
        : switch (kind) {
            LocationPeekKind.implementation => 'implementation',
            LocationPeekKind.typeDefinition => 'typeDefinition',
            _ => 'definitionAndBoundSpan',
          };
    bool current() => isCurrent() && navigationKey(doc) == key;
    final result = await _positionRequest(
      doc,
      offset,
      version,
      command,
      isCurrent: current,
    );
    if (!current()) return null;
    final fallback = typeScriptDefinition(version, result);
    if (sourceDefinition ||
        kind != LocationPeekKind.definition ||
        !supportsSourceDefinition(doc)) {
      return fallback;
    }
    final binding = _attached[doc.id]!;
    final legacy =
        binding.language.startsWith('javascript') ? 'javascript' : 'typescript';
    final preferSource = _navigationSetting(
      key.root,
      'preferGoToSourceDefinition',
      legacy,
      false,
    );
    if (!preferSource) return fallback;
    final source = await _positionRequest(
      doc,
      offset,
      version,
      'findSourceDefinition',
      isCurrent: current,
    );
    return current() ? typeScriptDefinition(version, source) ?? fallback : null;
  }

  Future<ReferencesResult?> navigationReferences(
    OpenDoc doc,
    int offset,
    int version, {
    required bool includeDeclaration,
    required bool fileReferences,
    required bool Function() isCurrent,
  }) async {
    final key = navigationKey(doc);
    if (key == null) return null;
    bool current() => isCurrent() && navigationKey(doc) == key;
    final Object? body;
    if (fileReferences) {
      final reply = await _projectRequest(
        doc,
        'fileReferences',
        isCurrent: current,
      );
      body = reply?['body'];
    } else {
      body = await _positionRequest(
        doc,
        offset,
        version,
        'references',
        isCurrent: current,
      );
    }
    return current()
        ? typeScriptReferences(
            version,
            body,
            includeDeclaration: includeDeclaration,
          )
        : null;
  }

  Future<HoverResult?> navigationHover(
    OpenDoc doc,
    int offset,
    int version,
    bool Function() isCurrent,
  ) async {
    final key = navigationKey(doc);
    if (key == null) return null;
    bool current() => isCurrent() && navigationKey(doc) == key;
    final body = await _positionRequest(
      doc,
      offset,
      version,
      'quickinfo',
      isCurrent: current,
    );
    return current()
        ? typeScriptHover(doc.doc, version, _attached[doc.id]!.language, body)
        : null;
  }

  Future<SignatureHelpSnapshot?> navigationSignature(
    OpenDoc doc,
    int offset,
    int version, {
    required SignatureHelpTrigger trigger,
    required String? character,
    required bool retrigger,
    required String? selectedLabel,
    required bool Function() isCurrent,
  }) async {
    final key = navigationKey(doc);
    if (key == null) return null;
    bool current() => isCurrent() && navigationKey(doc) == key;
    final hasCharacter =
        trigger == SignatureHelpTrigger.character && character != null;
    final kind = hasCharacter
        ? (retrigger ? 'retrigger' : 'characterTyped')
        : trigger == SignatureHelpTrigger.contentChange && retrigger
            ? 'retrigger'
            : 'invoked';
    final body = await _positionRequest(
      doc,
      offset,
      version,
      'signatureHelp',
      isCurrent: current,
      arguments: {
        'triggerReason': {
          'kind': kind,
          if (hasCharacter) 'triggerCharacter': character,
        },
      },
    );
    return current()
        ? typeScriptSignatureHelp(version, body, selectedLabel: selectedLabel)
        : null;
  }

  Future<DocumentSymbolSnapshot?> navigationDocumentSymbols(
    OpenDoc doc,
    int version,
    bool Function() isCurrent,
  ) async {
    final key = navigationKey(doc);
    if (key == null) return null;
    bool current() => isCurrent() && navigationKey(doc) == key;
    final reply = await _projectRequest(doc, 'navtree', isCurrent: current);
    if (!current()) return null;
    final snapshot = await typeScriptDocumentSymbols(
      doc.id,
      version,
      reply?['body'],
    );
    return current() ? snapshot : null;
  }

  List<OpenDoc> workspaceSymbolDocuments(OpenDoc? source) {
    final roots = <String>{};
    final documents = <OpenDoc>[
      if (source != null && supportsNavigation(source)) source,
      for (final doc in _workbench._allDocs)
        if (!identical(doc, source) && supportsNavigation(doc)) doc,
    ];
    if (documents.isEmpty) return const [];
    final root = _attached[documents.first.id]!.root;
    if (_navigationSetting(
          root,
          'workspaceSymbols.scope',
          'typescript',
          'allOpenProjects',
        ) ==
        'currentProject') {
      return [documents.first];
    }
    return documents
        .where((doc) => roots.add(_attached[doc.id]!.root))
        .toList();
  }

  Future<List<Map<String, Object?>>?> navigationWorkspaceSymbols(
    OpenDoc doc,
    String query,
    bool Function() isCurrent,
  ) async {
    final key = navigationKey(doc);
    if (key == null) return null;
    bool current() => isCurrent() && navigationKey(doc) == key;
    final allProjects = _navigationSetting(
          key.root,
          'workspaceSymbols.scope',
          'typescript',
          'allOpenProjects',
        ) !=
        'currentProject';
    final excludeLibraries = _navigationSetting(
      key.root,
      'workspaceSymbols.excludeLibrarySymbols',
      'typescript',
      true,
    );
    final reply = await _projectRequest(
      doc,
      'navto',
      arguments: {'searchValue': query, 'maxResultCount': 256},
      workspaceSymbols: (
        allProjects: allProjects,
        excludeLibraries: excludeLibraries,
      ),
      isCurrent: current,
    );
    return current() && reply != null
        ? typeScriptWorkspaceSymbols(reply['body'])
        : null;
  }
}
