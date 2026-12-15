part of 'workbench_page.dart';

String? _typeScriptMoveLanguage(String path) =>
    switch (p.extension(path).toLowerCase()) {
      '.js' || '.mjs' || '.cjs' => 'javascript',
      '.jsx' => 'javascriptreact',
      '.ts' || '.mts' || '.cts' => 'typescript',
      '.tsx' => 'typescriptreact',
      _ => null,
    };

enum _TypeScriptMovePolicy { prompt, always, never }

extension _WorkbenchTypeScriptRename on _WorkbenchTypeScript {
  _TypeScriptMovePolicy fileMovePolicy(String file, String language) {
    final section =
        language.startsWith('typescript') ? 'typescript' : 'javascript';
    final settings = _workbench._currentExplorerSettings.configuration
        .forResource(Uri.file(file).toString());
    const key = 'updateImportsOnFileMove.enabled';
    final unified = settings.inspect('js/ts.$key', languageId: language);
    final setting =
        unified.source == null || unified.source == ConfigurationLayer.defaults
            ? settings.getValue('$section.$key', languageId: language) ??
                unified.value
            : unified.value;
    return switch (setting) {
      'always' => _TypeScriptMovePolicy.always,
      'never' => _TypeScriptMovePolicy.never,
      _ => _TypeScriptMovePolicy.prompt,
    };
  }

  Future<TypeScriptRenameResult?> renameSymbol(
    OpenDoc doc,
    int offset,
    int version,
    bool Function() isCurrent,
  ) async {
    final source = completionSource(doc);
    if (source == null) return null;
    final binding = _attached[doc.id]!;
    final section =
        binding.language.startsWith('javascript') ? 'javascript' : 'typescript';
    final config = source.settings.configuration.forResource(doc.uri);
    final aliases = config.inspect(
      'js/ts.preferences.useAliasesForRenames',
      languageId: binding.language,
    );
    final allowAliases =
        aliases.source == null || aliases.source == ConfigurationLayer.defaults
            ? config.getValue('$section.preferences.useAliasesForRenames',
                    languageId: binding.language) ??
                aliases.value
            : aliases.value;
    bool current() =>
        isCurrent() &&
        completionSourceIsCurrent(doc, source) &&
        doc.doc.version == version;
    final response = await _positionRequest(
      doc,
      offset,
      version,
      'rename',
      arguments: const {'findInStrings': false, 'findInComments': false},
      rename: (
        preferences: {
          ...source.options.preferences,
          'providePrefixAndSuffixTextForRename': allowAliases != false,
          'allowRenameOfImportPath': true,
        },
        formatOptions: source.options.formatOptions,
      ),
      isCurrent: current,
    );
    return current()
        ? typeScriptRenameResult(response, doc.doc, version)
        : null;
  }

  WorkspaceEdit? symbolRenameEdit(
    TypeScriptRenameResult response,
    String newName,
    _LocationVersions versions,
  ) {
    final byFile = <String, List<WorkspaceTextEdit>>{};
    for (final location in response.locations) {
      final file = _workbench._typeScriptEditPath(location.file);
      if (file == null) return null;
      byFile.putIfAbsent(file, () => []).add(WorkspaceTextEdit(
            range: WorkspaceTextRange(
              start: WorkspaceTextPosition(location.line, location.column),
              end: WorkspaceTextPosition(location.endLine, location.endColumn),
            ),
            newText: '${location.prefix}$newName${location.suffix}',
          ));
    }
    return WorkspaceEdit([
      for (final entry in byFile.entries)
        WorkspaceDocumentEdit(
          uri: Uri.file(entry.key).toString(),
          version: versions[_workbench._canonicalPath(entry.key)]?.version,
          edits: entry.value,
        ),
    ]);
  }

