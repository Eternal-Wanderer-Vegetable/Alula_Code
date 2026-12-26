part of 'git_cli.dart';

enum GitRebaseOutcome { completed, conflicts }

typedef _RebaseDestination = ({String onto, String original, String branch});

extension GitRebase on GitCli {
  Future<GitRebaseOutcome> rebaseReference(
      GitReferenceCatalog catalog, GitRefChoice item,
      {required bool Function() current}) async {
    final head = catalog.head;
    if (!current() ||
        catalog.root != root ||
        !catalog.rows.contains(item) ||
        item.kind == GitRefKind.tags ||
        head == null) {
      throw GitError('请选择已有提交的当前仓库中的本地分支或远程分支。');
    }
    final state = await operationState();
    if (state.operation != null || state.rebasePending) {
      throw GitError('请先完成当前 Git 操作。');
    }
    if ((await status(hideUntracked: true)).isNotEmpty) {
      throw GitError('请先提交或储藏已跟踪文件的更改，再开始变基。');
    }
    final reader = GitCommitDetails(this);
    try {
      await reader.validateReferences(catalog, [item]);
    } finally {
      reader.close();
    }
    final target = catalog._head.symbolic ?? 'HEAD';
    return _runRebase((
      onto: item.ref.tip,
      original: head,
      branch: catalog.branch ?? 'HEAD'
    ), '$head\n$target\n${item.objectId}', current, start: item);
  }

  Future<GitRebaseOutcome> rebaseContinueChecked({
    required String expectedHead,
    required bool Function() current,
  }) async {
    if (!current()) throw GitError('当前仓库已变化。');
    final state = await operationState();
    final destination = await _rebaseDestination();
    if (state.operation != GitInProgress.rebase ||
        state.head != expectedHead ||
        destination == null) {
      throw GitError('变基已结束或步骤已变化，请刷新仓库状态。');
    }
    if ((await status(hideUntracked: true)).any((entry) => entry.isConflict)) {
      throw GitError('请先解决并暂存当前步骤的冲突。');
    }
    return _runRebase(destination, expectedHead, current);
  }

  /// The original branch and onto commit survive a window restart. HEAD is
  /// detached during replay, so the checked-out branch cannot supply either.
  Future<_RebaseDestination?> _rebaseDestination() async {
    final dir = await _operationGitDir(await _linkedMetadata());
    if (dir == null) return null;
    final path = (await _rebaseDirectory(dir)).path;
    if (path == null) return null;
    final onto = await _readRebaseField(path, 'onto');
    final original = await _readRebaseField(path, 'orig-head');
    final name = await _readRebaseField(path, 'head-name', limit: 4096);
    const heads = 'refs/heads/';
    if (onto == null ||
        !GitGraphHistory._oid.hasMatch(onto) ||
        original == null ||
        !GitGraphHistory._oid.hasMatch(original) ||
        name == null ||
        name != 'detached HEAD' &&
            !(name.startsWith(heads) && GitGraphHistory._ref.hasMatch(name))) {
      return null;
    }
    return (
      onto: onto,
      original: original,
      branch: name == 'detached HEAD' ? 'HEAD' : name.substring(heads.length)
    );
  }

  Future<GitRebaseOutcome> _runRebase(
      _RebaseDestination destination, String stamp, bool Function() current,
      {GitRefChoice? start}) async {
    GitError? failure;
    var dispatched = false;
    try {
      await _git(
          start == null
              ? ['rebase', '--continue']
              : ['rebase', '--no-autostash', '--', start.ref.id],
          retryStamp: stamp,
          current: () => dispatched = current());
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '当前分支、目标或变基步骤已变化，请刷新仓库。'
          : error.toString());
    } on GitError catch (error) {
      // A later replayed commit can conflict even after this step succeeds.
      if (!dispatched) rethrow;
      failure = error;
    }
    final after = await readStatus(hideUntracked: true);
    final active = after.tracking;
    final conflicts = after.entries.any((entry) => entry.isConflict);
    if (start != null) {
      final selected = await _git(
          ['rev-parse', '--verify', '--quiet', start.ref.id],
          allowedExitCode: 1);
      if (selected.exitCode != 0 ||
          (selected.stdout as String).trim() != start.objectId) {
        throw GitError('变基目标已变化，请刷新仓库检查。');
      }
    }
    if (failure != null) {
      if (conflicts &&
          active.rebasing &&
          active.operationHead != null &&
          (start != null || active.operationHead != stamp) &&
          await _rebaseDestination() == destination) {
        return GitRebaseOutcome.conflicts;
      }
      throw failure;
    }
    final actual = after.head;
    if (actual == null ||
        after.branch != destination.branch ||
        conflicts ||
        active.rebasePending ||
        active.operation != null) {
      throw GitError('无法确认变基已完成，请核对当前分支和变基状态。');
    }
    final base = await _git(['merge-base', actual, destination.onto],
        allowedExitCode: 1);
    if ((base.stdout as String).trim() != destination.onto) {
      throw GitError('当前提交未包含所选变基目标，请检查提交历史。');
    }
    return GitRebaseOutcome.completed;
  }
}
