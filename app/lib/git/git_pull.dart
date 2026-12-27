part of 'git_cli.dart';

extension GitPullTargets on GitRemoteCatalog {
  bool supportsPull(GitRemote remote) => _targets[remote] != null;
}

enum GitPullOutcome {
  success,
  cancelled,
  mergeConflict,
  rebaseConflict,
  stashConflict,
}

class GitPullPlan {
  const GitPullPlan._(this._catalog, this.head, this.localBranch, this.remote,
      this.branch, this._fromUpstream, this.ahead, this.behind);

  final GitRemoteCatalog _catalog;
  final String head, localBranch, branch;
  final GitRemote remote;
  final bool _fromUpstream;
  final int ahead, behind;
  String get _stamp => _pullStamp(_catalog, head, localBranch);
  String get _url => _catalog._targets[remote]!;
}

String _pullStamp(GitRemoteCatalog catalog, String head, String branch) {
  final ref = branch == 'HEAD' ? branch : 'refs/heads/$branch';
  return '${catalog._stamp!}\n$head\n$ref';
}

bool _supportsPullAutoStash(String? version) {
  final parts = RegExp(r'^(\d+)\.(\d+)\b').firstMatch(version ?? '');
  if (parts == null) return false;
  final major = int.tryParse(parts[1]!) ?? 0;
  return major > 2 || major == 2 && (int.tryParse(parts[2]!) ?? 0) >= 27;
}

// Only the supervisor can issue this single-use receipt. Never parse arbitrary
// stderr or use the names displayed by the confirmation UI as refspecs.
class _PullTagConflict extends GitError {
  _PullTagConflict._(this.tags, String receipt)
      : super(gitDiagnostic('tagConflict'),
            diagnostic: 'tagConflict', retryStamp: receipt);

  final List<String> tags;
  factory _PullTagConflict(String output, String receipt) {
    final names = output.split('\x00');
    if (names.removeLast().isNotEmpty ||
        names.isEmpty ||
        names.length > 64 ||
        names.toSet().length != names.length ||
        names.any((name) => !_validRemoteBranch(name))) {
      throw GitError('无法核对冲突标签，未替换本地标签。');
    }
    return _PullTagConflict._(List.unmodifiable(names), receipt);
  }
}

({GitRemote remote, String branch})? _pullUpstream(
    GitRemoteCatalog catalog, String? upstream) {
  if (upstream == null) return null;
  // Remote names may themselves contain slashes. Do not guess when the
  // abbreviated name can refer to two different configured transports.
  final remote = catalog.entries
      .where((item) => upstream.startsWith('${item.name}/'))
      .singleOrNull;
  if (remote == null) return null;
  final branch = upstream.substring(remote.name.length + 1);
  return validateFetchBranch(branch) == null
      ? (remote: remote, branch: branch)
      : null;
}

extension GitPull on GitCli {
  Future<GitStatusData> _pullPosition() async {
    final state = await readStatus(hideUntracked: true);
    if (state.head == null) throw GitError('当前仓库尚无提交，无法拉取。');
    if (state.tracking.operation != null ||
        state.tracking.rebasePending ||
        state.entries.any((entry) => entry.isConflict)) {
      throw GitError('请先完成当前 Git 操作或解决已有冲突。');
    }
    return state;
  }

  Future<GitPullPlan> planPull(GitRemoteCatalog catalog,
      {GitRemote? remote, String? branch}) async {
    if (catalog._root != root ||
        catalog._stamp == null ||
        (remote == null) != (branch == null)) {
      throw GitError('请重新选择当前仓库的远端和分支。');
    }
    final state = await _pullPosition();
    final fromUpstream = remote == null;
    if (remote == null) {
      final upstream = _pullUpstream(catalog, state.tracking.upstream);
      if (upstream == null) {
        throw GitError('当前分支没有可用的上游分支，请指定拉取的远端和分支。',
            diagnostic:
                state.tracking.upstream == null && state.branch != 'HEAD'
                    ? 'noPushUpstream'
                    : null);
      }
      remote = upstream.remote;
      branch = upstream.branch;
    }
    final invalid = validateFetchBranch(branch!);
    if (invalid != null) throw GitError(invalid);
    if (!catalog.supportsPull(remote)) {
      throw GitError('请检查远端地址是否唯一、受支持且不含凭据。');
    }
    return GitPullPlan._(catalog, state.head!, state.branch, remote, branch,
        fromUpstream, state.tracking.ahead, state.tracking.behind);
  }

  Future<void> _checkPull(GitPullPlan plan) async {
    if (root != plan._catalog._root) throw GitError('仓库已变化，请重新选择。');
    final state = await _pullPosition();
    if (state.head != plan.head ||
        state.branch != plan.localBranch ||
        plan._fromUpstream &&
            state.tracking.upstream != '${plan.remote.name}/${plan.branch}') {
      throw GitError('当前分支、提交或上游已变化，请刷新后重新拉取。');
    }
  }

  Future<bool> _possiblyRebased(bool Function() current) async {
    try {
      final result = await _git(
          ['log', '--format=%m', '--cherry', 'HEAD...@{upstream}', '--'],
          current: current);
      return (result.stdout as String).startsWith('=');
    } on GitError {
      // A missing tracking ref cannot provide evidence of a rewrite.
      return false;
    }
  }