  Future<WorkspaceEdit?> renameModuleFile(
    OpenDoc source,
    String oldFile,
    String? displayName,
    String newName,
    _LocationVersions versions,
    bool Function() isCurrent,
  ) async {
    final path = _workbench._typeScriptEditPath(oldFile);
    if (path == null) return null;
    final extension = p.extension(newName);
    if (extension.isEmpty) {
      newName += p.extension(path);
    } else if (displayName != null && extension == p.extension(displayName)) {
      newName = newName.substring(0, newName.length - extension.length) +
          p.extension(path);
    }
    final move = (source: path, destination: p.join(p.dirname(path), newName));
    if (_workbench._pathsEqual(move.source, move.destination)) return null;
    final edits = await fileMoveEdits(source, move, versions, isCurrent);
    return edits == null || !isCurrent()
        ? null
        : WorkspaceEdit.ordered([
            ...edits,
            WorkspaceResourceEdit(
              operation: WorkspaceResourceOperation.rename,
              uri: Uri.file(move.source).toString(),
              newUri: Uri.file(move.destination).toString(),
            ),
          ]);
  }

  Future<List<WorkspaceDocumentEdit>?> fileMoveEdits(
    OpenDoc anchor,
    _ExplorerMove move,
    _LocationVersions versions,
    bool Function() isCurrent,
  ) async {
    final source = completionSource(anchor);
    if (source == null) return null;
    bool current() => isCurrent() && completionSourceIsCurrent(anchor, source);
    final reply = await _projectRequest(
      anchor,
      'getEditsForFileRename',
      arguments: {
        'oldFilePath': move.source,
        'newFilePath': move.destination,
      },
      rename: source.options,
      isCurrent: current,
    );
    return current() ? _fileMoveChanges(reply?['body'], move, versions) : null;
  }

  Future<List<WorkspaceDocumentEdit>?> explorerFileMoveEdits(
    _ExplorerMove move,
    String representative,
    String language,
    _LocationVersions versions,
    bool Function() isCurrent,
  ) async {
    if (!_available || !isCurrent()) return null;
    await _refreshing;
    if (!_available || !isCurrent()) return null;
    final existing = _workbench._findOpenDocumentByPath(representative);
    if (existing != null && supportsNavigation(existing)) {
      return fileMoveEdits(existing, move, versions, isCurrent);
    }
    final bridge = _bridge;
    final core = _workbench._core;
    final runtime = _runtime;
    final root =
        containingWorkspaceRoot(_workbench._workspaceRoots, representative);
    if (bridge == null ||
        core == null ||
        root == null ||
        runtime == null ||
        _workbench._unavailableWorkspaceRoots.contains(root)) {
      return null;
    }
    final epoch = _epoch;
    bool current() => isCurrent() && _available && epoch == _epoch;
    AlulaDoc? document;
    try {
      final stat = core.workspace.stat(representative);
      if (stat.kind != LocalFileKind.file || stat.size > 512 * 1024) {
        return null;
      }
      final content = existing?.text ??
          _workbench._readDiskDocument(core, representative).content;
      final id = _workbench._nextDocId++;
      document = core.openDoc(id, content);
      final owner = _owner ??= bridge.newOwner();
      final attached = await _attachSdk(
        id,
        owner,
        (root: root, file: representative, language: language),
        runtime,
        _requestedSdk(root),
        _acquisitionOptions(root),
        epoch,
      );
      if (!current() || attached == null || attached.$1['alive'] != true) {
        return null;
      }
      final reply = await _sendProjectRequest(
        bridge,
        id,
        document.version,
        'getEditsForFileRename',
        arguments: {
          'oldFilePath': move.source,
          'newFilePath': move.destination,
        },
        rename: (
          preferences: const {},
          formatOptions: const {'newLineCharacter': '\n'},
        ),
        isCurrent: current,
      );
      return current()
          ? _fileMoveChanges(reply?['body'], move, versions)
          : null;
    } on AlulaException catch (error) {
      debugPrint('TypeScript file-move request: $error');
      return null;
    } on FileSystemException catch (error) {
      debugPrint('TypeScript file-move snapshot: $error');
      return null;
    } finally {
      document?.close();
    }
  }

