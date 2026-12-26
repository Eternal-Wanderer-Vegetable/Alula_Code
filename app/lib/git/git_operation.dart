part of 'git_cli.dart';

enum GitInProgress { merge, rebase, cherryPick }

typedef GitOperationState = ({
  GitInProgress? operation,
  String? head,
  String? rebaseMessage,
});

extension GitOperationCommands on GitCli {
  /// Re-read the worktree's own operation head, which can move while the
  /// checked-out branch and its HEAD stay unchanged.
  Future<GitOperationState> operationState() async =>
      _operationState(await _linkedMetadata());

  Future<String?> _operationGitDir(List<String> metadata) async {
    final marker = p.join(root, '.git');
    final type = await FileSystemEntity.type(marker, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      return Directory(marker).resolveSymbolicLinks();
    }
    // A linked worktree's gitfile can legitimately point outside the root.
    // Only Git's per-worktree directory owns the markers, never commondir.
    if (type != FileSystemEntityType.file || metadata.isEmpty) return null;
    final dir = metadata.first;
    if (await FileSystemEntity.type(dir, followLinks: false) !=
        FileSystemEntityType.directory) {
      return null;
    }
    final actual = await Directory(dir).resolveSymbolicLinks();
    return p.equals(actual, dir) ? actual : null;
  }

  Future<File?> _operationMarker(String dir, String name) async {
    final file = File(p.join(dir, name));
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    return p.equals(file.path, await file.resolveSymbolicLinks()) ? file : null;
  }

  Future<String?> _readOperationHead(File marker) async {
    // Only a single full object ID can authorize a write. Multiple merge
    // heads still indicate a merge in progress, with no actionable ID.
    final handle = await marker.open();
    try {
      final bytes = await handle.read(129);
      if (bytes.length > 128 || bytes.length != await handle.length()) {
        return null;
      }
      final id = String.fromCharCodes(bytes).trim();
      return GitGraphHistory._oid.hasMatch(id) ? id : null;
    } finally {
      await handle.close();
    }
  }

  Future<GitOperationState> _operationState(List<String> metadata) async {
    const none = (operation: null, head: null, rebaseMessage: null);
    try {
      final dir = await _operationGitDir(metadata);
      if (dir == null) return none;
      final rebase = await _operationMarker(dir, 'REBASE_HEAD');
      if (rebase != null) {
        for (final name in ['rebase-merge', 'rebase-apply']) {
          final state = p.join(dir, name);
          if (await FileSystemEntity.type(state, followLinks: false) !=
              FileSystemEntityType.directory) {
            continue;
          }
          final head = await _readOperationHead(rebase);
          if (head == null) break;
          final message = await _rebaseMessage(head);
          if (message == null) break;
          return (
            operation: GitInProgress.rebase,
            head: head,
            rebaseMessage: message
          );
        }
      }
      final merge = await _operationMarker(dir, 'MERGE_HEAD');
      final cherry = await _operationMarker(dir, 'CHERRY_PICK_HEAD');
      if (merge == null && cherry == null) return none;
      return (
        operation:
            merge != null ? GitInProgress.merge : GitInProgress.cherryPick,
        head: merge != null && cherry != null
            ? null
            : await _readOperationHead(merge ?? cherry!),
        rebaseMessage: null,
      );
    } on FileSystemException {
      return none;
    }
  }

  Future<String?> _rebaseMessage(String head) async {
    final details = GitCommitDetails(this);
    try {
      // Reject stale markers, non-commits, and failed or truncated reads.
      return (await details.read(head)).message;
    } on GitRunFailure catch (error) {
      if (error.status == 'cancelled') rethrow;
      return null;
    } on GitError {
      return null;
    } on FormatException {
      return null;
    } finally {
      details.close();
    }
  }

  Future<void> rebaseContinue({
    required String expectedHead,
    required bool Function() current,
  }) =>
      _runOperation(GitInProgress.rebase, expectedHead, current, abort: false);

  Future<void> abortOperation(
    GitInProgress operation, {
    required String expectedHead,
    required bool Function() current,
  }) =>
      _runOperation(operation, expectedHead, current, abort: true);

  Future<void> _runOperation(
      GitInProgress operation, String expectedHead, bool Function() current,
      {required bool abort}) async {
    if (!current() || !GitGraphHistory._oid.hasMatch(expectedHead)) {
      throw GitError('Git 操作已失效，请刷新仓库状态。');
    }
    final state = await operationState();
    if (state.operation != operation || state.head != expectedHead) {
      throw GitError('Git 操作已结束或目标已变化，请刷新仓库状态。');
    }
    final args = switch (operation) {
      GitInProgress.merge => ['merge', '--abort'],
      GitInProgress.cherryPick => ['cherry-pick', '--abort'],
      GitInProgress.rebase => ['rebase', abort ? '--abort' : '--continue'],
    };
    try {
      await _git(args, retryStamp: expectedHead, current: current);
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? 'Git 操作已结束或目标已变化，请刷新仓库状态。'
          : error.toString());
    }
  }
}
