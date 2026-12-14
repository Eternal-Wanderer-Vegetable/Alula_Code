part of 'workbench_page.dart';

typedef _HtmlNameRange = ({int start, int end});
typedef _HtmlRangeRequest = ({
  OpenDoc view,
  String uri,
  int version,
  int caret
});

class _HtmlLinkedPair {
  const _HtmlLinkedPair(
      this.view, this.uri, this.version, this.ranges, this.forced);

  final OpenDoc view;
  final String uri;
  final int version;
  final List<_HtmlNameRange> ranges;
  final bool forced;

  bool contains(TextSelection selection) => ranges.any(
      (range) => selection.start >= range.start && selection.end <= range.end);
}

class _HtmlMirrorEdit {
  const _HtmlMirrorEdit(this.pair, this.reference, this.peer, this.name);

  final _HtmlLinkedPair pair;
  final _HtmlNameRange reference;
  final _HtmlNameRange peer;
  final String name;

  List<_HtmlNameRange> get rangesAfter {
    final first = pair.ranges.first;
    final second = pair.ranges.last;
    final secondStart = second.start + name.length - (first.end - first.start);
    return [
      (start: first.start, end: first.start + name.length),
      (start: secondStart, end: secondStart + name.length),
    ];
  }
}

class _WorkbenchHtmlEditing {
  _WorkbenchHtmlEditing(this._workbench);
  final _WorkbenchPageState _workbench;
  _HtmlLinkedPair? _pair;
  _HtmlRangeRequest? _requested;
  _HtmlMirrorEdit? _pending;
  Timer? _rangeTimer;
  Timer? _closeTimer;
  int _serial = 0;

  bool _html(OpenDoc doc) =>
      doc._shared.lspRoot?.html == true &&
      !doc._shared.closed &&
      !doc.doc.readOnly;
  bool _enabled(OpenDoc doc) =>
      _workbench._languageEditingSetting(doc, 'editor.linkedEditing') == true ||
      _workbench._languageEditingSetting(doc, 'editor.renameOnType') == true;
  bool _autoClose(OpenDoc doc) =>
      _workbench._languageEditingSetting(doc, 'html.autoClosingTags') != false;
  bool _isCurrent(OpenDoc doc) =>
      _workbench.mounted &&
      !_workbench._disposing &&
      identical(_workbench._active, doc) &&
      _html(doc);

  _HtmlLinkedPair? _pairFor(OpenDoc doc) {
    final pair = _pair;
    if (pair == null ||
        !identical(pair.view, doc) ||
        !_isCurrent(doc) ||
        doc.uri != pair.uri ||
        doc.doc.version != pair.version ||
        !_enabled(doc) && !pair.forced ||
        doc.additionalSelections.isNotEmpty ||
        doc.inputWindow.hasComposition ||
        !pair.contains(doc.selection)) {
      return null;
    }
    return pair;
  }

  List<EditorRangeDecoration> decorations(OpenDoc doc, Color? color) {
    final pair = _pairFor(doc);
    if (pair == null || color == null) return const [];
    return [
      for (final range in pair.ranges)
        if (range.start < range.end)
          EditorRangeDecoration(
            documentVersion: pair.version,
            startUtf16: range.start,
            endUtf16: range.end,
            backgroundColor: color,
          ),
    ];
  }

  void refresh(OpenDoc? doc, {bool force = false}) {
    if (doc == null ||
        !_isCurrent(doc) ||
        doc.additionalSelections.isNotEmpty ||
        doc.inputWindow.hasComposition) {
      _clearRanges();
      return;
    }
    if (!force && _pairFor(doc) != null) return;
    if (!force && !_enabled(doc)) {
      _clearRanges();
      return;
    }
    final uri = doc.uri;
    if (uri == null || !doc.selection.isValid) return;
    final request = (
      view: doc,
      uri: uri,
      version: doc.doc.version,
      caret: doc.selection.extentOffset
    );
    if (!force && _requested == request) return;
    _clearRanges();
    _requested = request;
    final serial = _serial;

    bool current() =>
        _isCurrent(doc) &&
        serial == _serial &&
        doc.uri == uri &&
        doc.doc.version == request.version &&
        doc.selection.extentOffset == request.caret &&
        doc.additionalSelections.isEmpty &&
        !doc.inputWindow.hasComposition &&
        (force || _enabled(doc));

    _rangeTimer = Timer(Duration(milliseconds: force ? 0 : 45), () async {
      _rangeTimer = null;
      if (!current()) return;
      try {
        final result = await readHtmlEditing(
          doc.id,
          request.version,
          request.caret,
          HtmlEditingOperation.linkedRanges,
        );
        if (!current() || result is! Map || result['ranges'] is! List) return;
        final ranges = <_HtmlNameRange>[
          for (final range in result['ranges'] as List)
            if (range case [final int start, final int end])
              (start: start, end: end),
        ];
        if (ranges.length != 2) return;
        final pair = _HtmlLinkedPair(doc, uri, request.version, ranges, force);
        if (!pair.contains(doc.selection)) return;
        _pair = pair;
        _workbench._scheduleSelectionRefresh(doc);
      } on AlulaException catch (error) {
        if (current()) debugPrint('HTML linked editing: $error');
      }
    });
  }

