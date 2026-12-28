part of 'git_cli.dart';

String normalizeGitBranchName(String input, String separator) {
  final name = input.trim().replaceFirst(RegExp(r'^-+'), '');
  if (name.isEmpty) return '';
  return name.replaceAll(
      RegExp(r'^\.|/\.|\.\.|~|\^|:|/$|\.lock$|\.lock/|\\|\*|\s|\.$|\[|\]$'),
      separator);
}

String? gitBranchConflict(Iterable<String> branches, String name) {
  String key(String text) =>
      Platform.isWindows || Platform.isMacOS ? text.toLowerCase() : text;
  final candidate = key(name);
  for (final branch in branches) {
    final other = key(branch);
    if (candidate == other) return '分支“$name”已存在，请更换名称。';
    if (other.startsWith('$candidate/') || candidate.startsWith('$other/')) {
      return '与已有分支的路径冲突，请更换名称。';
    }
  }
  return null;
}

typedef GitBranchStart = ({GitReferenceCatalog catalog, GitRefChoice? source});

/// Keep the branch and its immutable start point separate. A same-named
/// tag, remote branch or another worktree must not change the checkout.
extension GitBranchCreation on GitCli {
  Future<void> checkBranchName(String name) async {
    if (name.isEmpty ||
        name.startsWith('-') ||
        name.contains('@{') ||
        name.contains('\x00') ||
        utf8.encode(name).length > 4096) {
      throw GitError('分支名称无效，请修改后重试。');
    }
    try {
      final result = await _git(['check-ref-format', '--branch', name]);
      if ((result.stdout as String).trimRight() != name) {
        throw GitError('分支名称无效。');
      }
    } on GitError {
      throw GitError('Git 不接受此分支名称，请修改后重试。');
    }
  }

  Future<void> createBranch(String name, GitBranchStart start,
      {String? history, required bool Function() current}) async {
    final catalog = start.catalog;
    final source = start.source;
    final tip = history ?? source?.ref.tip ?? catalog.head;
    if (!current() ||
        catalog.root != root ||
        (history != null && source != null) ||
        tip == null ||
        !GitGraphHistory._oid.hasMatch(tip)) {
      throw GitError('创建分支的起点无效，请重新选择。');
    }
    await checkBranchName(name);
    final reader = GitCommitDetails(this);
    try {
      if (history != null) await reader.read(history);
      // checkout -b may update the index before failing to lock a ref
      // whose parent or child already exists. Recheck the live namespace.
      final refs = await reader.comparisonRefs();
      const prefix = 'refs/heads/';
      final conflict = gitBranchConflict(
          refs
              .where((r) => r.id.startsWith(prefix))
              .map((r) => r.id.substring(prefix.length)),
          name);
      if (conflict != null) throw GitError(conflict);
      await reader.validateReferences(catalog, [if (source != null) source]);
    } finally {
      reader.close();
    }
    if (!current()) throw GitError('仓库已变化，请重新选择起点。');
    try {
      await _git([
        'checkout',
        '-q',
        '-b',
        name,
        '--no-track',
        '--no-overwrite-ignore',
        tip,
        '--'
      ], current: current);
    } on GitError {
      throw GitError('创建分支失败。请检查分支是否重名、本地更改或钩子，并刷新仓库确认结果。');
    }
  }
}
