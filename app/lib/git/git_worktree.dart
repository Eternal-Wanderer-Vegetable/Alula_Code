part of 'git_cli.dart';

/// The branch of a linked worktree is independent of the source HEAD.
/// Porcelain -z preserves paths containing spaces, quotes or newlines.
class GitWorktree {
  const GitWorktree._(
      this.path, this.head, this.branch, this.locked, this.prunable);
  final String path;
  final String? head, branch;
  final bool locked, prunable;

  static List<GitWorktree> _parse(String raw) {
    Never invalid() => throw GitError('无法完整读取工作树列表。');
    if (raw.length > 4 * 1024 * 1024 || !raw.endsWith('\x00\x00')) invalid();
    final rows = <GitWorktree>[];
    for (final block in raw.split('\x00\x00')) {
      if (block.isEmpty) continue;
      final fields = block.split('\x00');
      if (!fields.first.startsWith('worktree ') || rows.length >= 4096) {
        invalid();
      }
      final path = fields.first.substring('worktree '.length);
      if (!p.isAbsolute(path)) invalid();
      String? head, branch;
      var locked = false, prunable = false;
      for (final field in fields.skip(1)) {
        if (field.startsWith('HEAD ')) {
          head = field.substring(5);
          if (!GitGraphHistory._oid.hasMatch(head)) invalid();
        } else if (field.startsWith('branch refs/heads/')) {
          branch = field.substring('branch refs/heads/'.length);
        } else if (field == 'locked' || field.startsWith('locked ')) {
          locked = true;
        } else if (field == 'prunable' || field.startsWith('prunable ')) {
          prunable = true;
        }
      }
      if (head == null && !fields.contains('bare')) invalid();
      rows.add(
          GitWorktree._(p.normalize(path), head, branch, locked, prunable));
    }
    if (rows.isEmpty) invalid();
    return List.unmodifiable(rows);
  }
}

String gitWorktreeName(String name, String prefix) {
  final base = name.startsWith(prefix) ? name.substring(prefix.length) : name;
  final leaf = base.replaceAll('/', '-');
  return leaf.isEmpty || leaf == '.' || leaf == '..' ? 'worktree' : leaf;
}

Future<void> validateGitWorktreeDestination(
    String path, Iterable<GitWorktree> existing) async {
  if (!p.isAbsolute(path) ||
      p.equals(path, p.rootPrefix(path)) ||
      p.split(path).any((s) => s == '..' || s.toLowerCase() == '.git') ||
      path.codeUnits.any((unit) => unit < 32 || unit == 127)) {
    throw GitError('请输入工作树的完整目录路径，不能使用 Git 元数据目录。');
  }
  if (existing.any((row) => p.equals(row.path, path))) {
    throw GitError('此目录已关联工作树，请选择其他目录。');
  }
  try {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return;
    if (type != FileSystemEntityType.directory ||
        !await Directory(path).list(followLinks: false).isEmpty) {
      throw GitError('目标必须是空目录或尚不存在的目录。');
    }
  } on FileSystemException {
    throw GitError('无法检查目标目录，请确认路径和访问权限。');
  }
}

extension GitWorktreeCreation on GitCli {
  Future<List<GitWorktree>> listWorktrees() async {
    final result = await _git(['worktree', 'list', '--porcelain', '-z']);
    return GitWorktree._parse(result.stdout as String);
  }

  Future<String> _commonDirectory() async {
    final result = await _git(['rev-parse', '--git-common-dir']);
    final dir = (result.stdout as String).replaceFirst(RegExp(r'\r?\n$'), '');
    if (dir.isEmpty) throw GitError('无法读取 Git 公共目录。');
    return p.normalize(p.join(root, dir));
  }

  // Registration can outlive the directory, even after the same path
  // has been reused by a different repository.
  Future<bool> ownsWorktree(GitCli target) async {
    if (!await Directory(target.root).exists()) return false;
    final top = await target.worktreeRoot();
    if (top == null || !p.equals(top, target.root)) return false;
    if (p.equals(root, target.root)) return true;
    return FileSystemEntity.identical(
        await _commonDirectory(), await target._commonDirectory());
  }

  Future<GitWorktree> resolveWorktree(GitCli target) async {
    final rows = await listWorktrees();
    final row = rows.where((r) => p.equals(r.path, target.root)).firstOrNull;
    if (row == null ||
        row.prunable ||
        row.head == null ||
        !await ownsWorktree(target)) {
      throw GitError('此工作树已移除或不再属于当前仓库，请刷新工作树列表。');
    }
    return row;
  }

  Future<GitWorktree> createWorktree(String path, GitBranchStart start,
      {String? branch, required bool Function() current}) async {
    final catalog = start.catalog, source = start.source;
    final tip = source?.ref.tip ?? catalog.head;
    if (!current() ||
        catalog.root != root ||
        (source == null) != (branch != null) ||
        tip == null ||
        !GitGraphHistory._oid.hasMatch(tip)) {
      throw GitError('工作树起点无效，请重新选择。');
    }
    final local =
        branch ?? (source?.kind == GitRefKind.local ? source!.name : null);
    if (local != null) await checkBranchName(local);
    final existing = await listWorktrees();
    if (local != null && existing.any((row) => row.branch == local)) {
      throw GitError('所选分支已在其他工作树或当前仓库中检出。');
    }
    await validateGitWorktreeDestination(path, existing);
    final reader = GitCommitDetails(this);
    try {
      if (branch != null) {
        final refs = await reader.comparisonRefs();
        const heads = 'refs/heads/';
        final conflict = gitBranchConflict(
            refs
                .where((r) => r.id.startsWith(heads))
                .map((r) => r.id.substring(heads.length)),
            branch);
        if (conflict != null) throw GitError(conflict);
      }
      await reader.validateReferences(catalog, [if (source != null) source]);
    } finally {
      reader.close();
    }
    if (!current()) throw GitError('仓库已变化，请重新选择。');
    try {
      await _git([
        'worktree',
        'add',
        if (branch != null) ...['-b', branch] else if (local == null)
          '--detach',
        '--',
        p.normalize(path),
        if (branch == null && local != null) local else tip,
      ], retryStamp: tip, current: current);
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '仓库、起点或目录已变化，请重新选择。'
          : '无法确认创建结果，请检查工作树列表和目标目录。');
    } on GitError {
      throw GitError('创建工作树失败，请核对目录、分支占用、钩子和仓库状态。');
    }

    // Do not report success for a hook failure or a partially registered tree.
    final rows = await listWorktrees();
    for (final row in rows) {
      if (row.head != tip || row.branch != local || row.prunable) continue;
      if ((p.equals(row.path, path) ||
              await FileSystemEntity.identical(row.path, path)) &&
          await File(p.join(path, '.git')).exists()) {
        return row;
      }
    }
    throw GitError('工作树关联与预期不符，请检查目标目录和仓库状态。');
  }
}
