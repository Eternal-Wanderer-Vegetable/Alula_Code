part of 'git_cli.dart';

enum GitMergeOutcome { current, fastForward, merged, conflicts }

extension GitMergeBranch on GitCli {
  Future<GitMergeOutcome> mergeReference(
      GitReferenceCatalog catalog, GitRefChoice item,
      {required bool Function() current}) async {
    final head = catalog.head;
    if (!current() || root != catalog.root || !catalog.rows.contains(item)) {
      throw GitError('请选择当前仓库中的分支或标签。');
    }
    if (head == null) throw GitError('当前仓库尚无提交，无法合并。');
    final reader = GitCommitDetails(this);
    try {
      if ((await operationState()).operation != null ||
          (await status(hideUntracked: true))
              .any((entry) => entry.isConflict)) {
        throw GitError('请先完成当前 Git 操作或解决已有冲突。');
      }
      await reader.validateReferences(catalog, [item]);
      final target = catalog._head.symbolic ?? 'HEAD';
      GitError? failure;
      try {
        await _git(
            ['merge', '--no-edit', '--no-overwrite-ignore', '--', item.ref.id],
            retryStamp: '$head\n$target\n${item.objectId}', current: current);
      } on GitError catch (error) {
        // A conflict also exits nonzero. Inspect the resulting index and
        // operation head before choosing between a conflict and a failure.
        failure = error;
      }
      if (!current()) throw GitError('仓库已切换，请刷新后核对合并结果。');
      final after = await readStatus(hideUntracked: true);
      final selected = await _git(
          ['rev-parse', '--verify', '--quiet', item.ref.id],
          allowedExitCode: 1);
      final actual = after.head;
      if (actual == null ||
          after.branch != (catalog.branch ?? 'HEAD') ||
          selected.exitCode != 0 ||
          (selected.stdout as String).trim() != item.objectId) {
        throw GitError('合并期间分支或引用已变化，请刷新仓库检查。');
      }
      final tip = item.ref.tip;
      final conflicts = after.entries.any((entry) => entry.isConflict);
      final tracking = after.tracking;
      if (failure != null) {
        if (actual == head &&
            conflicts &&
            tracking.operation == GitInProgress.merge &&
            (tracking.operationHead == tip ||
                tracking.operationHead == item.objectId)) {
          return GitMergeOutcome.conflicts;
        }
        throw failure;
      }
      if (conflicts || tracking.operation != null) {
        throw GitError('合并尚未完成，请检查当前操作和冲突文件。');
      }
      return await _mergeOutcome(reader, head, tip, actual);
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '当前分支、引用或操作状态已变化，请重新选择。'
          : error.toString());
    } finally {
      reader.close();
    }
  }

  /// Ignore localized stdout. A successful command alone does not prove
  /// that the selected history is now part of HEAD (e.g. a squash).
  Future<GitMergeOutcome> _mergeOutcome(
      GitCommitDetails reader, String head, String tip, String actual) async {
    if (actual == head || actual == tip) {
      final result = await _git(['merge-base', head, tip], allowedExitCode: 1);
      final base = (result.stdout as String).trim();
      if (actual == head && base == tip) return GitMergeOutcome.current;
      if (actual == tip && base == head) return GitMergeOutcome.fastForward;
    } else {
      final parents = (await reader.read(actual)).parents;
      if (parents.length == 2 && parents[0] == head && parents[1] == tip) {
        return GitMergeOutcome.merged;
      }
    }
    throw GitError('合并后的提交关系与选择不一致，请刷新仓库检查。');
  }
}
