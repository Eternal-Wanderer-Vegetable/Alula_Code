part of 'workbench_page.dart';

extension _ConfigurationEditing on _WorkbenchPageState {
  bool _launchTargetDocument(OpenDoc doc) =>
      p.basename(doc.path ?? '') == 'launch.json' &&
      _documentLanguage(doc) == 'jsonc';

  Future<List<ConfigurationProposal>> _configurationProposals(
      OpenDoc doc, int caret, String text) async {
    final name = p.basename(doc.path ?? '');
    final language = _documentLanguage(doc);
    if (!hasConfigurationProvider(name, language)) return const [];
    final profile = _activeProfileId;
    final workspace = _quickOpenWorkspaceGeneration;
    bool current() =>
        mounted &&
        !_disposing &&
        profile == _activeProfileId &&
        workspace == _quickOpenWorkspaceGeneration;
    final extensions = <String>[];
    if (name == 'extensions.json' ||
        name.endsWith('.code-workspace') && text.contains('recommendations') ||
        name == 'settings.json' &&
            (text.contains('settingsSync.ignoredExtensions') ||
                text.contains('remote.extensionKind'))) {
      final assets = DefaultAssetBundle.of(context);
      final state = await _snippetExtensionState();
      if (!current()) return const [];
      final installed = await readProfileExtensionInventory(
          assets, _profileStore.localExtensionsDirectory);
      if (!current()) return const [];
      for (final row in installed) {
        if (state.isEnabled(row.id, builtIn: row.bundled) &&
            row.supportsVersion(state.selection(row.id))) {
          extensions.add(row.id);
        }
      }
    }
    return configurationProposals(
      name: name,
      language: language,
      text: text,
      caret: caret,
      languages:
          BundledLanguageAssociations.instance.modes.map((mode) => mode.id),
      keys: name == 'keybindings.json' || name == 'package.json'
          ? _commands.context.completionTypes
          : const {},
      extensions: extensions,
    ).take(512).toList();
  }

  Future<List<SuggestCandidate>> _configurationSuggestions(
      OpenDoc doc, int caret, bool Function() current) async {
    final name = p.basename(doc.path ?? '');
    if (!hasConfigurationProvider(name, _documentLanguage(doc)) ||
        doc.inputWindow.totalUtf16Length > configurationProposalLimit) {
      return const [];
    }
    final snapshot = doc.doc.resync();
    final rows = await _configurationProposals(doc, caret, snapshot.content);
    if (!current() || snapshot.version != doc.doc.version || rows.isEmpty) {
      return const [];
    }
    final positions = <int, Map<String, int>>{};
    Map<String, int> at(int offset) => positions.putIfAbsent(offset, () {
          final position = doc.doc.positionAt(offset);
          return {'line': position.line, 'character': position.character};
        });
    return [
      for (final item in rows)
        SuggestCandidate(
            label: item.label,
            insertText: item.text,
            source: 'configuration-editing',
            detail: item.detail,
            kind: item.insertEnd == null ? 12 : 21,
            isSnippet: item.snippet,
            metadata: {
              'textEdit': {
                'newText': item.text,
                if (item.insertEnd == null)
                  'range': {'start': at(item.start), 'end': at(item.end)}
                else ...{
                  'insert': {
                    'start': at(item.start),
                    'end': at(item.insertEnd!)
                  },
                  'replace': {'start': at(item.start), 'end': at(item.end)},
                },
              }
            })
    ];
  }
}

List<SuggestCandidate> _mergeConfigurationSuggestions(
    List<SuggestCandidate> dynamicRows, List<SuggestCandidate> ordinary) {
  if (dynamicRows.isEmpty) return ordinary;
  final labels =
      dynamicRows.expand((row) => [row.label, jsonEncode(row.label)]).toSet();
  return [
    ...dynamicRows,
    ...ordinary.where((row) => !labels.contains(row.label))
  ];
}
