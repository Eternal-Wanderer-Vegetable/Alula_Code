part of 'workbench_page.dart';

class _InlineSession {
  _InlineSession(this.doc, this.position, this.provider)
      : version = doc.doc.version,
        uri = doc.uri;
  final OpenDoc doc;
  final _SuggestPosition position;
  final InlineSuggestionProvider provider;
  final int version;
  final String? uri;
  final cancellation = Completer<void>();
  Timer? timer;
  List<String> items = const [];
  int selected = 0;
  String? get current => items.isEmpty ? null : items[selected];

  int get indentation {
    final offset = position.value.selection.extentOffset;
    final before = position.value.text.substring(0, offset);
    if (before.substring(before.lastIndexOf('\n') + 1).trim().isNotEmpty) {
      return 0;
    }
    var columns = 0;
    for (final unit in current!.codeUnits) {
      if (unit == 32) {
        columns++;
      } else if (unit == 9) {
        columns += doc.tabSize - columns % doc.tabSize;
      } else {
        break;
      }
    }
    return columns;
  }
}

extension _InlineSuggestions on _WorkbenchPageState {
  bool get _listVisible =>
      _completionSnapshot?.rows.items.isNotEmpty == true &&
      _completionSnapshot!.isCurrent();

  bool _inlineAllowed(OpenDoc doc) =>
      mounted &&
      !_disposing &&
      identical(_active, doc) &&
      _editorFocusNodes[_focusKeyFor(_focused, doc)]?.hasFocus == true &&
      !_listVisible &&
      _definitionPeek == null &&
      _callHierarchy == null &&
      _diagnosticNavigation == null &&
      _tokenInspectorField == null &&
      _languageEditingSetting(doc, 'editor.inlineSuggest.enabled') == true;

  bool _isCurrentInline(_InlineSession session) =>
      identical(_inline, session) &&
      session.provider == widget.inlineSuggestionProvider &&
      _inlineAllowed(session.doc) &&
      session.version == session.doc.doc.version &&
      session.uri == session.doc.uri &&
      session.position == _suggestPosition(session.doc);

  void _cancelInline({bool repaint = true}) {
    final session = _inline;
    if (session == null) return;
    _inline = null;
    session.timer?.cancel();
    session.cancellation.complete();
    if (repaint && mounted && !_disposing) _refreshInline();
  }

  Map<String, Object?> _inlineContext() {
    final session = _inline;
    if (session != null && !_isCurrentInline(session)) {
      _cancelInline(repaint: false);
    }
    final visible = _inline?.current != null;
    final indent = visible ? _inline!.indentation : 0;
    return {
      'inlineSuggestionVisible': visible,
      'cursorBeforeGhostText': visible,
      'inlineSuggestionHasIndentation': indent > 0,
      'inlineSuggestionHasIndentationLessThanTabSize':
          !visible || indent < _inline!.doc.tabSize,
      'suggestWidgetVisible': _listVisible,
    };
  }

  InlineGhostText? _ghostFor(OpenDoc doc) {
    final session = _inline;
    if (session == null ||
        !identical(session.doc, doc) ||
        session.current == null ||
        !_isCurrentInline(session)) {
      return null;
    }
    return InlineGhostText(
        session.current!, session.position.caret, doc.tabSize);
  }

  void _cycleInline(int step) {
    final session = _inline;
    if (session == null ||
        session.current == null ||
        !_isCurrentInline(session)) {
      _cancelInline();
      return;
    }
    session.selected = (session.selected + step) % session.items.length;
    _refreshInline();
  }

  Future<void> _triggerInline({bool explicit = true}) async {
    final doc = _active;
    final provider = widget.inlineSuggestionProvider;
    if (provider == null || doc == null || _disposing) return;
    if (explicit) _flushInput(doc);
    _cancelInline();
    if (!_inlineAllowed(doc)) return;
    final position = _suggestPosition(doc);
    if (position == null) return;
    // Until replacement ranges are supported only paint at real line ends.
    final value = position.value;
    final local = value.selection.extentOffset;
    if (local == value.text.length
        ? position.caret != doc.inputWindow.totalUtf16Length
        : !(value.text.startsWith('\n', local) ||
            value.text.startsWith('\r\n', local))) {
      return;
    }
    final session = _inline = _InlineSession(doc, position, provider);
    if (explicit) {
      await _loadInline(session, true);
    } else {
      final delay =
          _languageEditingSetting(doc, 'editor.inlineSuggest.minShowDelay');
      session.timer = Timer(
          Duration(
              milliseconds: delay is num ? delay.toInt().clamp(80, 10000) : 80),
          () => _loadInline(session, false));
    }
  }

  Future<void> _loadInline(_InlineSession session, bool explicit) async {
    if (!_isCurrentInline(session)) return;
    try {
      final results = await Future.any<List<String>>([
        session.provider((
          uri: session.uri,
          version: session.version,
          offsetUtf16: session.position.caret,
          explicit: explicit,
          cancelled: session.cancellation.future
        )),
        session.cancellation.future.then((_) => const <String>[]),
      ]).timeout(const Duration(seconds: 5));
      if (!_isCurrentInline(session)) return;
      session.items = inlineCandidates(results);
    } catch (_) {
      // A failing or slow provider cannot block normal text input.
    } finally {
      if (identical(_inline, session)) {
        if (!_isCurrentInline(session) || session.items.isEmpty) {
          _cancelInline();
        } else {
          _refreshInline();
        }
      }
    }
  }
}
