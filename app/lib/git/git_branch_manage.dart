part of 'git_cli.dart';

typedef GitBranchTarget = ({GitReferenceCatalog catalog, GitRefChoice item});
typedef GitGraphBranch = ({String root, String id, String ref});

extension GitBranchManagement on GitCli {
  void _requireLocal(
      GitReferenceCatalog catalog, GitRefChoice item, bool Function() current) {
    if (!current() ||
        catalog.root != root ||
        item.kind != GitRefKind.local ||
        !catalog.rows.contains(item)) {
      throw GitError('请选择当前仓库中的本地分支。');
    }
  }

  Future<void> _checkBranchUse(GitReferenceCatalog catalog, GitRefChoice item,
      bool Function() current) async {
    final result =
        await _git(['worktree', 'list', '--porcelain', '-z'], current: current);
    final uses = (result.stdout as String)
        .split('\x00')
        .where((line) => line == 'branch ${item.ref.id}')
        .length;
    if (uses > (catalog.isCurrent(item) ? 1 : 0)) {
      throw GitError('分支“${item.name}”已被其他工作树占用，请先在该工作树切换分支。');
    }
  }

  Future<void> renameBranch(
      GitReferenceCatalog catalog, GitRefChoice item, String name,
      {required bool Function() current}) async {
    _requireLocal(catalog, item, current);
    if (!catalog.isCurrent(item)) throw GitError('只能重命名当前本地分支。');
    await checkBranchName(name);
    final reader = GitCommitDetails(this);
    try {
      final refs = await reader.comparisonRefs();
      final heads = GitRefKind.local.prefix;
      final error = gitBranchConflict(
          refs
              .where((r) => r.id.startsWith(heads))
              .map((r) => r.id.substring(heads.length)),
          name);
      if (error != null) throw GitError(error);
      await _checkBranchUse(catalog, item, current);
      await reader.validateReferences(catalog, [item]);
      await _git(['branch', '-m', '--', item.name, name], current: current);
      final renamed = (await reader.comparisonRefs())
          .where((r) => r.id == '$heads$name')
          .firstOrNull;
      final actual =
          await _git(['symbolic-ref', '--quiet', 'HEAD'], allowedExitCode: 1);
      if ((actual.stdout as String).trim() != '$heads$name' ||
          renamed?.tip != item.ref.tip ||
          renamed?.upstream != item.ref.upstream) {
        throw GitError('重命名后当前分支、提交或跟踪配置与预期不符，请刷新仓库检查。');
      }
    } finally {
      reader.close();
    }
  }

  Future<bool> deleteBranch(GitReferenceCatalog catalog, GitRefChoice item,
      {required bool Function() current,
      required Future<bool> Function() confirmUnmerged}) async {
    _requireLocal(catalog, item, current);
    if (item.name == catalog.branch) {
      throw GitError('不能删除当前分支，请先切换到其他分支。');
    }
    final reader = GitCommitDetails(this);
    Future<void> remove(String mode) async {
      _requireLocal(catalog, item, current);
      await _checkBranchUse(catalog, item, current);
      await reader.validateReferences(catalog, [item]);
      await _git(['branch', mode, '--', item.name], current: current);
    }

    try {
      try {
        await remove('-d');
      } on GitError catch (error) {
        // Git itself decides mergedness (including the configured upstream).
        // Revalidate the selected tip after the user answers the dialog.
        if (error.diagnostic != 'branchNotFullyMerged' || !current()) rethrow;
        if (!await confirmUnmerged()) return false;
        await remove('-D');
      }
      if ((await reader.comparisonRefs()).any((ref) => ref.id == item.ref.id)) {
        throw GitError('分支仍然存在，请刷新仓库检查。');
      }
      return true;
    } finally {
      reader.close();
    }
  }
}
