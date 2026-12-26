part of 'workbench_page.dart';

/// A local action bound to the exact parsed block. Language servers cannot
/// manufacture one by sending a similarly named command in a JSON response.
final class _TextConflictAction {
  const _TextConflictAction(this.document, this.version, this.block);
  final OpenDoc document;
  final int version;
  final MergeMarker block;
}

extension _TextConflicts on _WorkbenchPageState {
  // This is a text contribution, independent of Git and the three-way editor.
  // Split views share just one set of offsets, never another copy of the file.
  MergeMarkers _markersFor(OpenDoc? doc) {
    if (doc == null ||
        _disposing ||
        doc._shared.closed ||
        doc.mergeResultSession != null ||
        doc.inputWindow.pendingText != null ||
        doc.inputWindow.hasComposition) {
      return MergeMarkers.empty;
    }
    final version = doc.doc.version;
    final snapshot = doc._shared.markerSnapshot;
    if (snapshot != null && snapshot.version == version) {
      return snapshot.markers;
    }
    final window = doc.inputWindow;
    final length = window.version == version
        ? window.totalUtf16Length
        : doc.doc.readRange(0, maxLenUtf16: 1).totalUtf16Length;
    final markers = length > 2 * 1024 * 1024
        ? MergeMarkers.empty
        : MergeMarkers.parse(window.version == version &&
                window.startUtf16 == 0 &&
                window.text.length == length
            ? window.text
            : _readDocumentRange(doc, 0, length));
    doc._shared.markerSnapshot = (version: version, markers: markers);
    return markers;
  }

  void _navigateTextConflict({required bool forward}) {
    final doc = _active;
    if (doc == null ||
        doc.mergeResultSession != null ||
        doc.inputWindow.hasComposition) {
      return;
    }
    _flushInput(doc);
    final markers = _markersFor(doc);
    final target =
        markers.navigate(doc.selection.extentOffset, forward: forward);
    if (target == null) {
      if (markers.blocks.isNotEmpty ||
          _languageEditingSetting(
                  doc, 'merge-conflict.autoNavigateNextConflict.enabled') !=
              true) {
        _notifications.notify(
          severity: WorkbenchNotificationSeverity.warning,
          source: 'Merge Conflict',
          message: markers.blocks.isEmpty
              ? 'No merge conflicts found in this file'
              : 'No other merge conflicts within this file',
        );
      }
      return;
    }
    _setDocSelections(doc, [TextSelection.collapsed(offset: target.start)],
        recordHistory: false);
    _focusNodeFor(_focused, doc).requestFocus();
    _revealTextConflict(doc, target);
  }

