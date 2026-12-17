part of 'workbench_page.dart';

class _InlineChoice {
  const _InlineChoice(this.text,
      {this.edit, this.parts = const [], this.snippet});
  final String text;
  final InlineEdit? edit;
  final List<InlineInsertion> parts;
  final SnippetExpansion? snippet;
}

class _InlineSession {
  _InlineSession(
      this.doc, this.position, this.provider, this.edits, this.emmet, this.mode)
      : requestVersion = doc.doc.version,
        version = doc.doc.version,
        uri = doc.uri;
  final OpenDoc doc;
  _SuggestPosition position;
  final InlineSuggestionProvider? provider;
  final InlineEditProvider? edits;
  final bool emmet;
  final String mode;
  final int requestVersion;
  int version;
  int acceptedLength = 0;
  final String? uri;
  final cancellation = Completer<void>();
  Timer? timer;
  Timer? hoverTimer;
  bool hovered = false;
  int menuIndex = -1;
  List<_InlineChoice> items = const [];
  _InlineChoice? get choice => items.isEmpty ? null : items[selected];
  int selected = 0;
  String? get current =>
      items.isEmpty ? null : items[selected].text.substring(acceptedLength);

  void advance(String prefix) {
    final selectedItem = items[selected];
    items = items
        .where((item) =>
            item.edit == null &&
            item.text.startsWith(prefix) &&
            item.text.length > prefix.length)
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

  bool _hasInlineProvider(OpenDoc doc) =>
      widget.inlineSuggestionProvider != null ||
      widget.inlineEditProvider != null ||
      _emmet.hasInlineSuggestions(doc);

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
      session.edits == widget.inlineEditProvider &&
      session.emmet == _emmet.hasInlineSuggestions(session.doc) &&
      session.mode == widget.inlineSuggestMode &&
      _inlineAllowed(session.doc) &&
      session.version == session.doc.doc.version &&
      session.uri == session.doc.uri &&
      session.position == _suggestPosition(session.doc);

  void _cancelInline({bool repaint = true}) {
    final session = _inline;
    if (session == null) return;
    _inline = null;
    session.timer?.cancel();
    session.hoverTimer?.cancel();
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
    final enabled = doc != null && _hasInlineProvider(doc);
    final support = enabled
        ? _languageEditingSetting(doc, 'editor.accessibilitySupport')
        : null;
    return {
      'inlineSuggestionVisible': visible,
      'cursorBeforeGhostText':
          visible && _inline!.choice?.edit?.isInlineEdit != true,
      'inlineEditVisible':
          visible && _inline!.choice?.edit?.isInlineEdit == true,
      'inlineToolbarAvailable':
          visible && _toolbarSetting(_inline!.doc) != 'never',
      if (enabled) ...{
        'editor.hasSelection':
            (!doc.selection.isCollapsed || doc.additionalSelections.isNotEmpty),
        'editorHoverFocused': _editorHoverFocus.hasFocus,
        'editorTabMovesFocus':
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

  String _toolbarSetting(OpenDoc doc) =>
      _languageEditingSetting(doc, 'editor.inlineSuggest.showToolbar')
          as String? ??
      'onHover';

  Future<void> _toggleInlineToolbar() async {
    const key = 'editor.inlineSuggest.showToolbar';
    final doc = _active;
    final configured = _currentExplorerSettings.configuration
        .forResource(doc?.uri)
        .inspect(key);
    final current = doc == null ? configured.value : _toolbarSetting(doc);
    try {
      await _updateSettingsJson(SettingsJsonWrite(
        configured.source == ConfigurationLayer.workspace
            ? SettingsJsonScope.workspace
            : SettingsJsonScope.user,
        JsoncPropertyEdit.set(
            [key], current == 'always' ? 'onHover' : 'always'),
      ));
    } on FormatException {
      // The settings editor already reports the invalid JSON or policy.
    } on Exception catch (error) {
      _notifyOperationFailure(
          message: '无法修改内联建议工具栏设置：$error',
          source: '首选项',
          sourceId: 'alula.settings');
    }
  }

  void _jumpInline() {
    final session = _inline;
    if (session == null || !_isCurrentInline(session)) return;
    final edit = session.choice?.edit;
    final doc = session.doc;
    final field = doc.inputFieldKey.currentState;
    if (edit == null || !edit.isInlineEdit || field == null) return;
    _inline = null;
    try {
      field.setSelection(TextSelection.collapsed(
          offset: edit.startUtf16 - doc.inputWindow.startUtf16));
      // Acknowledge the selection delta before reattaching its new anchor.
      _flushInput(doc);
      final next = _suggestPosition(doc);
      if (next != null &&
          next.caret == edit.startUtf16 &&
          edit.startUtf16 >= doc.inputWindow.startUtf16 &&
          edit.endUtf16 <=
              doc.inputWindow.startUtf16 + next.value.text.length &&
          session.version == doc.doc.version &&
          _inlineAllowed(doc)) {
        session.position = next;
        _inline = session;
      }
    } finally {
      if (!identical(_inline, session)) session.cancellation.complete();
      _refreshInline();
    }
  }

  List<(String, String, IconData)> _inlineActions(_InlineSession session) => [
        ('commit', '接受内联建议', Icons.done),
        if (session.choice?.edit?.isInlineEdit == true)
          ('jump', '跳转到内联编辑', Icons.my_location)
        else ...[
          ('acceptNextWord', '接受下一个词', Icons.arrow_forward),
          ('acceptNextLine', '接受下一行', Icons.keyboard_return),
        ],
        if (session.items.length > 1) ...[
          ('showPrevious', '上一条建议', Icons.chevron_left),
          ('showNext', '下一条建议', Icons.chevron_right),
        ],
        ('toggleAlwaysShowToolbar', '始终显示工具栏', Icons.push_pin_outlined),
        ('hide', '关闭内联建议', Icons.close),
      ];

  void _showInlineToolbar() {
    final session = _inline;
    if (session == null ||
        session.current == null ||
        !_isCurrentInline(session) ||
        _toolbarSetting(session.doc) == 'never') {
      return;
    }
    session.menuIndex = 0;
    _refreshInline();
  }

  // The editor retains focus while arrows and Enter operate the menu.
  bool _inlineToolbarKey(LogicalKeyboardKey key, bool shift) {
    final session = _inline;
    if (session == null ||
        session.menuIndex < 0 ||
        !_isCurrentInline(session)) {
      return false;
    }
    final actions = _inlineActions(session);
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      _invokeInlineAction(
          session, actions[session.menuIndex % actions.length].$1);
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      session.menuIndex = -1;
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.tab && !shift) {
      session.menuIndex = (session.menuIndex + 1) % actions.length;
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.tab && shift) {
      session.menuIndex = (session.menuIndex - 1) % actions.length;
    } else {
      return false;
    }
    _refreshInline();
    return true;
  }

  void _invokeInlineAction(_InlineSession session, String id) {
    if (!_isCurrentInline(session)) return;
    session.menuIndex = -1;
    _refreshInline();
    _runCommand('editor.action.inlineSuggest.$id');
  }

  void _hoverInline(_InlineSession session, bool entered) {
    if (!identical(session, _inline) || !mounted || _disposing) return;
    session.hoverTimer?.cancel();
    if (!entered) {
      session.hoverTimer = Timer(const Duration(milliseconds: 180), () {
        if (!identical(session, _inline) || !mounted || _disposing) return;
        session.hovered = false;
        _refreshInline();
      });
    } else if (!session.hovered) {
      session.hovered = true;
      _refreshInline();
    }
  }

  Widget? _inlineToolbar(_InlineSession session) {
    final setting = _toolbarSetting(session.doc);
    if (setting == 'never' ||
        setting != 'always' && !session.hovered && session.menuIndex < 0) {
      return null;
    }
    final entries = _inlineActions(session);
    return MouseRegion(
      onEnter: (_) => _hoverInline(session, true),
      onExit: (_) => _hoverInline(session, false),
      child: ExcludeFocus(
        child: Material(
          key: const ValueKey('inline-toolbar'),
          elevation: 4,
          borderRadius: BorderRadius.circular(5),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, (id, title, icon)) in entries.indexed)
                    Semantics(
                      selected: session.menuIndex == i,
                      liveRegion: session.menuIndex == i,
                      child: IconButton(
                        key: ValueKey('inline-action-$id'),
                        tooltip: title,
                        constraints: const BoxConstraints.tightFor(
                            width: 32, height: 32),
                        padding: EdgeInsets.zero,
                        iconSize: 18,
                        style: session.menuIndex == i
                            ? IconButton.styleFrom(
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .primaryContainer)
                            : null,
                        icon: Icon(id == 'toggleAlwaysShowToolbar' &&
                                setting == 'always'
                            ? Icons.push_pin
                            : icon),
                        onPressed: () => _invokeInlineAction(session, id),
                      ),
                    ),
                  if (session.menuIndex >= 0)
                    Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                            entries[session.menuIndex % entries.length].$2)),
                ],
              )),
        ),
      ),
    );
  }

  Widget? _ghostFor(OpenDoc doc) {
    final session = _inline;
    if (session == null ||
        !identical(session.doc, doc) ||
        session.current == null ||
        !_isCurrentInline(session)) {
      return null;
    }
    final item = session.choice!;
    final value = session.position.value;
    final start = doc.inputWindow.startUtf16;
    final toolbar = _inlineToolbar(session);
    final hover = _toolbarSetting(doc) == 'onHover';
    if (item.edit case final edit? when edit.isInlineEdit) {
      return MouseRegion(
          onEnter: hover ? (_) => _hoverInline(session, true) : null,
          onExit: hover ? (_) => _hoverInline(session, false) : null,
          child: Material(
            key: const ValueKey('inline-edit-preview'),
            elevation: 4,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460, maxHeight: 220),
              child: SingleChildScrollView(
                  child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (toolbar != null) toolbar,
                      if (item.snippet != null) const Text('Emmet'),
                      Text(
                          value.text.substring(
                              edit.startUtf16 - start, edit.endUtf16 - start),
                          style: const TextStyle(
                              decoration: TextDecoration.lineThrough)),
                      Text(item.text, key: const ValueKey('inline-edit-text')),
                    ]),
              )),
            ),
          ));
    }
    final parts = item.parts.isNotEmpty
        ? item.parts
        : [(offsetUtf16: session.position.caret, text: session.current!)];
    final first = parts.first.offsetUtf16;
    var cursor = first - start;
    final newline = value.text.indexOf('\n', cursor);
    final end = newline == -1 ? value.text.length : newline;
    final runs = <InlinePreviewRun>[];
    if (cursor < end) {
      for (final part in parts) {
        final at = part.offsetUtf16 - start;
        if (at > cursor) {
          runs.add((text: value.text.substring(cursor, at), inserted: false));
        }
        runs.add((text: part.text, inserted: true));
        cursor = at;
      }
      if (end > cursor) {
        runs.add((text: value.text.substring(cursor, end), inserted: false));
      }
    }
    return InlineGhostText(parts.map((p) => p.text).join(), first, doc.tabSize,
        toolbar: toolbar,
        hover: hover ? (entered) => _hoverInline(session, entered) : null,
        runs: runs);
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
    final item = session.choice!;
    session.hoverTimer?.cancel();
    session.hovered = false;
    session.menuIndex = -1;
    final candidate = item.text;
    final text = session.current!;
    if (item.edit case final change?) {
      if (kind != InlineAcceptKind.full && item.parts.isNotEmpty) {
        final first = item.parts.first;
        final length = inlineAcceptLength(
            first.text,
            kind,
            _languageEditingRules(doc).wordPattern?.expression ??
                defaultFindWordPattern);
        if (length < first.text.length || item.parts.length > 1) {
          _acceptInlinePart(session, field, item, change, length, kind);
          return;
        }
      }
      final edit = CompletionEdit((
        range: (start: change.startUtf16, end: change.endUtf16),
        text: candidate
      ), const [], null);
      _inline = null;
      try {
        _applyCompletionTransaction(doc, field, session.version, edit,
            candidate, item.snippet, session.position.caret, null);
      } finally {
        session.cancellation.complete();
        _refreshInline();
      }
      widget.onInlineSuggestionAccepted?.call((
        uri: session.uri,
        requestVersion: session.requestVersion,
        candidate: candidate,
        kind: InlineAcceptKind.full,
        startUtf16: change.startUtf16,
        endUtf16: change.startUtf16 + candidate.length,
        acceptedLength: candidate.length,
        partial: null,
      ));
      return;
    }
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
      partial: complete
          ? null
          : inlinePartialAcceptance(
              total - length, inserted, text.length, kind),
    ));
  }

  // A multi-part suggestion accepts only the first ghost part. Preserve the
  // source between parts and move the remaining offsets with the insertion.
  void _acceptInlinePart(
      _InlineSession session,
      RustTextInputFieldState field,
      _InlineChoice item,
      InlineEdit change,
      int length,
      InlineAcceptKind kind) {
    final first = item.parts.first;
    final inserted = first.text.substring(0, length);
    final start = first.offsetUtf16;
    final end = start + length;
    final doc = session.doc;
    final remaining = [
      if (length < first.text.length)
        (offsetUtf16: end, text: first.text.substring(length)),
      for (final part in item.parts.skip(1))
        (offsetUtf16: part.offsetUtf16 + length, text: part.text),
    ];
    _inline = null;
    try {
      _applyCompletionTransaction(
          doc,
          field,
          session.version,
          CompletionEdit((range: (start: start, end: start), text: inserted),
              const [], null),
          inserted,
          null,
          session.position.caret,
          null);
      final next = _suggestPosition(doc);
      if (next != null &&
          next.caret == end &&
          _inlineAllowed(doc) &&
          change.startUtf16 >= doc.inputWindow.startUtf16 &&
          change.endUtf16 + length <=
              doc.inputWindow.startUtf16 + next.value.text.length) {
        session.items = [
          _InlineChoice(item.text,
              edit: InlineEdit(
                  change.startUtf16, change.endUtf16 + length, item.text),
              parts: remaining)
        ];
        session.selected = 0;
        session.position = next;
        session.version = doc.doc.version;
        _inline = session;
      }
    } finally {
      if (!identical(_inline, session)) session.cancellation.complete();
      _refreshInline();
    }
    widget.onInlineSuggestionAccepted?.call((
      uri: session.uri,
      requestVersion: session.requestVersion,
      candidate: item.text,
      kind: kind,
      startUtf16: start,
      endUtf16: end,
      acceptedLength: end - change.startUtf16,
      partial: inlinePartialAcceptance(
          start - change.startUtf16, inserted, first.text.length, kind),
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
    session.menuIndex = -1;
    session.selected = (session.selected + step) % session.items.length;
    _refreshInline();
  }

  Future<void> _triggerInline({bool explicit = true}) async {
    final doc = _active;
    if (doc == null || _disposing || !_hasInlineProvider(doc)) return;
    if (explicit) _flushInput(doc);
    _cancelInline();
    if (!_inlineAllowed(doc)) return;
    final position = _suggestPosition(doc);
    if (position == null) return;
    final session = _inline = _InlineSession(
        doc,
        position,
        widget.inlineSuggestionProvider,
        widget.inlineEditProvider,
        _emmet.hasInlineSuggestions(doc),
        widget.inlineSuggestMode);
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

  Future<List<_InlineChoice>> _inlineChoices(
      _InlineSession session, InlineSuggestionRequest request) async {
    final result = <_InlineChoice>[];
    final doc = session.doc;
    bool current() => _isCurrentInline(session);
    final caret = session.position.caret;
    final value = session.position.value;
    final local = value.selection.extentOffset;
    final window = caret - local;
    if (session.emmet) {
      final emmet = await _emmet.inlineSuggestion(doc, caret, current);
      if (!current()) return const [];
      if (emmet != null) result.add(emmet);
    }
    if (session.edits case final provide?) {
      final edits = await provide(request);
      if (!current()) return const [];
      for (final edit in edits.take(32)) {
        final from = edit.startUtf16 - window;
        final to = edit.endUtf16 - window;
        bool boundary(int pos) =>
            pos >= 0 &&
            pos <= value.text.length &&
            (pos == value.text.length ||
                (value.text.codeUnitAt(pos) & 0xfc00) != 0xdc00);
        final normalized = inlineCandidates([edit.text]);
        if (!boundary(from) ||
            !boundary(to) ||
            to < from ||
            to - from > 4096 ||
            !edit.isInlineEdit && (from > local || to < local) ||
            normalized.isEmpty) {
          continue;
        }
        final text = normalized.single;
        final proposal = InlineEdit(edit.startUtf16, edit.endUtf16, text,
            isInlineEdit: edit.isInlineEdit);
        final source = value.text.substring(from, to);
        if (text == source) continue;
        if (edit.isInlineEdit) {
          result.add(_InlineChoice(text, edit: proposal));
        } else {
          final parts = inlineInsertions(source, proposal, caret, session.mode);
          if (parts == null) continue;
          result.add(from == to
              ? _InlineChoice(text)
              : _InlineChoice(text, edit: proposal, parts: parts));
        }
        if (result.length == 16) break;
      }
    }
    // Preserve the line-end contract of existing string-only providers.
    if (session.provider case final provider?
        when result.length < 16 &&
            (local == value.text.length
                ? caret == doc.inputWindow.totalUtf16Length
                : value.text.startsWith('\n', local) ||
                    value.text.startsWith('\r\n', local))) {
      final strings = await provider(request);
      result.addAll(inlineCandidates(strings)
          .take(16 - result.length)
          .map(_InlineChoice.new));
    }
    return result;
  }

  Future<void> _loadInline(_InlineSession session, bool explicit) async {
    if (!_isCurrentInline(session)) return;
    try {
      final request = (
        uri: session.uri,
        version: session.version,
        offsetUtf16: session.position.caret,
        explicit: explicit,
        cancelled: session.cancellation.future,
      );
      final results = await Future.any<List<_InlineChoice>>([
        _inlineChoices(session, request),
        session.cancellation.future.then((_) => const <_InlineChoice>[]),
      ]).timeout(const Duration(seconds: 5));
      if (!_isCurrentInline(session)) return;
      session.items = results;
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
