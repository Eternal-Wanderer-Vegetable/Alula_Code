part of 'workbench_page.dart';

typedef _TypeScriptFixDiagnostic = ({
  int code,
  int line,
  int column,
  int endLine,
  int endColumn,
});

typedef _TypeScriptAction = ({
  String title,
  String kind,
  String? disabled,
  _TypeScriptFixDiagnostic? diagnostic,
  TypeScriptCodeFix? fix,
  bool combined,
  TypeScriptRefactor? refactor,
});

typedef _TypeScriptActionResult = ({
  WorkspaceEdit edit,
  TypeScriptRefactorAnchor? anchor,
});

typedef _TypeScriptExtractedName = ({String text, int offset, String name});

extension _WorkbenchTypeScriptCodeActions on _WorkbenchTypeScript {
  Set<_TypeScriptFixDiagnostic> actionDiagnostics(OpenDoc doc, int version) {
    final found = <_TypeScriptFixDiagnostic>{};
    for (final value in _workbench._lspDiagnostics) {
      if (value['_documentId'] != doc.id ||
          value['documentVersion'] != version ||
          value['source'] != 'ts' ||
          value['workspaceConfig'] == true) {
        continue;
      }
      if (value
          case {
            'code': final int code,
            'line': final int line,
            'character': final int column,
            'endLine': final int endLine,
            'endCharacter': final int endColumn,
          }
          when code > 0 &&
              line >= 0 &&
              column >= 0 &&
              (endLine > line || (endLine == line && endColumn >= column)) &&
              endColumn >= 0) {
        found.add((
          code: code,
          line: line,
          column: column,
          endLine: endLine,
          endColumn: endColumn
        ));
      }
    }
    return found;
  }

  TypeScriptCompletionOptions _actionOptions(_TypeScriptSuggestSource source) =>
      (
        formatOptions: source.options.formatOptions,
        preferences: {
          ...source.options.preferences,
          'provideRefactorNotApplicableReason': true,
        },
      );

  Map<String, Object?>? _actionRange(
      OpenDoc doc, int version, TextSelection selection) {
    if (!selection.isValid || selection.start < 0) return null;
    final start = doc.doc.positionAt(selection.start);
    final end = doc.doc.positionAt(selection.end);
    if (start.version != version ||
        end.version != version ||
        start.offsetUtf16 != selection.start ||
        end.offsetUtf16 != selection.end) {
      return null;
    }
    return {
      'startLine': start.line + 1,
      'startOffset': start.character + 1,
      'endLine': end.line + 1,
      'endOffset': end.character + 1,
    };
  }

