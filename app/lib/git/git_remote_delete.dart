part of 'git_cli.dart';

/// A confirmed deletion can address only one full ref in one push endpoint.
/// Keep the original tag object, even for an annotated tag pointing at a tag.
class GitRemoteDeletePlan {
  const GitRemoteDeletePlan._(
      this._catalog, this.remote, this.ref, this.objectId,
      [this.summary]);

  final GitRemoteCatalog _catalog;
  final GitRemote remote;
  final String ref, objectId;
  final GitRefSummary? summary;
  String get root => _catalog._root;
  bool get isTag => ref.startsWith('refs/tags/');
  String get name =>
      ref.substring((isTag ? GitRefKind.tags : GitRefKind.local).prefix.length);
}

const _remoteRefChanged = '远端引用已变化或已不存在，请刷新后重新选择。';

GitError _deletionError(Object error) {
  if (error is GitRunFailure) {
    return GitError(error.status == 'writeChanged'
        ? '远端配置、当前分支或跟踪引用已变化，请刷新后重新选择。'
        : error.toString());
  }
  final failure = error as GitError;
  final message = switch (failure.diagnostic) {
    'leaseRejected' => _remoteRefChanged,
    'hookRejected' => '远端钩子拒绝了删除请求，请检查分支或标签保护规则。',
    'pushRejected' || 'nonFastForward' => '远端拒绝了删除请求，请检查权限和保护规则。',
    _ => null,
  };
  return message == null
      ? failure
      : GitError(message, diagnostic: failure.diagnostic);
}

extension GitRemoteDelete on GitCli {
  String _deletionUrl(GitRemoteCatalog catalog, GitRemote remote, bool tags,
      bool Function() current) {
    if (!current() || catalog._root != root || catalog._stamp == null) {
      throw GitError('仓库或选择已变化，请重新选择远端。');
    }
    final url = catalog._pushTargets[remote];
    if (url == null || !tags && catalog._targets[remote] != url) {
      throw GitError('无法确认唯一的推送地址，请检查远端配置。');
    }
    return url;
  }

  /// Start from the local remote-tracking namespace without contacting every
  /// server. Reuse the reference picker ordering and omit the active upstream.
  Future<List<GitRemoteDeletePlan>> remoteBranchesForDeletion(
      GitRemoteCatalog catalog,
      {required bool Function() current,
      bool alphabetical = false}) async {
    if (!current() || root != catalog._root || catalog._stamp == null) {
      throw GitError('远端列表已变化，请刷新后重试。');
    }
    final reader = GitCommitDetails(this);
    try {
      final refs = await reader.referenceCatalog();
      if (!current()) throw GitError('仓库已切换，请重新选择。');
      final active = refs.rows.where(refs.isCurrent).firstOrNull;
      final rows = <GitRemoteDeletePlan>[];
      for (final item
          in refs.group(GitRefKind.remote, alphabetical: alphabetical)) {
        if (item.ref.target.isNotEmpty ||
            item.name == refs.branch ||
            item.ref.id == active?.ref.upstream) {
          continue;
        }
        final target = _pullUpstream(catalog, item.name);
        if (target == null ||
            !catalog.supportsPush(target.remote) ||
            catalog._targets[target.remote] !=
                catalog._pushTargets[target.remote]) {
          continue;
        }
        rows.add(GitRemoteDeletePlan._(catalog, target.remote,
            'refs/heads/${target.branch}', item.objectId, item.summary));
      }
      return List.unmodifiable(rows);
    } finally {
      reader.close();
    }
  }

  Future<List<GitRemoteDeletePlan>> remoteTagsForDeletion(
          GitRemoteCatalog catalog, GitRemote remote,
          {required bool Function() current}) =>
      _deleteCandidates(catalog, remote, tags: true, current: current);

  Future<void> verifyRemoteBranch(GitRemoteDeletePlan plan,
      {required bool Function() current}) async {
    if (plan.isTag) throw GitError('请选择远端分支。');
    final live = await _deleteCandidates(plan._catalog, plan.remote,
        tags: false, current: current);
    if (!live.any((r) => r.ref == plan.ref && r.objectId == plan.objectId)) {
      throw GitError(_remoteRefChanged, diagnostic: 'leaseRejected');
    }
  }

  Future<List<GitRemoteDeletePlan>> _deleteCandidates(
      GitRemoteCatalog catalog, GitRemote remote,
      {required bool tags, required bool Function() current}) async {
    final url = _deletionUrl(catalog, remote, tags, current);
    final ProcessResult result;
    try {
      result = await _git([
        'ls-remote',
        '--refs',
        tags ? '--tags' : '--heads',
        '--',
        remote.name,
        url
      ], retryStamp: catalog._stamp, current: current);
    } on GitRunFailure catch (error) {
      throw _deletionError(error);
    }
    if (!current()) throw GitError('仓库已切换，请重新选择。');
    final prefix = tags ? 'refs/tags/' : 'refs/heads/';
    final lines = const LineSplitter().convert(result.stdout as String);
    if (lines.length > 1024) throw GitError('远端引用超过 1024 个，未使用不完整的列表。');
    final seen = <String>{};
    final rows = <GitRemoteDeletePlan>[];
    for (final line in lines) {
      final fields = line.split('\t');
      if (fields.length != 2 ||
          !GitGraphHistory._oid.hasMatch(fields.first) ||
          RegExp(r'^0+$').hasMatch(fields.first) ||
          !fields.last.startsWith(prefix) ||
          !_remoteName(fields.last.substring(prefix.length)) ||
          !seen.add(fields.last)) {
        throw GitError('无法核对远端引用，请刷新后重试。');
      }
      rows.add(
          GitRemoteDeletePlan._(catalog, remote, fields.last, fields.first));
    }
    return List.unmodifiable(rows);
  }

  Future<void> deleteRemoteRef(GitRemoteDeletePlan plan,
      {required bool Function() current}) async {
    final url = _deletionUrl(plan._catalog, plan.remote, plan.isTag, current);
    final name = plan.remote.name;
    final stamp =
        '${plan._catalog._stamp!}\ndelete $name ${plan.ref} ${plan.objectId}';
    try {
      await _git([
        'push',
        '--porcelain',
        '--no-recurse-submodules',
        '--delete',
        '--',
        name,
        url,
        plan.ref,
      ], retryStamp: stamp, current: current);
    } on GitError catch (error) {
      throw _deletionError(error);
    } on GitRunFailure catch (error) {
      throw _deletionError(error);
    }
    if (plan.isTag) return;
    try {
      final result = await _git([
        'rev-parse',
        '--verify',
        '--quiet',
        'refs/remotes/$name/${plan.name}'
      ], allowedExitCode: 1, current: current);
      if (result.exitCode == 1) return;
    } on GitRunFailure {
      // A successful delete must never be repeated after a failed read.
    } on GitError {
      // Likewise if the owning window was closed before the postcondition.
    }
    throw GitError('远端已接受删除请求，但无法确认本地跟踪引用已移除，请刷新仓库。');
  }
}
