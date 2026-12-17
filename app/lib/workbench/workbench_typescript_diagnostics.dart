part of 'workbench_page.dart';

typedef _DiagnosticBatch = ({int id, Map<String, Object?> input});

final class _TypeScriptDiagnostics {
  _TypeScriptDiagnostics(this._typescript);

  final _WorkbenchTypeScript _typescript;
  final _signatures = <String, String>{};
  final _timers = <String, Timer>{};
  final _pending = <String, _DiagnosticBatch>{};
  final _running = <String>{};
  bool _refreshQueued = false;

  _WorkbenchPageState get _workbench => _typescript._workbench;

  Iterable<int> get ownerDocumentIds sync* {
    if (!_typescript._available) return;
    final roots = <String>{};
    for (final entry in _typescript._attached.entries) {
      if (roots.add(entry.value.root)) yield entry.key;
    }
  }

  AlulaDoc? get requestDocument {
    if (!_typescript._available || _typescript._attached.isEmpty) return null;
    return _workbench._allDocs
        .where((doc) => _typescript._attached.containsKey(doc.id))
        .firstOrNull
        ?.doc;
  }

  void reconcile() {
    for (final root
        in _typescript._attached.values.map((entry) => entry.root).toSet()) {
      schedule(root);
    }
  }

  void schedule(String root, {bool force = false}) {
    final bridge = _typescript._bridge;
    if (bridge == null || !_typescript._available) return;
    // Resource undo may detach a file from its tab before the server has
    // reconciled its old binding. Never schedule it against the old path.
    final documents = _workbench._allDocs
        .where((doc) =>
            _typescript._attached[doc.id]?.root == root &&
            _typescript._attached[doc.id]?.file == doc.path)
        .take(128)
        .toList();
    if (documents.isEmpty) return;

    final configuration = _workbench._currentExplorerSettings.configuration;
    final settings = configuration.forResource(Uri.file(root).toString());
    final openDocuments = {
      for (final doc in documents)
        doc.id.toString(): _validation(
          configuration.forResource(Uri.file(doc.path!).toString()),
          _typescript._attached[doc.id]!.language,
        ),
    };
    final options = <String, Object?>{
      'project': _setting(
          settings,
          'js/ts.tsserver.experimental.enableProjectDiagnostics',
          'typescript.tsserver.experimental.enableProjectDiagnostics',
          defaultValue: false),
      'styleWarnings': _setting(settings, 'js/ts.reportStyleChecksAsWarnings',
          'typescript.reportStyleChecksAsWarnings'),
      'openDocuments': openDocuments,
      'languages': {
        for (final language in const [
          'javascript',
          'javascriptreact',
          'typescript',
          'typescriptreact',
        ])
          language: _validation(settings, language),
      },
    };
    final signature = jsonEncode([
      options,
      _typescript._projectOptions[root],
      for (final doc in documents) [doc.id, doc.doc.version],
    ]);
    if (!force && _signatures[root] == signature) return;

    final id = documents.first.id;
    try {
      final ticket = bridge.diagnosticTicket(id, clear: true);
      _signatures[root] = signature;
      _queueProblemsRefresh();
      _timers.remove(root)?.cancel();
      _pending[root] = (
        id: id,
        input: {
          ...options,
          'generation': ticket.generation,
          'epoch': ticket.epoch,
        },
      );
      _timers[root] = Timer(const Duration(milliseconds: 150), () {
        _timers.remove(root);
        unawaited(_publish(root));
      });
    } on AlulaException catch (error) {
      debugPrint('TypeScript diagnostic ticket: $error');
    }
  }

  static Map<String, bool> _validation(
    ConfigurationLayers settings,
    String language,
  ) {
    final legacy =
        language.startsWith('javascript') ? 'javascript' : 'typescript';
    return {
      'enabled': _setting(
          settings, 'js/ts.validate.enabled', '$legacy.validate.enable',
          language: language),
      'suggestions': _setting(settings, 'js/ts.suggestionActions.enabled',
          '$legacy.suggestionActions.enabled',
          language: language),
    };
  }

  static bool _setting(
    ConfigurationLayers settings,
    String key,
    String legacyKey, {
    String? language,
    bool defaultValue = true,
  }) {
    final current = settings.inspect(key, languageId: language);
    final value =
        current.source == null || current.source == ConfigurationLayer.defaults
            ? settings.getValue(legacyKey)
            : current.value;
    return value is bool ? value : defaultValue;
  }

  Future<void> _publish(String root) async {
    if (_timers.containsKey(root) || _running.contains(root)) return;
    final batch = _pending.remove(root);
    if (batch == null || !_typescript._available) return;
    _running.add(root);
    try {
      if (await collectTypeScriptDiagnostics(batch.id, batch.input)) {
        _queueProblemsRefresh();
      }
    } on AlulaException catch (error) {
      debugPrint('TypeScript diagnostics: $error');
    } finally {
      _running.remove(root);
      if (_pending.containsKey(root)) unawaited(_publish(root));
    }
  }

  void forget(String root) {
    _signatures.remove(root);
    _timers.remove(root)?.cancel();
    _pending.remove(root);
    _queueProblemsRefresh();
  }

  void close() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _signatures.clear();
    _timers.clear();
    _pending.clear();
    _queueProblemsRefresh();
  }

  void _queueProblemsRefresh() {
    if (_refreshQueued) return;
    _refreshQueued = true;
    scheduleMicrotask(() {
      _refreshQueued = false;
      if (!_workbench._closingWorkbenchWindow) {
        _workbench._refreshPublishedProblems();
      }
    });
  }
}