  Future<String?> _representativeForMove(String path) async {
    final kind = FileSystemEntity.typeSync(path, followLinks: false);
    if (kind == FileSystemEntityType.file) {
      return _typeScriptMoveLanguage(path) != null ? path : null;
    }
    if (kind != FileSystemEntityType.directory) return null;
    final pending = <Directory>[Directory(path)];
    var scanned = 0;
    for (var index = 0; index < pending.length; index++) {
      await for (final entry in pending[index].list(followLinks: false)) {
        if (++scanned > 4096) return null;
        if (entry is File && _typeScriptMoveLanguage(entry.path) != null) {
          return entry.path;
        }
        if (entry is Directory &&
            !const {'.git', 'node_modules'}.contains(p.basename(entry.path))) {
          pending.add(entry);
        }
      }
    }
    return null;
  }

  Future<bool> handleExplorerMoves(
    List<_ExplorerMove> moves, {
    Map<String, FileSystemEntityType> replacements = const {},
  }) async {
    final originalRoots = _workbench._workspaceRoots;
    if (_workbench._workspaceTrust == null) {
      await _workbench._initialWorkspaceTrust;
    }
    if (!identical(originalRoots, _workbench._workspaceRoots)) return true;
    final markdown = _workbench._markdownMoveOptions;
    if (!_available ||
        (_runtime == null && markdown == null) ||
        moves.isEmpty ||
        moves.any(
            (move) => _workbench._pathsEqual(move.source, move.destination))) {
      return false;
    }
    final roots = _workbench._workspaceRoots;
    final workspaceGeneration = _workbench._quickOpenWorkspaceGeneration;
    final requestStarted = DateTime.now();
    final stamps = {
      for (final move in moves) ...{
        move.source: FileStat.statSync(move.source),
        move.destination: FileStat.statSync(move.destination),
      },
    };
    for (final doc in _workbench._allDocViews.toList(growable: false)) {
      if (_binding(doc) != null ||
          (markdown != null &&
              _workbench._languageRootFor(doc)?.markdown == true)) {
        _workbench._flushInput(doc, commitComposition: true);
      }
    }
    final versions = _workbench._locationTargetVersions();
    final texts = <String, List<WorkspaceTextEdit>>{};
    final changedPaths = <String>{};
    var prompt = false;
    bool current() =>
        _available &&
        identical(roots, _workbench._workspaceRoots) &&
        _workbench._quickOpenWorkspaceGeneration == workspaceGeneration &&
        stamps.entries.every((item) {
          final latest = FileStat.statSync(item.key);
          return latest.type == FileSystemEntityType.notFound &&
                  item.value.type == FileSystemEntityType.notFound ||
              isSameExplorerImportTarget(item.value, latest);
        }) &&
        changedPaths.every(
            (path) => _workbench._locationTargetIsCurrent(path, versions));

    for (final move in moves) {
      final existing = stamps[move.destination]!.type;
      if (existing != FileSystemEntityType.notFound &&
          existing != replacements[move.destination]) {
        _workbench._finishWorkspaceResourceEdit('目标位置已存在同名文件或文件夹');
        return true;
      }
    }

    bool acceptEdits(List<WorkspaceDocumentEdit> changes) {
      for (final change in changes) {
        final path = _workbench._pathFromFileUri(change.uri);
        if (path == null ||
            !roots.paths.any(
                (root) => _workbench._isStrictWorkspaceChild(root, path))) {
          return false;
        }
        final stat = FileStat.statSync(path);
        if (stat.type != FileSystemEntityType.file ||
            stat.modified.isAfter(requestStarted) ||
            !_workbench._locationTargetIsCurrent(path, versions)) {
          return false;
        }
        stamps.putIfAbsent(path, () => stat);
        changedPaths.add(path);
        texts.putIfAbsent(path, () => []).addAll(change.edits);
      }
      return true;
    }

    var markdownChanges = false;
    String? blocked;
    if (markdown != null && current()) {
      final edits =
          await _workbench._markdownFileMoveEdits(moves, markdown, current);
      if (edits == null || !acceptEdits(edits)) {
        blocked = '无法核对 Markdown 链接更新';
      } else {
        markdownChanges = edits.isNotEmpty;
        prompt = markdownChanges && markdown.prompt;
      }
    }
    for (final move
        in _runtime != null && blocked == null ? moves : <_ExplorerMove>[]) {
      String? representative;
      try {
        representative = await _representativeForMove(move.source);
      } on FileSystemException {
        return false;
      }
      if (representative == null) continue;
      final destination =
          _workbench._relocatedExplorerPath(move, true, representative)!;
      final language = _typeScriptMoveLanguage(destination) ??
          _typeScriptMoveLanguage(representative)!;
      final policy = fileMovePolicy(destination, language);
      if (policy == _TypeScriptMovePolicy.never) continue;
      final sourceRoot = containingWorkspaceRoot(roots, move.source);
      final targetRoot = containingWorkspaceRoot(roots, move.destination);
      if (sourceRoot == null || targetRoot == null) return false;
      if (!current()) break;
      final edits = await explorerFileMoveEdits(
        move,
        representative,
        _typeScriptMoveLanguage(representative)!,
        versions,
        current,
      );
      if (!current()) break;
      if (edits == null || !acceptEdits(edits)) {
        blocked = '无法核对 TypeScript 导入路径：${move.source}';
        break;
      }
      if (edits.isNotEmpty && policy == _TypeScriptMovePolicy.prompt) {
        prompt = true;
      }
    }
    if (!current() || blocked != null) {
      if (_available && identical(roots, _workbench._workspaceRoots)) {
        _workbench._finishWorkspaceResourceEdit(
          blocked ?? '移动目标已变化，未应用链接或导入路径更新',
        );
      }
      return true;
    }
    if (texts.isEmpty) return false;

    final textEdits = WorkspaceEdit([
      for (final entry in texts.entries)
        WorkspaceDocumentEdit(
          uri: Uri.file(entry.key).toString(),
          version: versions[_workbench._canonicalPath(entry.key)]?.version,
          edits: _deduplicateTypeScriptMoveEdits(entry.value),
        ),
    ]);
    final resources = [
      for (final move in moves)
        WorkspaceResourceEdit(
          operation: WorkspaceResourceOperation.rename,
          uri: Uri.file(move.source).toString(),
          newUri: Uri.file(move.destination).toString(),
          overwrite: replacements[move.destination] != null,
        ),
    ];
    final update = markdownChanges ? '链接' : '导入路径';
    final applied = prompt
        ? await _workbench.reviewWorkspaceEdit(
            textEdits,
            isCurrent: current,
            afterTextOperations: resources,
            title: moves.length == 1
                ? '移动 ${p.basename(moves.single.source)} 并更新$update'
                : '移动 ${moves.length} 项资源并更新$update',
          )
        : await _workbench._reviewWorkspaceResourceEdit(
            WorkspaceEdit.ordered([...textEdits.orderedChanges, ...resources]),
            isCurrent: current,
            confirm: false,
          );
    if (applied && _available) {
      _workbench._typeScriptExplorerMoveUndo =
          _workbench._workspaceResourceHistory.lastOrNull?.key;
      _workbench._preferExplorerMoveUndo = true;
      _workbench._treeFocusNode.requestFocus();
      _workbench._syncCommandContext();
    }
    return true;
  }