  bool dismiss(OpenDoc doc) {
    if (_pairFor(doc) == null) return false;
    _clearRanges();
    _requested = (
      view: doc,
      uri: doc.uri!,
      version: doc.doc.version,
      caret: doc.selection.extentOffset
    );
    return true;
  }

  void _clearRanges() {
    _rangeTimer?.cancel();
    _rangeTimer = null;
    _requested = null;
    _pair = null;
    _pending = null;
    _serial++;
  }

  void close() {
    _closeTimer?.cancel();
    _closeTimer = null;
    _clearRanges();
  }

  _HtmlMirrorEdit? plan(
    OpenDoc doc,
    int start,
    int end,
    String replacement,
  ) {
    final pair = _pairFor(doc);
    if (pair == null ||
        doc.undoRedoBusy ||
        _workbench._snippetSessionFor(doc) != null) {
      return null;
    }
    final primary = pair.ranges.indexWhere((range) =>
        doc.selection.start >= range.start &&
        doc.selection.end <= range.end &&
        start >= range.start &&
        end <= range.end);
    if (primary < 0) return null;
    final name = pair.ranges[primary];
    final text = _workbench._readDocumentRange(doc, name.start, name.end);
    final changed =
        text.replaceRange(start - name.start, end - name.start, replacement);
    if (changed.length > 256 ||
        changed.contains('\n') ||
        changed.contains('\r')) {
      return null;
    }
    final pattern =
        _workbench._languageEditingRules(doc).wordPattern?.expression;
    if (pattern != null &&
        changed.isNotEmpty &&
        pattern.matchAsPrefix(changed)?.end != changed.length) {
      return null;
    }
    return _HtmlMirrorEdit(pair, name, pair.ranges[1 - primary], changed);
  }

  TextEditingValue? input(
    OpenDoc doc,
    TextEditingValue previous,
    TextEditingValue next,
  ) {
    if (_pairFor(doc) == null ||
        doc.inputWindow.pendingCount != 0 ||
        !previous.selection.isValid ||
        !next.selection.isValid) {
      return null;
    }
    final edits = diffToOps(previous.text, next.text);
    if (edits.isEmpty ||
        edits.any((op) => op.offsetUtf16 != edits.first.offsetUtf16)) {
      return null;
    }
    final windowStart = doc.inputWindow.startUtf16;
    final start = edits.first.offsetUtf16 + windowStart;
    final removed = edits
        .where((op) => op.type == OpType.delete)
        .fold(0, (sum, op) => sum + op.lenUtf16!);
    final inserted = edits
        .where((op) => op.type == OpType.insert)
        .map((op) => op.text!)
        .join();
    final mirror = plan(doc, start, start + removed, inserted);
    if (mirror == null) {
      _clearRanges();
      return null;
    }

    final peer = mirror.peer;
    final windowEnd = windowStart + previous.text.length;
    if (peer.start >= windowStart && peer.end <= windowEnd) {
      final peerStart = peer.start -
          windowStart +
          (peer.start >= mirror.reference.end ? inserted.length - removed : 0);
      final peerEnd = peerStart + peer.end - peer.start;
      if (peerStart < 0 || peerEnd > next.text.length) return null;
      final shift =
          peer.end <= start ? mirror.name.length - (peer.end - peer.start) : 0;
      _pending = mirror;
      doc.columnSelection = null;
      doc.pendingInputOperations = const [];
      return next.copyWith(
        text: next.text.replaceRange(peerStart, peerEnd, mirror.name),
        selection: next.selection.copyWith(
          baseOffset: next.selection.baseOffset + shift,
          extentOffset: next.selection.extentOffset + shift,
        ),
        composing: TextRange.empty,
      );
    }
    if (peer.end <= windowStart || peer.start >= windowEnd) {
      _pending = mirror;
      doc.columnSelection = null;
      doc.pendingInputOperations = [
        if (peer.end > peer.start)
          TextOp.delete(peer.start, peer.end - peer.start),
        if (mirror.name.isNotEmpty) TextOp.insert(peer.start, mirror.name),
      ];
      return next;
    }
    return null;
  }

