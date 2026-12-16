part of 'workbench_page.dart';

class _ProblemQuickFixIntent extends Intent {
  const _ProblemQuickFixIntent();
}

extension _DiagnosticActions on _WorkbenchPageState {
  bool _canFixDiagnostic(Map<String, Object?> marker) {
    final editor = _diagnosticEditor(marker);
    return editor != null &&
        marker['workspaceConfig'] != true &&
        !editor.doc.readOnly &&
        editor.diskState != DiskDocumentState.readOnly &&
        editor.inputWindow.pendingText == null &&
        !editor.inputWindow.hasComposition &&
        _hasCodeActions(editor);
  }

  Future<void> _fixProblem(Map<String, Object?> marker) async {
    if (marker['_documentId'] == null) {
      if (_unopenedProblemsSummary?.page?.diagnostics.contains(marker) ==
          true) {
        await _openUnopenedProblem(marker,
            preserveFocus: false, pinPreview: true, quickFix: true);
      }
      return;
    }
    bool current() =>
        mounted &&
        !_disposing &&
        _lspDiagnostics.contains(marker) &&
        _canFixDiagnostic(marker);
    if (!current() || !_openDiagnostic(marker, pinPreview: true)) return;
    final doc = _active;
    if (doc == null) return;
    final selection = doc.selection;
    await WidgetsBinding.instance.endOfFrame;
    if (!current() || !identical(_active, doc) || doc.selection != selection) {
      return;
    }
    // Disk permissions can change before the first save reports ReadOnlyFile.
    if (doc.path case final path?) {
      final stat = await FileStat.stat(path);
      if (!current() ||
          !identical(_active, doc) ||
          doc.selection != selection) {
        return;
      }
      if (stat.type == FileSystemEntityType.file && stat.mode & 0x92 == 0) {
        _diagnosticStatus('只读文件，无法应用快速修复');
        return;
      }
    }
    await _showCodeActions(
        only: 'quickfix', title: '快速修复', diagnosticCurrent: current);
  }

  List<Widget> _relatedDiagnosticLinks(Map<String, Object?> marker,
      {required bool peek}) {
    final related = marker['relatedInformation'];
    if (related is! List || related.isEmpty) return const [];
    final links = <Widget>[];
    for (final entry in related.take(32)) {
      if (entry
          case {
            'message': final String message,
            'location': {
              'uri': final String uri,
              'range': {
                'start': {
                  'line': final int line,
                  'character': final int column
                },
                'end': {
                  'line': final int endLine,
                  'character': final int endColumn
                },
              }
            }
          }
          when line >= 0 &&
              column >= 0 &&
              endLine >= line &&
              endColumn >= 0 &&
              (endLine > line || endColumn >= column)) {
        final path = _pathFromFileUri(uri);
        if (path == null) continue;
        final location = DefinitionTarget(
            uri: uri,
            line: line,
            character: column,
            endLine: endLine,
            endCharacter: endColumn);
        final label =
            '${p.basename(path)} (${line + 1}, ${column + 1})  $message';
        links.add(TextButton.icon(
          key: ValueKey((
            'diagnostic-related',
            peek,
            marker['_resourceUri'],
            uri,
            line,
            column,
            links.length
          )),
          onPressed: () => unawaited(_followDiagnosticLink(marker, location)),
          icon: const Icon(Icons.subdirectory_arrow_right, size: 14),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          style: TextButton.styleFrom(
            alignment: AlignmentDirectional.centerStart,
            minimumSize: const Size(0, 22),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: const TextStyle(fontSize: 12),
          ),
        ));
      }
    }
    return links;
  }

  Future<void> _followDiagnosticLink(
      Map<String, Object?> marker, DefinitionTarget target) async {
    if (!mounted || _disposing) return;
    final path = _pathFromFileUri(target.uri);
    if (path == null) return;
    final active = _active;
    final workspace = _quickOpenWorkspaceGeneration;
    if (_findOpenDocumentByPath(path) == null && !await File(path).exists()) {
      return;
    }
    if (!mounted ||
        _disposing ||
        !identical(active, _active) ||
        workspace != _quickOpenWorkspaceGeneration) {
      return;
    }
    final source = _diagnosticEditor(marker) ?? _active;
    if (source == null ||
        source.inputWindow.pendingText != null ||
        source.inputWindow.hasComposition) {
      return;
    }
    if (marker['_documentId'] != null) {
      if (!_lspDiagnostics.contains(marker) ||
          _diagnosticEditor(marker) == null) {
        return;
      }
    } else if (_unopenedProblemsSummary?.page?.diagnostics.contains(marker) !=
        true) {
      return;
    }
    await _navigateToDefinition(source, source.selection.extentOffset, target,
        selectRange: true,
        navigationLabel: '关联诊断',
        targetVersions: _locationTargetVersions());
  }
}
