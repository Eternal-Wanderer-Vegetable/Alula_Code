part of 'workbench_page.dart';

class _InlineSession {
  _InlineSession(this.doc, this.position, this.provider)
      : requestVersion = doc.doc.version,
        version = doc.doc.version,
        uri = doc.uri;
  final OpenDoc doc;
  _SuggestPosition position;
  final InlineSuggestionProvider provider;
  final int requestVersion;
  int version;
  int acceptedLength = 0;
  final String? uri;
  final cancellation = Completer<void>();
  Timer? timer;
  List<String> items = const [];
  int selected = 0;
  String? get current =>
      items.isEmpty ? null : items[selected].substring(acceptedLength);

  void advance(String prefix) {
    final selectedItem = items[selected];
    items = items
        .where((item) => item.startsWith(prefix) && item.length > prefix.length)
        .toList(growable: false);
    selected = items.indexOf(selectedItem);
    acceptedLength = prefix.length;
  }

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
      _snippetSessionFor(doc) == null &&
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
    final doc = _active;
    final enabled = widget.inlineSuggestionProvider != null;
    final support = enabled && doc != null
        ? _languageEditingSetting(doc, 'editor.accessibilitySupport')
        : null;
    return {
      'inlineSuggestionVisible': visible,
      'cursorBeforeGhostText': visible,
      if (enabled) ...{
        'editor.hasSelection': doc != null &&
            (!doc.selection.isCollapsed || doc.additionalSelections.isNotEmpty),
        'editorHoverFocused': _editorHoverFocus.hasFocus,
        'editorTabMovesFocus': doc != null &&
            _languageEditingSetting(doc, 'editor.tabFocusMode') == true,
        'accessibilityModeEnabled': support == 'on' ||
            support != 'off' &&
                WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
                    .accessibleNavigation,
      },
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

  void _acceptInline(InlineAcceptKind kind) {
    final session = _inline;
    if (session == null || session.current == null) return;
    final doc = session.doc;
    final field = doc.inputFieldKey.currentState;
    if (field == null || !_isCurrentInline(session)) {
      _cancelInline();
      return;
    }
    _flushInput(doc);
    if (!_isCurrentInline(session)) return;
    final candidate = session.items[session.selected];
    final text = session.current!;
    final length = inlineAcceptLength(
        text,
        kind,
        _languageEditingRules(doc).wordPattern?.expression ??
            defaultFindWordPattern);
    final inserted = text.substring(0, length);
    final start = session.position.caret;
    final end = start + length;
    final total = session.acceptedLength + length;
    final complete = total == candidate.length;
    final edit = CompletionEdit(
        (range: (start: start, end: start), text: inserted), const [], null);

    // The regular completion transaction synchronizes command context. Detach
    // this session while its old anchor and version are intentionally invalid.
    _inline = null;
    var applied = false;
    try {
      _applyCompletionTransaction(
          doc, field, session.version, edit, inserted, null, start, null);
      applied = true;
      final next = _suggestPosition(doc);
      if (!complete &&
          next != null &&
          next.caret == end &&
          _inlineAllowed(doc)) {
        session.advance(candidate.substring(0, total));
        session.position = next;
        session.version = doc.doc.version;
        _inline = session;
      }
    } finally {
      if (!applied || (!complete && !identical(_inline, session))) {
        session.cancellation.complete();
      }
      _refreshInline();
    }
    // Providers may reenter the editor. Publish the new state first, and only
    // report edits that were actually applied to the authoritative document.
    widget.onInlineSuggestionAccepted?.call((
      uri: session.uri,
      requestVersion: session.requestVersion,
      candidate: candidate,
      kind: complete ? InlineAcceptKind.full : kind,
      startUtf16: start,
      endUtf16: end,
      acceptedLength: total,
    ));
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
