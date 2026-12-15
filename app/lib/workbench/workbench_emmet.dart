part of 'workbench_page.dart';

typedef _EmmetInsertion = ({TextSelection range, String template});

final class _EmmetSession {
  const _EmmetSession(this.root, this.owner, this.started);

  final String root;
  final AlulaDoc owner;
  final Future<bool> started;
}

final class _WorkbenchEmmet {
  _WorkbenchEmmet(this._workbench);

  static const command = 'editor.emmet.action.expandAbbreviation';
  static const _xml = {'xml', 'xsl'};
  static const _stylesheets = {'css', 'scss', 'sass', 'less', 'stylus'};
  static const _languages = {
    'html',
    'jade',
    'slim',
    'haml',
    ..._xml,
    ..._stylesheets,
    'javascriptreact',
    'typescriptreact',
  };
  static const _aliases = {'pug', 'jsx', 'jsx-tags', 'sass-indented'};
  static const _mapping = {'handlebars': 'html', 'php': 'html'};
  static const _numbers = '0123456789';
  static const _stylesheetTriggers = ':!-$_numbers';
  static const _markupTriggers = '!.}:*\$]/>$_numbers';

  final _WorkbenchPageState _workbench;
  _EmmetSession? _session;
  Future<void>? stopping;

  bool get _available =>
      _workbench.mounted &&
      !_workbench._disposing &&
      !_workbench._closingWorkbenchWindow &&
      (_workbench._workspaceTrust != null ||
          _workbench._initialWorkspaceTrust == null) &&
      _workbench._languageServicesTrusted;

  ConfigurationLayers _settings(OpenDoc doc) =>
      _workbench._currentExplorerSettings.configuration.forResource(doc.uri);

  Object? _setting(OpenDoc doc, String key) => _settings(doc)
      .getValue('emmet.$key', languageId: _workbench._documentLanguage(doc));

  List<String> _strings(Object? value) => value is List
      ? value.whereType<String>().toList(growable: false)
      : const [];

  String? _language(OpenDoc doc) {
    final language = _workbench._documentLanguage(doc);
    final excluded = _strings(_setting(doc, 'excludeLanguages'));
    if (excluded.contains(language)) return null;
    final settings = _setting(doc, 'includeLanguages');
    final map = {
      ..._mapping,
      if (settings is Map) ...settings,
    };
    final mapped = map[language];
    final effective =
        mapped is String && _languages.contains(mapped) ? mapped : language;
    return !excluded.contains(effective) &&
            (_languages.contains(effective) || _aliases.contains(effective))
        ? effective
        : null;
  }

  bool _eligible(OpenDoc doc) =>
      !doc._shared.closed && !doc.doc.readOnly && _language(doc) != null;

  bool _enabled(OpenDoc doc) => _available && _eligible(doc);

  bool isTabEnabled(OpenDoc doc) =>
      _eligible(doc) &&
      (_available || _workbench._initialWorkspaceTrust != null) &&
      _setting(doc, 'triggerExpansionOnTab') == true;

  bool hasSuggestions(OpenDoc doc) =>
      _enabled(doc) && _setting(doc, 'showExpandedAbbreviation') != 'never';

  Future<void> expandActive() async {
    if (_workbench._active case final doc?) await expand(doc);
  }

  void reconcile() {
    if (_session != null && !_workbench._allDocs.any(_enabled)) close();
  }

  bool isTrigger(OpenDoc doc, String character) {
    if (!hasSuggestions(doc)) return false;
    final language = _language(doc);
    final triggers =
        _stylesheets.contains(language) ? _stylesheetTriggers : _markupTriggers;
    return triggers.contains(character);
  }

  String _rootFor(OpenDoc doc) =>
      _workbench._workspaceRoot ??
      (doc.path == null
          ? Directory.current.absolute.path
          : p.dirname(doc.path!));

  Future<_EmmetSession?> _service(OpenDoc doc) async {
    if (!_enabled(doc)) return null;
    final root = _rootFor(doc);
    if (_session case final session? when session.root == root) {
      return await session.started && identical(_session, session)
          ? session
          : null;
    }
    if (_session != null) close();
    if (stopping case final stopped?) await stopped;
    if (!_enabled(doc) || root != _rootFor(doc)) return null;
    if (_session != null) return _service(doc);
    final command =
        _workbench._bundledLanguageServerCommand('emmet_server.mjs');
    final core = _workbench._core;
    if (command == null || core == null) return null;
    final owner = core.openDoc(_workbench._nextDocId++, '');
    final starting = startEmmetLanguageService(owner.id, root, command);
    final session = _session = _EmmetSession(root, owner, starting);
    try {
      if (await starting && identical(_session, session)) return session;
    } on Exception catch (error) {
      debugPrint('Emmet server: $error');
    }
    if (identical(_session, session)) close();
    return null;
  }

  List<Map<String, int>> _ranges(List<TextSelection> selections) => [
        for (final range in selections)
          {'start': range.start, 'end': range.end},
      ];

