part of 'workbench_page.dart';

/// Bind the inputs to the shared P04 session, not to the active SCM selection.
/// A split view sees the same frozen stages. The weak key follows disposal
/// of the session, including document close and workspace replacement.
final _gitMergeBindings = Expando<_GitMergeBinding>();

final class _GitMergeBinding {
  const _GitMergeBinding(this.snapshot, this.migration);

  final GitMergeSnapshot snapshot;
  final bool migration;

  GitMergeStage get left => migration ? snapshot.ours : snapshot.input1;
  GitMergeStage get right => migration ? snapshot.theirs : snapshot.input2;
  String get leftTitle => migration ? 'Workspace' : left.title;
  String get rightTitle => migration ? 'Worktree' : right.title;
  String get leftDetail => (left.commit ?? left.id).substring(0, 7);
  String get rightDetail => (right.commit ?? right.id).substring(0, 7);
}

_GitMergeBinding? _gitMergeBinding(MergeResultSession? session) =>
    session == null || session.isDisposed ? null : _gitMergeBindings[session];

// The document decoder owns the on-disk BOM, encoding and line ending.
String _mergeDocumentText(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

extension _GitMergeEditors on _WorkbenchPageState {
  bool _gitMergeInChanges(OpenDoc? doc) {
    final snapshot = _gitMergeBinding(doc?.mergeResultSession)?.snapshot;
    if (snapshot == null ||
        doc?.path == null ||
        !_pathsEqual(doc!.path!, snapshot.resultPath) ||
        !_gitSelection.open.contains(snapshot.root)) {
      return false;
    }
    final status = _gitStatuses[snapshot.root] ??
        (_gitSnapshot?.root == snapshot.root ? _gitSnapshot : null);
    return status?.entries
            .any((e) => e.isConflict && e.path == snapshot.path) ==
        true;
  }

  List<int> _savedMergeBytes(OpenDoc doc) {
    final options = doc.savedFileOptions;
    if (options.encoding != TextEncoding.utf8) {
      throw GitError('合并结果需要使用 UTF-8 保存才能暂存。');
    }
    final text = _mergeDocumentText(doc.doc.resync().content);
    final content = options.lineEnding == TextLineEnding.crlf
        ? text.replaceAll('\n', '\r\n')
        : text;
    return utf8.encode(options.bom ? '\ufeff$content' : content);
  }

  bool _gitMergeRootCurrent(String root, int workspace) =>
      mounted &&
      !_disposing &&
      !_closingWorkbenchWindow &&
      workspace == _quickOpenWorkspaceGeneration &&
      _gitSelection.open.contains(root) &&
      _currentExplorerSettings.workspaceTrusted &&
      _gitEnabled(root);

  Future<GitStatusSnapshot?> _refreshGitMerge(
      String root, int workspace) async {
    if (!_gitMergeRootCurrent(root, workspace)) return null;
    try {
      final fresh = await _gitStatuses.refresh(root);
      if (fresh == null || !_gitMergeRootCurrent(root, workspace)) return null;
      _acceptGitStatus(fresh);
      return fresh;
    } on Object catch (error) {
      if (_gitMergeRootCurrent(root, workspace)) _gitStatusError(root, error);
      return null;
    }
  }

  Future<void> _stageGitMerge(GitMergeSnapshot snapshot, List<int> bytes,
      int workspace, int unresolved) async {
    final root = snapshot.root;
    bool current() => _gitMergeRootCurrent(root, workspace);
    if (!current()) return;
    final git = _timelineGitForDirectory(root);
    final name = gitDisplayName(snapshot.path);
    try {
      final acquired = _gitWrites.add(root);
      GitStatusSnapshot? fresh;
      try {
        if (!acquired) throw GitError('仓库正在写入，请稍后重试。');
        await git.completeMerge(snapshot, savedBytes: bytes, current: current);
      } finally {
        if (acquired) _gitWrites.remove(root);
        fresh = await _refreshGitMerge(root, workspace);
      }
      if (!current()) return;
      if (fresh == null ||
          fresh.entries.any((entry) =>
              entry.path == snapshot.path &&
              (entry.isConflict || entry.hasUnstagedChanges))) {
        throw GitError('无法确认合并结果的最新状态，请刷新仓库。');
      }
      final remaining = fresh.entries.where((e) => e.isConflict).length;
      if (_gitSelection.active != root) await _selectGitRepository(root);
      if (!current()) return;
      await _commands.execute('workbench.view.scm');
      if (!current()) return;
      final warning = unresolved == 0 ? '' : '，保留 $unresolved 个未决块';
      _notifications.notify(
        severity: WorkbenchNotificationSeverity.info,
        message: '已暂存 $name$warning，仓库剩余 $remaining 个冲突文件。',
        source: '源代码管理',
        sourceId: 'alula.git',
      );
    } on Object catch (error) {
      if (current()) {
        _notifyGitOperationFailure(git, '结果已保存，未能确认暂存 $name', error);
      }
    }
  }

  bool _showGitMergeAction(OpenDoc doc) {
    if (doc.mergeResultSession != null ||
        doc.path == null ||
        !_gitReady ||
        doc.doc.readOnly ||
        _markersFor(doc).blocks.isEmpty) {
      return false;
    }
    final path = doc.path!;
    final root = _gitRepositories.ownerOf(path);
    if (root == null) return false;
    final relative = p.relative(path, from: root).replaceAll(p.separator, '/');
    return _gitStatuses[root]
            ?.entries
            .any((e) => e.isConflict && p.equals(e.path, relative)) ==
        true;
  }

  Future<void> _gitMergeCommand(Object? argument,
      {bool migration = false}) async {
    final path = switch (argument) {
      Uri uri => _mergeEditorLocalPath(uri),
      null => _active?.path,
      _ => null,
    };
    if (path == null || _core == null || !_gitReady) return;
    final root = _gitRepositories.ownerOf(path);
    if (root == null ||
        !_gitSelection.open.contains(root) ||
        !p.isWithin(root, path)) {
      return;
    }
    final git = _git?.root == root ? _git! : _timelineGitForDirectory(root);
    final relative = p.relative(path, from: root).replaceAll(p.separator, '/');
    final generation = ++_gitDiffGeneration;
    await _openGitMergeEditor(git, relative,
        migration: migration, current: () => generation == _gitDiffGeneration);
  }

  Future<void> _openGitMergeEditor(
    GitCli git,
    String path, {
    required bool Function() current,
    bool migration = false,
    bool preserveFocus = false,
  }) async {
    final workspace = _quickOpenWorkspaceGeneration;
    final core = _core;
    if (core == null) return;
    final previousFocus = FocusManager.instance.primaryFocus;
    bool live() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        workspace == _quickOpenWorkspaceGeneration &&
        _gitSelection.open.contains(git.root) &&
        current();
    try {
      final snapshot = await git.mergeSnapshot(path);
      if (!live()) return;
      final target = snapshot.resultPath;
      final existing = _findOpenDocumentByPath(target);
      final session = existing?.mergeResultSession;
      if (session != null && !session.isDisposed) {
        final binding = _gitMergeBinding(session);
        if (binding == null ||
            !await git.isMergeSnapshotCurrent(binding.snapshot)) {
          throw GitError('Git 索引已变化或结果已绑定到另一会话，请先关闭原合并编辑器。');
        }
        if (!live() || session.isDisposed) return;
        await _openFileByPath(target, openInModal: false);
        return;
      }
      if (existing != null && !_gitMergeResultReady(existing)) {
        throw GitError('结果文档有未保存修改或正在编辑，请先保存或还原。');
      }
      final result = _mergeDocumentText(snapshot.resultText);
      await _openFileByPath(target,
          expectedContent: result,
          openInModal: false,
          pinPreview: true,
          targetForOpen: (_) => live() ? _focused : null);
      if (!live()) return;
      final doc = _findOpenDocumentByPath(target);
      if (doc == null) return;
      if (!await git.isMergeSnapshotCurrent(snapshot)) {
        throw GitError('Git 索引已变化，请重新打开合并编辑器。');
      }
      if (!live() || doc._shared.closed) return;
      if (!_gitMergeResultReady(doc) ||
          doc.mergeResultSession != null ||
          doc.path == null ||
          !_pathsEqual(doc.path!, target) ||
          doc.doc.resync().content != result) {
        throw GitError('结果文件在打开期间发生变化，未替换当前文档。');
      }
      final binding = _GitMergeBinding(snapshot, migration);
      final merge = MergeResultSession.open(
        mergeApi: core.merge,
        resultDocument: doc.doc,
        base: _mergeDocumentText(snapshot.base?.text ?? ''),
        input1: _mergeDocumentText(binding.left.text),
        input2: _mergeDocumentText(binding.right.text),
        currentMarkerSide: binding.left.stage == 2
            ? AlulaMergeSide.input1
            : AlulaMergeSide.input2,
      );
      _gitMergeBindings[merge] = binding;
      doc.mergeResultSession = merge;
      _clearMergeEditorOpenStatus();
      _syncCommandContext();
      if (preserveFocus && previousFocus?.context?.mounted == true) {
        previousFocus?.requestFocus();
      }
    } on Object catch (error) {
      if (!live()) return;
      final reason = switch (error) {
        GitError e => e.message,
        MergeResultSessionException _ => '结果文本与索引中的三方版本不匹配，请使用文本编辑器。',
        _ => '无法安全读取冲突版本，请刷新仓库后重试。',
      };
      _showMergeEditorOpenError('无法打开三方合并。$reason');
    }
  }

  bool _gitMergeResultReady(OpenDoc doc) =>
      !doc.isDirty &&
      !doc.doc.readOnly &&
      !doc._shared.closed &&
      doc._shared.pendingSave == null &&
      doc.diskState == DiskDocumentState.current &&
      !_viewsOf(doc).any((view) =>
          view._splitEditor != null ||
          view.inputWindow.pendingText != null ||
          view.inputWindow.hasComposition);

  Future<bool> _validateGitMergeSave(OpenDoc doc, String target,
      _GitMergeBinding binding, bool Function() canSave) async {
    final snapshot = binding.snapshot;
    final version = doc.doc.version;
    final root = snapshot.root;
    final valid = _pathsEqual(snapshot.resultPath, target) &&
        _gitSelection.open.contains(root) &&
        !_gitWrites.contains(root) &&
        await _timelineGitForDirectory(root).isMergeSnapshotCurrent(snapshot);
    if (!canSave() ||
        doc.doc.version != version ||
        binding != _gitMergeBinding(doc.mergeResultSession)) {
      return false;
    }
    if (!valid ||
        _gitWrites.contains(root) ||
        !_gitSelection.open.contains(root)) {
      _showMergeEditorOpenError('Git 索引已变化或无法核对结果路径，未保存合并结果。请保留本地修改并重新打开。');
      return false;
    }
    // A successful index check cannot authorize overwriting an external edit.
    try {
      final disk = _readDiskDocument(doc.doc.core, target,
          preferredEncoding: doc.savedFileOptions.encoding);
      if (doc.doc.savepointMatches(disk.content) &&
          disk.options == doc.savedFileOptions) {
        return true;
      }
    } on Object {
      // Treat a missing or unreadable file exactly like an external edit.
    }
    _showMergeEditorOpenError('合并结果文件已在磁盘上变化，未覆盖文件。');
    return false;
  }
}