  Future<List<_TypeScriptAction>> codeActions(
    OpenDoc doc,
    int version,
    TextSelection selection,
    String? only,
    bool Function() isCurrent,
  ) async {
    if (only != null &&
        !SaveCodeActionKinds.contains('quickfix', only) &&
        !SaveCodeActionKinds.contains('refactor', only)) {
      return const [];
    }
    final source = completionSource(doc);
    final range = _actionRange(doc, version, selection);
    if (source == null || range == null) return const [];
    final time = Stopwatch()..start();
    bool current() =>
        isCurrent() &&
        completionSourceIsCurrent(doc, source) &&
        doc.doc.version == version &&
        time.elapsed < const Duration(seconds: 8);
    final actions = <_TypeScriptAction>[];
    final fixes = <(String, String)>{};
    final combined = <String>{};
    if (only == null || SaveCodeActionKinds.contains('quickfix', only)) {
      final diagnostics = actionDiagnostics(doc, version);
      var requested = 0;
      for (final diagnostic in diagnostics) {
        if (!current() || requested >= 16) break;
        final first =
            doc.doc.positionOffset(diagnostic.line, diagnostic.column);
        final last =
            doc.doc.positionOffset(diagnostic.endLine, diagnostic.endColumn);
        if (first.version != version ||
            last.version != version ||
            first.character != diagnostic.column ||
            last.character != diagnostic.endColumn ||
            first.offsetUtf16 > selection.end ||
            last.offsetUtf16 < selection.start) {
          continue;
        }
        requested++;
        final reply = await _projectRequest(
          doc,
          'getCodeFixes',
          arguments: {
            'startLine': diagnostic.line + 1,
            'startOffset': diagnostic.column + 1,
            'endLine': diagnostic.endLine + 1,
            'endOffset': diagnostic.endColumn + 1,
            'errorCodes': [diagnostic.code],
          },
          codeAction: _actionOptions(source),
          isCurrent: current,
        );
        if (reply == null || !current()) break;
        for (final fix in typeScriptCodeFixes(reply['body'])) {
          if (!fixes.add((fix.name, fix.title))) continue;
          actions.add((
            title: fix.title,
            kind: 'quickfix',
            disabled: fix.hasCommands ? '此修复需要额外的 TypeScript 服务端命令' : null,
            diagnostic: diagnostic,
            fix: fix,
            combined: false,
            refactor: null,
          ));
          final id = fix.fixId;
          if (id != null &&
              diagnostics.any((item) =>
                  item != diagnostic && item.code == diagnostic.code) &&
              combined.add(jsonEncode(id))) {
            actions.add((
              title: fix.fixAllTitle ?? '${fix.title}（修复文件中的同类问题）',
              kind: 'quickfix',
              disabled: null,
              diagnostic: diagnostic,
              fix: fix,
              combined: true,
              refactor: null,
            ));
          }
          if (actions.length >= 128) break;
        }
        if (actions.length >= 128) break;
      }
    }
    if (current() &&
        (only == null || SaveCodeActionKinds.contains('refactor', only))) {
      final reply = await _projectRequest(
        doc,
        'getApplicableRefactors',
        arguments: {
          ...range,
          'triggerReason': 'invoked',
          if (only != null) 'kind': only,
          'includeInteractiveActions': false,
        },
        codeAction: _actionOptions(source),
        isCurrent: current,
      );
      if (!current()) return const [];
      for (final action in typeScriptRefactors(reply?['body'])) {
        if (only != null && !SaveCodeActionKinds.contains(only, action.kind)) {
          continue;
        }
        actions.add((
          title: action.title,
          kind: action.kind,
          disabled: action.disabled,
          diagnostic: null,
          fix: null,
          combined: false,
          refactor: action,
        ));
      }
    }
    return isCurrent() ? actions : const [];
  }

  Future<_TypeScriptActionResult?> resolveCodeAction(
    OpenDoc doc,
    _TypeScriptAction action,
    TextSelection selection,
    int version,
    _LocationVersions versions,
    bool Function() isCurrent,
  ) async {
    final source = completionSource(doc);
    if (source == null || action.disabled != null) return null;
    bool current() =>
        isCurrent() &&
        doc.doc.version == version &&
        completionSourceIsCurrent(doc, source) &&
        (action.diagnostic == null ||
            actionDiagnostics(doc, version).contains(action.diagnostic));
    if (!current()) return null;
    Object? changes;
    TypeScriptRefactorAnchor? anchor;
    if (action.refactor case final refactor?) {
      final range = _actionRange(doc, version, selection);
      if (range == null) return null;
      final result = await _projectRequest(
        doc,
        'getEditsForRefactor',
        arguments: {
          ...range,
          'refactor': refactor.refactor,
          'action': refactor.action
        },
        codeAction: _actionOptions(source),
        isCurrent: current,
      );
      final body = result?['body'];
      if (body is! Map ||
          body['notApplicableReason'] != null ||
          typeScriptActionHasCommands(body['commands'])) {
        return null;
      }
      changes = body['edits'];
      anchor = typeScriptRefactorAnchor(body);
    } else if (action.combined) {
      final result = await _projectRequest(
        doc,
        'getCombinedCodeFix',
        arguments: {'fixId': action.fix?.fixId},
        codeAction: _actionOptions(source),
        isCurrent: current,
      );
      final body = result?['body'];
      if (body is! Map || typeScriptActionHasCommands(body['commands'])) {
        return null;
      }
      changes = body['changes'];
    } else {
      changes = action.fix?.changes;
    }
    if (!current()) return null;
    final files = typeScriptCodeActionEdits(changes);
    if (files == null) return null;
    final edit = _workspaceEditForTypeScriptAction(files, versions);
    return edit == null ? null : (edit: edit, anchor: anchor);
  }

