part of 'workbench_page.dart';

/// One expansion chain per original cursor. A merged outer selection can
/// shrink back to the separate cursors that produced it.
class _SmartSelection {
  _SmartSelection(this.expected, this.current);

  final bool Function() current;
  List<TextSelection> expected;
  List<List<TextSelection>>? chains;
  late List<int> indices;
}

extension _SmartSelectionCommands on _WorkbenchPageState {
  Future<void> _moveSmartSelection({required bool forward}) async {
    final doc = _active;
    if (doc == null || doc.inputWindow.hasComposition) return;
    _flushInput(doc);
    final selections = doc.selectionSet;
    if (selections.isEmpty || selections.length > 256) return;
    var state = _smartSelection;
    if (state?.current() != true || state?.chains == null) {
      _smartSelection = null;
      if (!forward) return;
      final version = doc.doc.version;
      final uri = doc.uri;
      final language = _documentLanguage(doc);
      final workspace = _quickOpenWorkspaceGeneration;
      final root = doc._shared.lspRoot;
      final session = _languageSessions[root];
      final provider = root != null &&
          session?.ready == true &&
          (root.html || root.stylesheet || root.jsonLanguage || root.markdown);
      bool enabled(String key) => _languageEditingSetting(doc, key) != false;
      final subwords = enabled('editor.smartSelect.selectSubwords');
      final whitespace =
          enabled('editor.smartSelect.selectLeadingAndTrailingWhitespace');
      late final _SmartSelection request;
      request = _SmartSelection(
          selections,
          () =>
              mounted &&
              !_disposing &&
              identical(_active, doc) &&
              !doc._shared.closed &&
              doc.uri == uri &&
              doc.doc.version == version &&
              doc.inputWindow.pendingText == null &&
              !doc.inputWindow.hasComposition &&
              _quickOpenWorkspaceGeneration == workspace &&
              _documentLanguage(doc) == language &&
              identical(_languageSessions[doc._shared.lspRoot], session) &&
              listEquals(doc.selectionSet, request.expected) &&
              subwords == enabled('editor.smartSelect.selectSubwords') &&
              whitespace ==
                  enabled(
                      'editor.smartSelect.selectLeadingAndTrailingWhitespace'));
      _smartSelection = request;
      bool current() =>
          identical(_smartSelection, request) && request.current();
      SelectionRanges? ranges;
      if (provider) {
        try {
          ranges = await doc.doc.core.lsp.selectionRanges(doc.id,
              [for (final selection in selections) selection.extentOffset],
              isCurrent: current);
        } on AlulaException catch (error) {
          if (!current()) return;
          debugPrint('Selection ranges: $error');
        }
      }
      if (!current() || (ranges != null && ranges.version != version)) return;
      final items = ranges?.items;
      try {
        request.chains = [
          for (var i = 0; i < selections.length; i++)
            _selectionChain(
                doc,
                selections[i],
                items != null && items.length == selections.length
                    ? items[i]
                    : null,
                subwords: subwords,
                whitespace: whitespace),
        ];
      } on AlulaException {
        _smartSelection = null;
        return;
      }
      request.indices = List.filled(selections.length, 0);
      state = request;
    }
    final chains = state!.chains!;
    final next = <TextSelection>[];
    for (var i = 0; i < chains.length; i++) {
      final index = (state.indices[i] + (forward ? 1 : -1))
          .clamp(0, chains[i].length - 1);
      state.indices[i] = index;
      next.add(chains[i][index]);
    }
    final normalized = normalizeSelectionSet(next);
    if (listEquals(normalized, selections)) return;
    _smartSelection = null;
    if (normalized.length == 1 &&
        normalized.first.end - normalized.first.start >
            doc.inputWindow.maxWindowUtf16) {
      _setCrossWindowLineSelection(doc, normalized.first);
    } else {
      _setDocSelections(doc, normalized);
    }
    state.expected = normalized;
    _smartSelection = state;
  }

  List<TextSelection> _selectionChain(
    OpenDoc doc,
    TextSelection initial,
    List<({int start, int end})>? provider, {
    required bool subwords,
    required bool whitespace,
  }) {
    final caret = initial.extentOffset;
    final total = doc.inputWindow.totalUtf16Length;
    final candidates = <TextSelection>[];
    void add(int start, int end) {
      if (start >= 0 &&
          start <= caret &&
          end >= caret &&
          end <= total &&
          start < end) {
        candidates.add(TextSelection(baseOffset: start, extentOffset: end));
      }
    }

    final rules = _languageEditingRules(doc);
    if (provider != null) {
      for (final range in provider) {
        add(range.start, range.end);
      }
    } else if (rules.brackets.isNotEmpty) {
      final pair = doc.doc.inspectEditing(
        rules: rules.inspectionRules(matchBrackets: true),
        bracketOffset: caret,
      )?['matchingBrackets'];
      if (pair is Map<String, Object?>) {
        final open = (pair['open'] as List).cast<int>();
        final close = (pair['close'] as List).cast<int>();
        add(open.last, close.first);
        add(open.first, close.last);
      }
    }
    final word = configuredDocumentWord(doc.doc, rules, caret);
    if (word != null) {
      add(word.start, word.end);
      if (subwords) {
        final text = _readDocumentRange(doc, word.start, word.end);
        var start = word.start;
        for (final match in RegExp(r'[_-]|[a-z][A-Z]').allMatches(text)) {
          final end = word.start + match.end - 1;
          add(start, end);
          start = match.end - match.start == 1 ? end + 1 : end;
        }
        add(start, word.end);
      }
    } else {
      final line = doc.doc.lineBoundary(caret);
      if (line.endUtf16 - line.startUtf16 <= maxFindWordContextUtf16 &&
          _readDocumentRange(doc, line.startUtf16, line.endUtf16)
              .trim()
              .isEmpty) {
        add(line.startUtf16, line.endUtf16);
      }
    }
    add(0, total);
    candidates.sort((a, b) => a.start == b.start
        ? a.end.compareTo(b.end)
        : b.start.compareTo(a.start));

    final chain = [initial];
    bool inside(TextSelection child, TextSelection parent) =>
        child.start >= parent.start &&
        child.end <= parent.end &&
        (child.start != parent.start || child.end != parent.end);
    void append(TextSelection range) {
      if (inside(chain.last, range)) chain.add(range);
    }

    TextSelection? previous;
    for (final range in candidates) {
      final prev = previous;
      if (prev != null && !inside(prev, range)) continue;
      if (whitespace && prev != null) {
        final first = doc.doc.lineBoundary(prev.start);
        final last = doc.doc.lineBoundary(prev.end);
        if (range.start < first.startUtf16 || range.end > last.endUtf16) {
          final full = TextSelection(
              baseOffset: first.startUtf16, extentOffset: last.endUtf16);
          if (first.endUtf16 - first.startUtf16 <= maxFindWordContextUtf16 &&
              last.endUtf16 - last.startUtf16 <= maxFindWordContextUtf16) {
            final left =
                _readDocumentRange(doc, first.startUtf16, first.endUtf16);
            final right =
                _readDocumentRange(doc, last.startUtf16, last.endUtf16);
            final trimmed = TextSelection(
                baseOffset: first.endUtf16 - left.trimLeft().length,
                extentOffset: last.startUtf16 + right.trimRight().length);
            if (inside(prev, trimmed) && inside(trimmed, range)) {
              append(trimmed);
            }
          }
          if (inside(full, range)) append(full);
        }
      }
      append(range);
      previous = range;
    }
    return chain;
  }
}