  Future<List<Map<String, Object?>>> _request(
    OpenDoc doc,
    String mode,
    List<TextSelection> selections,
    bool Function() current,
  ) async {
    try {
      final session = await _service(doc);
      if (session == null || !current()) return const [];
      final language = _workbench._documentLanguage(doc);
      final config = _settings(doc);
      final result = await readEmmetAbbreviations(session.owner.id, {
        'doc': doc.id,
        'version': doc.doc.version,
        'mode': mode,
        'language': language,
        'selections': _ranges(selections),
        'settings': {
          for (final key in const [
            'includeLanguages',
            'excludeLanguages',
            'showExpandedAbbreviation',
            'showAbbreviationSuggestions',
            'showSuggestionsAsSnippets',
            'variables',
            'syntaxProfiles',
            'preferences',
            'extensionsPath',
            'optimizeStylesheetParsing',
          ])
            key: config.getValue('emmet.$key', languageId: language),
          'workspaceRoots': _workbench._workspaceRoots.paths,
          'indentation': doc.insertSpaces
              ? ' ' * doc._shared.indentation.indentSize
              : '\t',
        },
      });
      return current() && identical(_session, session) ? result : const [];
    } on Exception catch (error) {
      debugPrint('Emmet request: $error');
      return const [];
    }
  }

  Future<List<SuggestCandidate>> completions(
    OpenDoc doc,
    int offset,
    bool Function() current,
  ) async {
    if (!hasSuggestions(doc)) return const [];
    final rows = await _request(
      doc,
      'complete',
      [TextSelection.collapsed(offset: offset)],
      current,
    );
    return [
      for (final row in rows)
        if (row
            case {
              'label': final String label,
              'textEdit': {'newText': final String template}
            })
          SuggestCandidate(
            label: label,
            insertText: template,
            source: 'Emmet',
            isSnippet: true,
            kind: _setting(doc, 'showSuggestionsAsSnippets') == true ? 15 : 1,
            detail: row['detail'] as String?,
            sortText: row['sortText'] as String?,
            filterText: row['filterText'] as String?,
            metadata: row,
          ),
    ];
  }

  Future<void> expand(OpenDoc doc, {bool fromTab = false}) async {
    if (!_eligible(doc) || doc.inputWindow.hasComposition) return;
    _workbench._flushInput(doc);
    final selections = doc.selectionSet;
    final version = doc.doc.version;
    final generation = _workbench._quickOpenWorkspaceGeneration;
    final uri = doc.uri;
    final language = _workbench._documentLanguage(doc);
    bool sameEditor() =>
        _workbench.mounted &&
        !_workbench._disposing &&
        !doc._shared.closed &&
        identical(_workbench._active, doc) &&
        _workbench._quickOpenWorkspaceGeneration == generation &&
        doc.doc.version == version &&
        doc.uri == uri &&
        _workbench._documentLanguage(doc) == language &&
        listEquals(doc.selectionSet, selections);

    bool current() => _enabled(doc) && sameEditor();

    Future<void> fallback() async {
      if (fromTab && sameEditor()) {
        await _workbench._applyIndentation(outdent: false, tabOperation: true);
      }
    }

    if (_workbench._workspaceTrust == null &&
        _workbench._initialWorkspaceTrust != null) {
      await _workbench._initialWorkspaceTrust;
    }
    if (!sameEditor()) return;
    if (!_enabled(doc)) {
      await fallback();
      return;
    }

    if (doc.columnSelection != null ||
        doc.crossWindowSelection != null ||
        fromTab && selections.any((selection) => !selection.isCollapsed)) {
      await fallback();
      return;
    }
    final rows = await _request(doc, 'expand', selections, current);
    if (!current()) return;
    final replacements = <_EmmetInsertion>[
      for (final row in rows)
        if (row
            case {
              'start': final int start,
              'end': final int end,
              'template': final String template
            })
          (
            range: TextSelection(baseOffset: start, extentOffset: end),
            template: template,
          ),
    ];
    if (replacements.isEmpty) {
      await fallback();
      return;
    }
    _workbench._dismissSuggestions();
    await _workbench._insertSnippetTemplateAtSelections(
      doc,
      replacements.first.template,
      language: language,
      isSourceCurrent: current,
      replacements: replacements,
    );
  }

  void close() {
    final previous = _session;
    _session = null;
    if (previous == null) return;
    previous.owner.close();
    final waiting = _stop(previous);
    stopping = waiting;
    unawaited(waiting.whenComplete(() {
      if (identical(stopping, waiting)) stopping = null;
    }));
  }

  Future<void> _stop(_EmmetSession session) async {
    Future<void> stop() async {
      try {
        await stopEmmetLanguageService(session.root);
      } on Exception catch (error) {
        debugPrint('Emmet shutdown: $error');
      }
    }

    await stop();
    try {
      await session.started;
    } on Exception {
      // Stopping a workspace can interrupt the native startup handshake.
    }
    await stop();
  }
}