  WorkspaceEdit? _workspaceEditForTypeScriptAction(
    List<TypeScriptFileCodeEdit> files,
    _LocationVersions versions,
  ) {
    final changes = <WorkspaceEditChange>[];
    for (final file in files) {
      final path = _workbench._typeScriptEditPath(file.file);
      if (path == null ||
          !_workbench._locationTargetIsCurrent(path, versions)) {
        return null;
      }
      final uri = Uri.file(path).toString();
      if (file.create) {
        changes.add(WorkspaceResourceEdit(
          operation: WorkspaceResourceOperation.create,
          uri: uri,
        ));
      }
      if (file.edits.isNotEmpty) {
        changes.add(WorkspaceDocumentEdit(
          uri: uri,
          version: versions[_workbench._canonicalPath(path)]?.version,
          edits: [
            for (final edit in file.edits)
              WorkspaceTextEdit(
                range: WorkspaceTextRange(
                  start: WorkspaceTextPosition(edit.line, edit.column),
                  end: WorkspaceTextPosition(edit.endLine, edit.endColumn),
                ),
                newText: edit.text,
              ),
          ],
        ));
      }
    }
    return changes.isEmpty ? null : WorkspaceEdit.ordered(changes);
  }

  _TypeScriptExtractedName? extractionName(
    OpenDoc doc,
    _TypeScriptActionResult request,
  ) {
    final anchor = request.anchor;
    final path = doc.path;
    if (anchor == null ||
        path == null ||
        request.edit.hasResourceChanges ||
        request.edit.documents.length != 1) {
      return null;
    }
    final anchorFile = anchor.file == null
        ? path
        : _workbench._typeScriptEditPath(anchor.file!);
    if (anchorFile == null || !_workbench._pathsEqual(path, anchorFile)) {
      return null;
    }
    // A tsserver edit can retain an uppercase drive while the open URI uses
    // lowercase. Match the local file before adopting the exact protocol URI.
    final targetUri = request.edit.documents.single.uri;
    final target = _workbench._pathFromFileUri(targetUri);
    if (target == null || !_workbench._pathsEqual(path, target)) return null;
    final snapshot = _workbench._workspaceEditSnapshot(doc, uri: targetUri);
    final projected = const WorkspaceEditPlanner()
        .plan(request.edit, [snapshot])
        .documents
        .singleOrNull;
    if (projected == null) return null;
    final lines = projected.after.split('\n');
    if (anchor.line >= lines.length ||
        anchor.column >= lines[anchor.line].length) {
      return null;
    }
    final next = lines[anchor.line].substring(anchor.column);
    final name = RegExp(r'^[$_\p{ID_Start}][$\u200c\u200d_\p{ID_Continue}]*',
            unicode: true)
        .firstMatch(next)
        ?.group(0);
    if (name == null) return null;
    var offset = anchor.column;
    for (var index = 0; index < anchor.line; index++) {
      offset += lines[index].length + 1;
    }
    return (text: projected.after, offset: offset, name: name);
  }