  void _advancePair(OpenDoc doc, _HtmlMirrorEdit mirror) {
    final ranges = mirror.rangesAfter;
    _pair = _HtmlLinkedPair(
        doc, mirror.pair.uri, doc.doc.version, ranges, mirror.pair.forced);
    _requested = null;
  }

  void afterInput(OpenDoc doc, RustTextInputDelta delta, EditorGroup owner) {
    if (!_html(doc)) return;
    if (delta.composingWindow != null) {
      _closeTimer?.cancel();
      _clearRanges();
      return;
    }
    final mirror = _pending;
    _pending = null;
    if (delta.operations.isNotEmpty &&
        mirror != null &&
        identical(mirror.pair.view, doc) &&
        doc.uri == mirror.pair.uri &&
        doc.doc.version == mirror.pair.version + 1) {
      _advancePair(doc, mirror);
    }
    refresh(doc);
    if (delta.operations.isEmpty) return;
    _closeTimer?.cancel();
    _closeTimer = null;
    final insert = delta.operations.singleOrNull;
    final selection = delta.selection;
    if (insert?.type == OpType.insert &&
        selection != null &&
        selection.isCollapsed &&
        delta.previousSelection?.isCollapsed == true &&
        selection.extentOffset == insert!.offsetUtf16 + insert.text!.length) {
      scheduleClose(doc, owner, selection, insert.text!);
    }
  }

  void afterPaste(OpenDoc doc, _HtmlMirrorEdit? mirror, TextSelection caret,
      String? singleInsertion) {
    if (!_html(doc)) return;
    _closeTimer?.cancel();
    _closeTimer = null;
    if (mirror != null) _advancePair(doc, mirror);
    refresh(doc);
    final owner = _workbench._ownerOfView(doc);
    if (singleInsertion != null && owner != null) {
      scheduleClose(doc, owner, caret, singleInsertion);
    }
  }

  void scheduleClose(
    OpenDoc doc,
    EditorGroup owner,
    TextSelection caret,
    String insertion,
  ) {
    if (!_autoClose(doc) ||
        insertion.isEmpty ||
        !(insertion.endsWith('>') || insertion.endsWith('/')) ||
        insertion.contains('\n') ||
        insertion.contains('\r') ||
        doc.additionalSelections.isNotEmpty ||
        doc.undoRedoBusy ||
        _workbench._snippetSessionFor(doc) != null) {
      return;
    }
    final version = doc.doc.version;
    final uri = doc.uri;
    final service = doc._shared.lspRoot;
    final offset = caret.extentOffset;
    bool current() =>
        _isCurrent(doc) &&
        _autoClose(doc) &&
        doc.doc.version == version &&
        doc.uri == uri &&
        doc._shared.lspRoot == service &&
        doc.selection == caret &&
        doc.additionalSelections.isEmpty &&
        !doc.inputWindow.hasComposition &&
        doc.inputWindow.pendingCount == 0 &&
        doc._shared.pendingSave == null &&
        _workbench._focusNodeFor(owner, doc).hasFocus;

    _closeTimer = Timer(const Duration(milliseconds: 100), () async {
      _closeTimer = null;
      if (!current()) return;
      try {
        final result = await readHtmlEditing(
          doc.id,
          version,
          offset,
          HtmlEditingOperation.closingTag,
        );
        if (!current() || result is! String || result.isEmpty) return;
        final marker = result.indexOf(r'$0');
        final closing = result.replaceFirst(r'$0', '');
        if (closing.isEmpty ||
            closing.contains('\n') ||
            closing.contains('\r')) {
          return;
        }
        if (doc.doc.readRange(offset, maxLenUtf16: closing.length).text ==
            closing) {
          return;
        }
        _workbench._insertClosingTag(
          doc,
          version,
          offset,
          closing,
          marker < 0 ? closing.length : marker,
        );
      } on AlulaException catch (error) {
        if (current()) debugPrint('HTML closing tag: $error');
      }
    });
  }
}
