part of 'git_cli.dart';

/// Opaque authorization for one target and one choice of ordinary/forced
/// removal. Only the supervisor can issue and revalidate a receipt.
class GitWorktreeRemoval {
  GitWorktreeRemoval._(
      this._owner, this._target, this.row, this.changes, this._receipt);
  final GitCli _owner, _target;
  final GitWorktree row;
  final List<String> changes;
  final String _receipt;
  bool get dirty => changes.isNotEmpty;
}

extension GitWorktreeRemovalCommands on GitCli {
  Future<GitWorktree> _removalTarget(GitCli target) async {
    final rows = await listWorktrees();
    if (!p.equals(rows.first.path, root) || p.equals(target.root, root)) {
      throw GitError('无法移除主工作树，请从主仓库选择附加工作树。');
    }
    final row =
        rows.skip(1).where((r) => p.equals(r.path, target.root)).singleOrNull;
    if (row == null || row.head == null || row.prunable) {
      throw GitError('工作树已失效或不属于此仓库，请刷新列表。');
    }
    if (row.locked) throw GitError('此工作树已锁定，无法移除。');
    if (rows.any((r) => p.isWithin(row.path, r.path)) ||
        !await ownsWorktree(target)) {
      throw GitError('工作树包含其他工作树或仓库登记已变化，无法移除。');
    }
    return row;
  }

  Future<GitWorktreeRemoval> planWorktreeRemoval(GitCli target) async {
    final row = await _removalTarget(target);
    String? receipt;
    final result = await target._git([
      'status',
      '--porcelain=v1',
      '-z',
      '--untracked-files=all',
      '--ignored=matching',
      '--no-renames',
      '--ignore-submodules=none',
    ], onReceipt: (stamp) => receipt = stamp);
    final raw = result.stdout as String;
    if ((raw.isNotEmpty && !raw.endsWith('\x00')) || raw.contains('\ufffd')) {
      throw GitError('无法完整读取工作树状态。');
    }
    final paths = raw.split('\x00')..removeLast();
    if (paths.length > 4096) throw GitError('工作树更改超过 4096 项，请先处理后再移除。');
    for (final path in paths) {
      if (path.startsWith('!! ')) {
        throw GitError('工作树包含忽略项，请先移走这些内容再移除工作树。');
      }
      if (path.length < 4 ||
          path[2] != ' ' ||
          path.endsWith('/') ||
          path.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
        throw GitError('工作树存在无法安全移除的路径或嵌套仓库。');
      }
    }
    final stamp = receipt;
    if (stamp == null ||
        !stamp.startsWith(
            paths.isEmpty ? 'worktree-clean:' : 'worktree-dirty:')) {
      throw GitError('无法安全核对工作树，请检查冲突、链接、子模块和文件状态。');
    }
    return GitWorktreeRemoval._(
        this, target, row, List.unmodifiable(paths), stamp);
  }

  Future<void> removeWorktree(GitWorktreeRemoval plan,
      {required bool force, required bool Function() current}) async {
    if (!identical(plan._owner, this) || force != plan.dirty || !current()) {
      throw GitError('请重新选择工作树并确认是否移除。');
    }
    final row = await _removalTarget(plan._target);
    if (row.branch != plan.row.branch ||
        row.head != plan.row.head ||
        row.path != plan.row.path ||
        !current()) {
      throw GitError('工作树或分支已变化，请重新确认。');
    }
    try {
      await _git(['worktree', 'remove', if (force) '--force', '--', row.path],
          retryStamp: plan._receipt, current: current);
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '工作树内容或登记已变化，请重新确认。'
          : '无法确认移除结果，请检查工作树列表和目录。');
    } on GitError {
      throw GitError('移除工作树失败，请检查锁定、文件占用和未提交的更改。');
    }
    final remaining = await listWorktrees();
    if (remaining.any((r) => p.equals(r.path, row.path)) ||
        await FileSystemEntity.type(row.path, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw GitError('工作树登记或目录仍然存在，请检查移除结果。');
    }
  }
}
