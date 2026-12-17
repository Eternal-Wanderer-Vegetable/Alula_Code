part of 'workbench_page.dart';

typedef _HighlightQuery = ({
  OpenDoc view,
  _WorkspaceLanguageSession session,
  int workspace,
  String language,
  String uri,
  int version,
  TextSelection selection,
  int delay,
});

/// The three bundled providers return ranges for one document, including
/// when the editor also allows providers with multi-document support.
class _WorkbenchWordHighlights {
  _WorkbenchWordHighlights(this._workbench, this._repaint);

  final _WorkbenchPageState _workbench;
  final VoidCallback _repaint;
  Timer? _timer;
  int _generation = 0;
  _HighlightQuery? _requested;
  List<DocumentHighlight> _items = const [];
  BundledColorTheme? _theme;
  ColorThemeSettings? _settings;
  Map<String, int?> _palette = const {};

  _HighlightQuery? _query(OpenDoc? doc) {
    if (doc == null || doc._shared.closed) return null;
    final root = doc._shared.lspRoot;
    final uri = doc.uri;
    if (root == null ||
        uri == null ||
        !(root.html || root.stylesheet || root.markdown)) {
      return null;
    }
    final session = _workbench._languageSessions[root];
    final window = doc.inputWindow;
    final selection = doc.selection;
    if (session == null ||
        !session.ready ||
        !selection.isValid ||
        doc.additionalSelections.isNotEmpty ||
        doc.crossWindowSelection != null ||
        window.hasComposition ||
        window.pendingText != null ||
        window.version != doc.doc.version ||
        selection.start < window.startUtf16 ||
        selection.end > window.endUtf16) {
      return null;
    }
    if (!selection.isCollapsed) {
      final selected = window.text.substring(
        selection.start - window.startUtf16,
        selection.end - window.startUtf16,
      );
      if (selected.contains(RegExp(r'\s'))) return null;
    }
    Object? setting(String key) => _workbench._languageEditingSetting(doc, key);
    if (setting('editor.occurrencesHighlight') == 'off' ||
        (root.markdown &&
            setting('markdown.occurrencesHighlight.enabled') != true)) {
      return null;
    }
    final delay = setting('editor.occurrencesHighlightDelay');
    return (
      view: doc,
      session: session,
      workspace: _workbench._quickOpenWorkspaceGeneration,
      language: _workbench._documentLanguage(doc),
      uri: uri,
      version: window.version,
      selection: selection,
      delay: delay is int ? delay.clamp(0, 2000) : 0,
    );
  }

  void close() {
    _timer?.cancel();
    _timer = null;
    _generation++;
    _requested = null;
    _items = const [];
  }

  void refresh(OpenDoc? doc, {bool repaint = false}) {
    final request = _query(doc);
    if (_requested == request) return;
    if (repaint && _items.isNotEmpty) _repaint();
    close();
    if (request == null || doc == null) return;
    _requested = request;
    final generation = _generation;
    bool current() =>
        generation == _generation &&
        _workbench.mounted &&
        !_workbench._disposing &&
        identical(doc, _workbench._active) &&
        !doc._shared.closed &&
        doc.uri == request.uri &&
        doc.doc.version == request.version &&
        doc.selection == request.selection &&
        doc.inputWindow.pendingText == null &&
        _workbench._documentLanguage(doc) == request.language &&
        _workbench._quickOpenWorkspaceGeneration == request.workspace &&
        identical(
            _workbench._languageSessions[doc._shared.lspRoot], request.session);

    _timer = Timer(Duration(milliseconds: request.delay), () async {
      _timer = null;
      if (!current()) return;
      try {
        final result = await doc.doc.core.lsp.documentHighlights(
          doc.id,
          request.selection.start,
          isCurrent: current,
        );
        if (result == null ||
            result.version != request.version ||
            !current() ||
            result.items.isEmpty) {
          return;
        }
        _items = result.items;
        _repaint();
      } on AlulaException catch (error) {
        if (current()) debugPrint('Document highlights: $error');
      }
    });
  }

  List<EditorRangeDecoration> decorations(OpenDoc doc, WorkbenchColors colors) {
    final request = _requested;
    final window = doc.inputWindow;
    if (request == null ||
        _items.isEmpty ||
        !identical(doc._shared, request.view._shared) ||
        window.version != request.version ||
        window.pendingText != null) {
      return const [];
    }
    final theme = _workbench._syntaxThemeFor(colors.id);
    if (theme == null) return const [];
    final settings = _workbench._currentExplorerSettings;
    if (!identical(theme, _theme) ||
        !identical(settings.colorThemes, _settings)) {
      _theme = theme;
      _settings = settings.colorThemes;
      final rules = settings.configuration
          .forResource(null)
          .getValue(colorCustomizationsSettingKey);
      _palette = resolveWordHighlightColors(
        colors.id,
        theme.colors,
        rules is Map<String, Object?> ? rules : const {},
      );
    }
    Color? color(int kind, String suffix) {
      final prefix = switch (kind) {
        2 => 'wordHighlight',
        3 => 'wordHighlightStrong',
        _ => 'wordHighlightText',
      };
      final value = _palette['$prefix$suffix'];
      return value == null ? null : Color(value);
    }

    return [
      for (final item in _items)
        if (item.end > window.startUtf16 && item.start < window.endUtf16)
          EditorRangeDecoration(
            documentVersion: request.version,
            startUtf16: item.start,
            endUtf16: item.end,
            backgroundColor: color(item.kind, 'Background'),
            borderColor: color(item.kind, 'Border'),
          ),
    ];
  }
}
