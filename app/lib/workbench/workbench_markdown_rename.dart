part of 'workbench_page.dart';

typedef _MarkdownMoveOptions = ({
  bool prompt,
  List<String> include,
  bool includeDirectories,
});

extension _WorkbenchMarkdownRename on _WorkbenchPageState {
  _MarkdownMoveOptions? get _markdownMoveOptions {
    final configuration =
        _currentExplorerSettings.configuration.forResource(null);
    const prefix = 'markdown.updateLinksOnFileMove.';
    final policy = configuration.getValue('${prefix}enabled');
    if (policy != 'prompt' && policy != 'always') return null;
    final include = configuration.getValue('${prefix}include');
    final includeDirectories =
        configuration.getValue('${prefix}enableForDirectories') == true;
    final patterns =
        include is List ? include.whereType<String>().toList() : <String>[];
    if (patterns.isEmpty && !includeDirectories) return null;
    return (
      prompt: policy == 'prompt',
      include: patterns,
      includeDirectories: includeDirectories,
    );
  }

  Future<List<WorkspaceDocumentEdit>?> _markdownFileMoveEdits(
    List<_ExplorerMove> moves,
    _MarkdownMoveOptions options,
    bool Function() isCurrent,
  ) async {
    final path = _workspaceRoot;
    if (path == null || !isCurrent()) return null;
    final root = (path: path, family: WorkspaceLspFamily.markdown);
    final previous = _languageSessions[root];
    final cancellation = Completer<void>();
    _WorkspaceLanguageSession? session;
    try {
      await _ensureLanguageService(null, explicitRoot: root, allowStart: true);
      session = _languageSessions[root];
      if (session == null || !isCurrent()) return null;
      if (!session.ready && !await session.starting) return null;
      if (!session.ready || !isCurrent()) return null;
      final request = session.requestDoc;
      final result = await request.core.lsp.planMarkdownFileMoves(
        request.id,
        jsonEncode({
          'files': [
            for (final move in moves)
              {
                'oldUri': Uri.file(move.source).toString(),
                'newUri': Uri.file(move.destination).toString(),
              },
          ],
          'include': options.include,
          'includeDirectories': options.includeDirectories,
        }),
        cancelSignal: cancellation.future,
      );
      if (!isCurrent() || result?['edit'] is! Map<String, Object?>) return null;
      final edit = WorkspaceEdit.fromLspJson(
        result!['edit'] as Map<String, Object?>,
      );
      return edit.hasResourceChanges ? null : edit.documents;
    } on AlulaException catch (error) {
      debugPrint('Markdown 链接更新失败：$error');
      return null;
    } on FormatException catch (error) {
      debugPrint('Markdown 链接编辑无效：$error');
      return null;
    } finally {
      cancellation.complete();
      if (previous == null &&
          session != null &&
          identical(_languageSessions[root], session) &&
          !_allDocs.any((doc) => _languageRootFor(doc) == root)) {
        _retireLanguageService(root);
      }
    }
  }
}