  Future<({WorkspaceEdit edit, int offset})?> nameExtraction(
    OpenDoc doc,
    int version,
    _TypeScriptExtractedName proposed,
    String newName,
    bool Function() isCurrent,
  ) async {
    final source = completionSource(doc);
    final binding = _attached[doc.id];
    final bridge = _bridge;
    final runtime = _runtime;
    if (source == null ||
        binding == null ||
        bridge == null ||
        runtime == null ||
        proposed.text.length > 256 * 1024) {
      return null;
    }
    bool current() =>
        isCurrent() &&
        doc.doc.version == version &&
        completionSourceIsCurrent(doc, source);
    if (!current()) return null;

    // Resolve the extracted name in a separate service before editing the user's buffer.
    final core = doc.doc.core;
    final id = _workbench._nextDocId++;
    final temporary = core.openDoc(id, proposed.text);
    try {
      await attachTypeScriptDocument(
        id,
        bridge.newOwner(),
        binding,
        runtime,
        sdkDirectory: _sdkStates[binding.root]?.actual,
        typeAcquisition: (enabled: false, npmPath: null),
      );
      if (!current()) return null;
      final position = temporary.positionAt(proposed.offset);
      final result = await _sendProjectRequest(
        bridge,
        id,
        temporary.version,
        'rename',
        arguments: {
          'line': position.line + 1,
          'offset': position.character + 1,
          'findInStrings': false,
          'findInComments': false,
        },
        rename: (
          formatOptions: source.options.formatOptions,
          preferences: const {'providePrefixAndSuffixTextForRename': true},
        ),
        isCurrent: current,
      );
      if (!current()) return null;
      final rename =
          typeScriptRenameResult(result?['body'], temporary, temporary.version);
      if (rename == null ||
          rename.refusal != null ||
          rename.fileToRename != null ||
          rename.trigger == null ||
          rename.locations.isEmpty) {
        return null;
      }
      final file = binding.file;
      final uri = Uri.file(file).toString();
      final edits = <WorkspaceTextEdit>[];
      for (final location in rename.locations) {
        final target = _workbench._typeScriptEditPath(location.file);
        if (target == null || !_workbench._pathsEqual(target, file)) {
          return null;
        }
        edits.add(WorkspaceTextEdit(
          range: WorkspaceTextRange(
            start: WorkspaceTextPosition(location.line, location.column),
            end: WorkspaceTextPosition(location.endLine, location.endColumn),
          ),
          newText: '${location.prefix}$newName${location.suffix}',
        ));
      }
      final afterRename = const WorkspaceEditPlanner()
          .plan(
            WorkspaceEdit([
              WorkspaceDocumentEdit(
                  uri: uri, edits: edits, version: temporary.version)
            ]),
            [
              WorkspaceDocumentSnapshot(
                id: id,
                uri: uri,
                version: temporary.version,
                text: proposed.text,
                writable: true,
              )
            ],
          )
          .documents
          .singleOrNull;
      if (afterRename == null) return null;
      final endOfName =
          mapWorkspaceEditOffset(rename.trigger!.end, afterRename.ops);
      final startOfName = endOfName - newName.length;
      if (startOfName < 0 ||
          !afterRename.after.startsWith(newName, startOfName)) {
        return null;
      }
      final delta = diffToOps(doc.text, afterRename.after);
      if (delta.isEmpty || !current()) return null;
      final from = doc.doc.positionAt(delta.first.offsetUtf16);
      final to = doc.doc.positionAt(
        delta.first.offsetUtf16 +
            (delta.first.type == OpType.delete ? delta.first.lenUtf16! : 0),
      );
      return (
        edit: WorkspaceEdit([
          WorkspaceDocumentEdit(uri: doc.uri!, version: version, edits: [
            WorkspaceTextEdit(
              range: WorkspaceTextRange(
                start: WorkspaceTextPosition(from.line, from.character),
                end: WorkspaceTextPosition(to.line, to.character),
              ),
              newText: delta.last.type == OpType.insert ? delta.last.text! : '',
            ),
          ]),
        ]),
        offset: startOfName,
      );
    } finally {
      temporary.close();
    }
  }
}