  List<WorkspaceTextEdit> _deduplicateTypeScriptMoveEdits(
    List<WorkspaceTextEdit> edits,
  ) {
    final seen = <(int, int, int, int, String)>{};
    return [
      for (final edit in edits)
        if (seen.add((
          edit.range.start.line,
          edit.range.start.character,
          edit.range.end.line,
          edit.range.end.character,
          edit.newText,
        )))
          edit,
    ];
  }

  List<WorkspaceDocumentEdit>? _fileMoveChanges(
    Object? body,
    _ExplorerMove move,
    _LocationVersions versions,
  ) {
    final changes = typeScriptFileRenameEdits(body);
    if (changes == null) return null;
    final results = <WorkspaceDocumentEdit>[];
    for (final entry in changes.entries) {
      final raw = p.normalize(entry.key);
      // The transaction applies text edits before relocating the resource.
      final existing = _workbench._relocatedExplorerPath(
            (source: move.destination, destination: move.source),
            true,
            raw,
          ) ??
          raw;
      final file = _workbench._typeScriptEditPath(existing);
      if (file == null) return null;
      results.add(WorkspaceDocumentEdit(
        uri: Uri.file(file).toString(),
        version: versions[_workbench._canonicalPath(file)]?.version,
        edits: [
          for (final edit in entry.value)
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
    return results;
  }
}