  Future<GitPullOutcome> pull(GitPullPlan plan,
      {required bool Function() current,
      bool rebase = false,
      bool pullTags = true,
      bool autoStash = false,
      bool fetchOnPull = false,
      bool pruneOnFetch = false,
      bool replaceTagsWhenPull = false,
      Future<bool> Function(List<String> tags)? confirmReplaceTags,
      Future<bool> Function()? confirmRebased,
      void Function(GitStatusData)? onSuccess}) async {
    if (!current()) return GitPullOutcome.cancelled;
    try {
      await _checkPull(plan);
      if (fetchOnPull) {
        final results = await fetchRemotes(plan._catalog, plan._catalog.entries,
            current: current, prune: pruneOnFetch);
        if (results.any((r) => r.cancelled)) return GitPullOutcome.cancelled;
        final failed = results.where((r) => !r.ok).firstOrNull;
        if (failed != null) throw GitError('拉取前获取失败。 ${failed.message}');
      }
      if (fetchOnPull && current()) await _checkPull(plan);
      if (confirmRebased != null &&
          current() &&
          await _possiblyRebased(current)) {
        if (!current() || !await confirmRebased()) {
          return GitPullOutcome.cancelled;
        }
        if (current()) await _checkPull(plan);
      }
      if (!current()) return GitPullOutcome.cancelled;
      final args = [
        'pull',
        '--no-edit',
        '--no-recurse-submodules',
        if (pullTags) '--tags',
        if (autoStash) '--autostash',
        if (rebase) '-r',
        '--',
        plan.remote.name,
        plan._url,
        'refs/heads/${plan.branch}',
      ];
      try {
        return await _runPull(plan, args, current, onSuccess);
      } on _PullTagConflict catch (error) {
        if (!current() ||
            !replaceTagsWhenPull &&
                (confirmReplaceTags == null ||
                    !await confirmReplaceTags(error.tags))) {
          return GitPullOutcome.cancelled;
        }
        if (!current()) return GitPullOutcome.cancelled;
        await _checkPull(plan);
        await _git([
          'fetch',
          '--no-recurse-submodules',
          '--force',
          '--',
          plan.remote.name,
          plan._url,
          for (final tag in error.tags) 'refs/tags/$tag',
        ], retryStamp: error.retryStamp, current: current);
        // Exactly one retry. Another conflict must never force a new tag.
        if (!current()) return GitPullOutcome.cancelled;
        await _checkPull(plan);
        return await _runPull(plan, args, current, onSuccess);
      }
    } on GitRunFailure catch (error) {
      if (error.status == 'cancelled') return GitPullOutcome.cancelled;
      throw GitError(error.status == 'writeChanged'
          ? '远端、分支、标签或操作状态已变化，请刷新后重新拉取。'
          : error.toString());
    }
  }

  Future<GitPullOutcome> _runPull(GitPullPlan plan, List<String> args,
      bool Function() current, void Function(GitStatusData)? onSuccess) async {
    GitError? failure;
    try {
      await _git(args, retryStamp: plan._stamp, current: current);
    } on _PullTagConflict {
      rethrow;
    } on GitError catch (error) {
      failure = error;
    }
    if (!current()) throw GitError('仓库已切换，请刷新后核对拉取结果。');
    // Applying an autostash can leave unmerged entries even when Git exits 0.
    final after = await readStatus(hideUntracked: true);
    if (after.entries.any((entry) => entry.isConflict)) {
      if (after.tracking.rebasing) return GitPullOutcome.rebaseConflict;
      if (after.tracking.merging) return GitPullOutcome.mergeConflict;
      if (after.tracking.operation == null &&
          (failure == null || failure.diagnostic == 'conflict')) {
        return GitPullOutcome.stashConflict;
      }
    }
    if (failure != null) throw failure;
    if (after.branch != plan.localBranch ||
        after.head == null ||
        after.tracking.operation != null) {
      throw GitError('拉取期间分支或操作状态已变化，请检查当前仓库。');
    }
    onSuccess?.call(after);
    return GitPullOutcome.success;
  }

  /// Best effort only. A non-fast-forward rejection must leave the original
  /// checkout target intact. The caller reloads the target after success.
  Future<bool> pullBeforeCheckout(
      GitRemoteCatalog catalog, String localBranch, String localTip,
      {required bool Function() current}) async {
    if (!current() ||
        catalog._root != root ||
        catalog._stamp == null ||
        !_validRemoteBranch(localBranch) ||
        !GitGraphHistory._oid.hasMatch(localTip)) {
      return false;
    }
    final history = GitGraphHistory()..open(this);
    try {
      final local = (await history.references())
          .where((r) => r.id == 'refs/heads/$localBranch' && r.tip == localTip)
          .singleOrNull;
      const prefix = 'refs/remotes/';
      if (local == null || !local.upstream.startsWith(prefix)) return false;
      final upstream =
          _pullUpstream(catalog, local.upstream.substring(prefix.length));
      if (upstream == null) return false;
      final url = catalog._targets[upstream.remote];
      if (url == null || !current()) return false;
      final state = await _pullPosition();
      if (state.branch == localBranch) return false;
      final stamp = _pullStamp(catalog, state.head!, state.branch);
      await _git([
        'fetch',
        '--no-recurse-submodules',
        '--refmap=',
        '--',
        upstream.remote.name,
        url,
        'refs/heads/${upstream.branch}:refs/heads/$localBranch',
      ], retryStamp: '$stamp\n$localTip', current: current);
      return true;
    } on GitError {
      return false;
    } on GitRunFailure {
      return false;
    } finally {
      history.close();
    }
  }
}
