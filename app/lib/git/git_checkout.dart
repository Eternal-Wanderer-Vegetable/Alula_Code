part of 'git_cli.dart';

typedef GitGraphCheckout = ({String root, String id, String? ref});

/// Retain both the chosen remote and the local branch we plan to switch
/// to. A tracking branch need not have the same name or commit as its remote.
class GitCheckout {
  GitCheckout._(
      this.catalog, this.source, this.local, this.tip, this.branch, this.track);
  final GitReferenceCatalog catalog;
  final GitRefChoice? source, local;
  final String tip;
  final String? branch;
  final bool track;

  factory GitCheckout.commit(GitReferenceCatalog catalog, String id) {
    if (!GitGraphHistory._oid.hasMatch(id)) throw GitError('请选择完整的提交 ID。');
    return GitCheckout._(catalog, null, null, id, null, false);
  }

  factory GitCheckout.reference(GitReferenceCatalog catalog, GitRefChoice item,
      {bool detached = false}) {
    if (!catalog.rows.contains(item)) throw GitError('引用选择已失效。');
    if (detached || item.kind == GitRefKind.tags) {
      return GitCheckout._(catalog, item, null, item.ref.tip, null, false);
    }
    if (item.kind == GitRefKind.local) {
      return GitCheckout._(catalog, item, item, item.ref.tip, item.name, false);
    }
    final locals = catalog.group(GitRefKind.local, alphabetical: true);
    final existing =
        locals.where((r) => r.ref.upstream == item.ref.id).firstOrNull;
    if (existing != null) {
      return GitCheckout._(
          catalog, item, existing, existing.ref.tip, existing.name, false);
    }
    final slash = item.name.indexOf('/');
    if (slash < 1) throw GitError('远端分支缺少远端名称。');
    final name = item.name.substring(slash + 1);
    final error = gitBranchConflict(locals.map((r) => r.name), name);
    if (error != null) throw GitError('$error 请从远端引用另建分支或选择游离检出。');
    return GitCheckout._(catalog, item, null, item.ref.tip, name, true);
  }

  factory GitCheckout.resolve(GitReferenceCatalog catalog, String name,
      {bool detached = false, String? expected}) {
    if (GitGraphHistory._oid.hasMatch(name) && expected == null) {
      return GitCheckout.commit(catalog, name);
    }
    final found = catalog.rows
        .where((item) =>
            name.startsWith('refs/') ? item.ref.id == name : item.name == name)
        .toList();
    if (found.length != 1 ||
        expected != null && found.single.ref.tip != expected) {
      throw GitError('引用已变化、缺失或重名，请从引用列表重新选择。');
    }
    return GitCheckout.reference(catalog, found.single, detached: detached);
  }
}

extension GitCheckoutAction on GitCli {
  Future<void> checkout(GitCheckout plan,
      {required bool Function() current}) async {
    final catalog = plan.catalog;
    final name = plan.branch;
    final source = plan.source;
    if (!current() || root != catalog.root) throw GitError('当前仓库已变化。');
    final reader = GitCommitDetails(this);
    try {
      if (source == null) await reader.read(plan.tip);
      if (name != null) {
        await checkBranchName(name);
        if (name != catalog.branch) {
          final list = await _git(['worktree', 'list', '--porcelain', '-z'],
              current: current);
          if ((list.stdout as String)
              .split('\x00')
              .contains('branch refs/heads/$name')) {
            throw GitError('分支“$name”已被其他工作树占用。请先在该工作树切换分支，或使用游离检出。');
          }
        }
        if (plan.track) {
          final refs = await reader.comparisonRefs();
          const heads = 'refs/heads/';
          final conflict = gitBranchConflict(
              refs
                  .where((r) => r.id.startsWith(heads))
                  .map((r) => r.id.substring(heads.length)),
              name);
          if (conflict != null ||
              refs.any((r) => r.upstream == source!.ref.id)) {
            throw GitError('跟踪关系或分支已变化，请重新选择。');
          }
        }
      }
      await reader.validateReferences(catalog,
          {if (source != null) source, if (plan.local != null) plan.local!});
    } finally {
      reader.close();
    }
    if (!current()) throw GitError('仓库已变化，请重新选择。');
    if (name == catalog.branch && plan.tip == catalog.head) return;
    try {
      await _git([
        'checkout',
        '-q',
        '--no-overwrite-ignore',
        if (name == null) ...[
          '--detach',
          plan.tip
        ] else if (plan.track) ...[
          '--track',
          '-b',
          name,
          source!.ref.id
        ] else ...[
          '--no-guess',
          name
        ],
        '--',
      ], current: current);
    } on GitError {
      throw GitError('检出失败。请检查本地更改是否会被覆盖、分支占用或跟踪设置，保留更改后再试。');
    }
    final actual =
        await _git(['symbolic-ref', '--quiet', 'HEAD'], allowedExitCode: 1);
    final symbolic =
        actual.exitCode == 0 ? (actual.stdout as String).trim() : null;
    if (symbolic != (name == null ? null : 'refs/heads/$name') ||
        await _headRevision() != plan.tip) {
      throw GitError('检出后分支或提交与选择不一致，请刷新仓库。');
    }
  }
}