  void _acceptTextConflict(MergeMarkerChoice? choice,
      {bool all = false, Object? arguments}) {
    final doc = _active;
    if (doc == null ||
        _disposing ||
        doc._shared.closed ||
        doc.mergeResultSession != null ||
        doc.doc.readOnly ||
        doc.undoRedoBusy) {
      return;
    }
    // The palette acts on the current buffer. A lens may only edit the
    // version it was rendered for, even if undo restored identical text.
    if (arguments == null) {
      for (final view in _viewsOf(doc).toList(growable: false)) {
        if (view.inputWindow.hasComposition) return;
        _flushInput(view);
      }
    }
    if (!identical(doc, _active) || !_canStartEditorTextDragDrop(doc)) return;
    final version = doc.doc.version;
    final markers = _markersFor(doc);
    final caret = doc.selection.extentOffset;
    final bySelection = choice == null;
    void warn(String message) => _notifications.notify(
        severity: WorkbenchNotificationSeverity.warning,
        source: 'Merge Conflict',
        message: message);

    List<MergeMarker> targets;
    if (all) {
      if (arguments != null) return;
      targets = markers.blocks;
      if (targets.isEmpty) {
        warn('No merge conflicts found in this file');
        return;
      }
    } else {
      MergeMarker? block;
      if (arguments != null) {
        if (arguments is! _TextConflictAction ||
            !identical(arguments.document, doc) ||
            arguments.version != version ||
            !_hasMarkerLenses(doc) ||
            !markers.blocks.contains(arguments.block)) {
          return;
        }
        block = arguments.block;
      } else {
        block = markers.at(caret);
      }
      if (block == null) {
        warn('Editor cursor is not within a merge conflict');
        return;
      }
      if (bySelection) {
        switch (block.locationAt(caret)) {
          case MergeMarkerLocation.current:
            choice = MergeMarkerChoice.current;
          case MergeMarkerLocation.incoming:
            choice = MergeMarkerChoice.incoming;
          case MergeMarkerLocation.ancestor:
            warn('光标位于共同祖先区域，请将光标移到当前或传入内容中。');
            return;
          case MergeMarkerLocation.splitter:
            warn('光标位于冲突分隔线上，请将光标移到当前或传入内容中。');
            return;
          case MergeMarkerLocation.outside:
            return;
        }
      }
      targets = [block];
    }

    final source = _readDocumentRange(doc, 0, doc.inputWindow.totalUtf16Length);
    // Apply from the end. Undo from the beginning so each subsequent
    // inverse uses the original UTF-16 offset again, including adjacent blocks.
    final edits = [
      for (final block in targets)
        (block: block, text: block.acceptedText(source, choice!)),
    ];
    final forward = <TextOp>[
      for (final (:block, :text) in edits.reversed) ...[
        TextOp.delete(block.start, block.end - block.start),
        if (text.isNotEmpty) TextOp.insert(block.start, text),
      ],
    ];
    final inverse = <TextOp>[
      for (final (:block, :text) in edits) ...[
        if (text.isNotEmpty) TextOp.delete(block.start, text.length),
        TextOp.insert(block.start, source.substring(block.start, block.end)),
      ],
    ];
    if (_operationPayloadChars([forward, inverse]) >
        _undoHistoryBudget.maxTotalChars) {
      warn('采纳内容超过撤销历史预算，未修改文档。');
      return;
    }
    try {
      doc.doc.applyWith(version, forward);
    } on SyncMismatchException {
      warn('文档版本已变化，未应用过期的冲突修改。');
      return;
    } on AlulaException catch (error) {
      warn('未能应用冲突修改（${error.code}）。');
      return;
    }

    final mapped = mapWorkspaceEditOffset(caret, forward);
    final navigate = !all &&
        !bySelection &&
        _languageEditingSetting(
                doc, 'merge-conflict.autoNavigateNextConflict.enabled') ==
            true;
    final next =
        navigate ? _markersFor(doc).navigate(mapped, forward: true) : null;
    final after = next?.start ?? mapped;
    _recordDocumentOperations(doc,
        forward: forward,
        inverse: inverse,
        beforeCaret: caret,
        afterCaret: after,
        coalesce: false);
    doc.additionalSelections = const [];
    doc.columnSelection = null;
    doc.replaceInputWindow(after);
    _refreshSiblingViews(doc, forward);
    _finishHistoryChange(doc, '已采纳 ${targets.length} 处冲突');
    _focusNodeFor(_focused, doc).requestFocus();
    if (next != null) _revealTextConflict(doc, next);
  }

