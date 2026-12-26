part of 'git_cli.dart';

enum GitCherryPickOutcome { completed, conflicts, empty }

extension GitCherryPick on GitCli {
  static String? validateHash(String hash) =>
      RegExp(r'^[0-9a-fA-F]{4,64}$').hasMatch(hash)
          ? null
          : '请输入 4 到 64 位十六进制提交 ID。';

  /// Ask the object database for all matches. Normal revision resolution
  /// would also accept a namesake branch or silently peel a tag.
  Future<String> _resolvePick(String hash) async {
    final invalid = validateHash(hash);
    if (invalid != null) throw GitError(invalid);
    final prefix = hash.toLowerCase();
    final matches = await _git(['rev-parse', '--disambiguate=$prefix']);
    final id = (matches.stdout as String).trim();
    if (!GitGraphHistory._oid.hasMatch(id) || !id.startsWith(prefix)) {
      throw GitError('提交不存在或缩写不唯一，请核对完整提交 ID。');
    }
    final type = await _git(['cat-file', '-t', id]);
    if ((type.stdout as String).trim() != 'commit') {
      throw GitError('请选择提交对象。');
    }
    return id;
  }

  Future<GitCherryPickOutcome> cherryPick(
    String hash, {
    required String expectedHead,
    required String expectedBranch,
    required bool Function() current,
  }) async {
    if (!current() || !GitGraphHistory._oid.hasMatch(expectedHead)) {
      throw GitError('请重新选择已有提交的仓库。');
    }
    final reader = GitCommitDetails(this);
    try {
      final id = await _resolvePick(hash);
      if ((await reader.read(id)).parents.length > 1) {
        throw GitError('拣选合并提交需要指定主线，请选择普通提交。');
      }
      final before = await readStatus(hideUntracked: true);
      if (before.head != expectedHead || before.branch != expectedBranch) {
        throw GitError('分支或当前提交已变化，请重新选择。');
      }
      if (before.tracking.operation != null ||
          before.tracking.rebasePending ||
          before.entries.any((e) => e.isConflict || e.hasStagedChanges)) {
        throw GitError('请先完成当前 Git 操作或处理暂存的更改。');
      }
      final target =
          expectedBranch == 'HEAD' ? 'HEAD' : 'refs/heads/$expectedBranch';
      var dispatched = false;
      GitError? failure;
      try {
        await _git(['cherry-pick', id],
            retryStamp: '$expectedHead\n$target\n$id',
            current: () => dispatched = current());
      } on GitError catch (error) {
        if (!dispatched) rethrow;
        failure = error;
      }
      final after = await readStatus(hideUntracked: true);
      final active = after.tracking;
      final head = after.head;
      if (after.branch != expectedBranch ||
          head == null ||
          active.rebasePending) {
        throw GitError('拣选期间仓库状态已变化，请刷新后检查。');
      }
      if (failure != null) {
        if (head != expectedHead ||
            !active.cherryPicking ||
            active.operationHead != id) {
          throw failure;
        }
        if (after.entries.any((e) => e.isConflict)) {
          return GitCherryPickOutcome.conflicts;
        }
        // A hook or a failed commit may also leave CHERRY_PICK_HEAD.
        // Only the explicit empty-pick diagnostic authorizes cleanup.
        if (failure.diagnostic != 'cherryPickEmpty' ||
            !_unchangedPick(before, after)) {
          throw failure;
        }
        await abortOperation(GitInProgress.cherryPick,
            expectedHead: id, current: current);
        final finalState = await readStatus(hideUntracked: true);
        if (!_unchangedPick(before, finalState) ||
            finalState.tracking.operation != null) {
          throw GitError('无法确认空拣选已中止，请检查仓库状态。');
        }
        return GitCherryPickOutcome.empty;
      }
      if (head == expectedHead ||
          active.operation != null ||
          after.entries.any((e) => e.isConflict || e.hasStagedChanges)) {
        throw GitError('无法确认拣选已完成，请检查当前提交和暂存区。');
      }
      final parents = (await reader.read(head)).parents;
      if (parents.length != 1 || parents.single != expectedHead) {
        throw GitError('拣选后的父提交与预期不符，请检查提交历史。');
      }
      return GitCherryPickOutcome.completed;
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '分支、提交或操作状态已变化，请重新选择。'
          : error.toString());
    } finally {
      reader.close();
    }
  }

  bool _unchangedPick(GitStatusData before, GitStatusData after) {
    if (after.head != before.head ||
        after.branch != before.branch ||
        after.tracking.rebasePending ||
        after.entries.length != before.entries.length) {
      return false;
    }
    final original = {
      for (final e in before.entries) (e.path, e.origPath, e.x, e.y)
    };
    return after.entries.every((e) =>
        !e.hasStagedChanges &&
        !e.isConflict &&
        original.contains((e.path, e.origPath, e.x, e.y)));
  }
}