  void _revealTextConflict(OpenDoc doc, MergeMarker target) {
    final version = doc.doc.version;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _disposing ||
          !identical(doc, _active) ||
          doc._shared.closed ||
          version != doc.doc.version ||
          doc.selection.extentOffset != target.start) {
        return;
      }
      doc.inputFieldKey.currentState?.revealRange(EditorRangeDecoration(
          documentVersion: version,
          startUtf16: target.start,
          endUtf16: target.end));
    });
  }

  Iterable<EditorRangeDecoration> _textConflictDecorations(
      OpenDoc doc, WorkbenchColors colors) sync* {
    final blocks = _markersFor(doc).blocks;
    if (blocks.isEmpty ||
        _languageEditingSetting(doc, 'merge-conflict.decorators.enabled') ==
            false) {
      return;
    }
    final version = doc.doc.version;
    final palette =
        _currentExplorerSettings.colorThemes.gitColorsFor(colors.id);
    Color? color(String id) => switch (palette[id]) {
          final int argb => Color(argb),
          null => null,
        };
    final border = color('merge.border');
    for (final block in blocks) {
      for (final (side, kind, label) in [
        (block.current, 'current', ' (Current Change)'),
        for (final ancestor in block.ancestors) (ancestor, 'common', null),
        (block.incoming, 'incoming', ' (Incoming Change)'),
      ]) {
        yield EditorRangeDecoration(
          documentVersion: version,
          startUtf16: side.headerStart,
          endUtf16: side.headerEnd,
          wholeLine: true,
          backgroundColor: color('merge.${kind}HeaderBackground'),
          borderColor: border,
          afterText: label,
          afterTextColor: colors['descriptionForeground'] ?? colors.foreground,
        );
        if (side.contentStart < side.decorationEnd) {
          yield EditorRangeDecoration(
            documentVersion: version,
            startUtf16: side.contentStart,
            endUtf16: side.decorationEnd,
            wholeLine: true,
            backgroundColor: color('merge.${kind}ContentBackground'),
            borderColor: border,
            overviewRulerColor:
                color('editorOverviewRuler.${kind}ContentForeground'),
          );
        }
      }
      yield EditorRangeDecoration(
        documentVersion: version,
        startUtf16: block.splitterStart,
        endUtf16: block.splitterEnd,
        wholeLine: true,
        borderColor: border,
      );
    }
  }

  bool _hasMarkerLenses(OpenDoc doc) =>
      _markersFor(doc).blocks.isNotEmpty &&
      _languageEditingSetting(doc, 'editor.codeLens') != false &&
      _languageEditingSetting(doc, 'merge-conflict.codeLens.enabled') != false;

  EditorCodeLensProvider? _editorLensProvider(OpenDoc doc) {
    final primary = _codeLensProviderFor(doc);
    if (!_hasMarkerLenses(doc)) return primary;
    final version = doc.doc.version;
    final markers = _markersFor(doc);
    bool current() =>
        mounted &&
        !_disposing &&
        !doc._shared.closed &&
        _allDocViews.contains(doc) &&
        doc.doc.version == version &&
        _hasMarkerLenses(doc) &&
        identical(_markersFor(doc), markers) &&
        (primary?.isCurrent() ?? true);
    return EditorCodeLensProvider(
      source: (
        documentId: doc.id,
        version: version,
        generation: primary?.source.generation ?? 0,
        revision: Object.hash(markers, primary?.source.revision),
        resolve: primary?.source.resolve ?? false,
      ),
      isCurrent: current,
      read: (cancelled) async {
        List<EditorCodeLens>? language;
        try {
          language = await primary?.read(cancelled);
        } on Exception {
          // A failing language request must not suppress local actions.
        }
        if (!current()) return null;
        return [
          for (final block in markers.blocks)
            for (final (command, title) in const [
              ('merge-conflict.accept.current', 'Accept Current Change'),
              ('merge-conflict.accept.incoming', 'Accept Incoming Change'),
              ('merge-conflict.accept.both', 'Accept Both Changes'),
              ('merge-conflict.compare', 'Compare Changes'),
            ])
              EditorCodeLens({
                'range': {
                  'start': {'line': block.startLine, 'character': 0},
                  'end': {
                    'line': block.startLine,
                    'character': block.current.headerEnd - block.start
                  },
                },
                'command': {'title': title, 'command': command},
                'marker': _TextConflictAction(doc, version, block),
              }),
          ...?language,
        ];
      },
      resolve: (item, cancelled) async => primary?.resolve(item, cancelled),
      execute: (item, cancelled) async {
        final action = item.json['marker'];
        if (action is! _TextConflictAction) {
          await primary?.execute(item, cancelled);
          return;
        }
        if (!current() ||
            !identical(_active, doc) ||
            !identical(action.document, doc) ||
            action.version != version ||
            !markers.blocks.contains(action.block)) {
          return;
        }
        final id = item.command!['command'] as String;
        if (_commands.byId(id) == null) {
          _notifications.notify(
            severity: WorkbenchNotificationSeverity.info,
            source: 'Merge Conflict',
            message: '${item.title} 暂不可用',
          );
          return;
        }
        await _commands.execute(id, arguments: action);
      },
    );
  }
}
