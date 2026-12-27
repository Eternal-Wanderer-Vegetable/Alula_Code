part of 'git_cli.dart';

enum GitForcePushMode { force, lease, leaseIfIncludes }

enum GitPushVerification { matches, differs, unknown }

String gitPushVerificationMessage(GitPushVerification result) =>
    switch (result) {
      GitPushVerification.matches => '推送确认中断。已核对远端分支，当前指向预期提交。请获取并刷新本地状态。',
      GitPushVerification.differs => '推送确认中断。远端分支当前未指向预期提交，请核对后再决定是否重试。',
      GitPushVerification.unknown => '推送结果不明。请先核对远端状态，切勿直接重复推送。',
    };

/// A short-lived read-only check, never a push plan. Do not retain the URL,
/// credentials, a runner or the original write arguments for a later action.
class GitPushCheck {
  const GitPushCheck._(
      this.root, this.remoteName, this.branch, this.head, this._stamp);
  final String root, remoteName, branch, head;
  final String _stamp;
}

class GitPushInterrupted extends GitError {
  GitPushInterrupted._(this.check, this.verification, {String extra = ''})
      : super(gitPushVerificationMessage(verification) + extra,
            diagnostic: switch (verification) {
              GitPushVerification.matches => 'pushVerified',
              GitPushVerification.differs => 'pushNotVerified',
              GitPushVerification.unknown => 'pushUnknown',
            });

  GitPushInterrupted._afterPull(GitPushInterrupted error)
      : check = error.check,
        verification = error.verification,
        super('拉取已完成。${error.message}', diagnostic: error.diagnostic);

  final GitPushCheck? check;
  final GitPushVerification verification;
}

extension GitPushTargets on GitRemoteCatalog {
  bool supportsPush(GitRemote remote) => _pushTargets[remote] != null;
  bool matchesNewPushTarget(GitRemote remote, String url) =>
      _pushTargets[remote] == url.trim() && _targets[remote] == url.trim();
}

/// One selected destination. The transport and native preconditions never
/// come from the labels rendered by a picker.
class GitPushPlan {
  const GitPushPlan._(
      this._catalog,
      this._stamp,
      this._implicit,
      this.head,
      this.localBranch,
      this.remote,
      this.branch,
      this.tags,
      this.followTags,
      this._publishing,
      this.forceMode,
      this.lease);

  final GitRemoteCatalog _catalog;
  final String _stamp;
  final bool _implicit, _publishing;
  final String head, localBranch;
  final GitRemote remote;
  final String? branch;
  final bool tags, followTags;
  final GitForcePushMode? forceMode;
  final String? lease;
}

extension GitPush on GitCli {
  /// The tracking ref can be stale after either a failed write or a lost
  /// acknowledgement. Only the original push endpoint can answer this check.
  Future<GitPushVerification> verifyPush(GitPushCheck check,
      {required bool Function() current}) async {
    const unknown = GitPushVerification.unknown;
    if (root != check.root || !current()) return unknown;
    try {
      final catalog =
          await _readRemotes(current: current, nonInteractive: true);
      if (!current() || catalog._stamp != check._stamp) return unknown;
      final target = catalog.entries
          .where((item) => item.name == check.remoteName)
          .singleOrNull;
      final url = catalog._pushTargets[target];
      if (target == null || url == null) return unknown;
      final ref = 'refs/heads/${check.branch}';
      final result = await _git(
          ['ls-remote', '--refs', '--heads', '--', target.name, url, ref],
          retryStamp: check._stamp, nonInteractive: true, current: current);
      if (!current()) return unknown;
      // Absence can also mean that the server hides this branch from reads.
      final fields = (result.stdout as String).split('\t');
      if (fields.length != 2 ||
          fields[1] != '$ref\n' ||
          fields.first.length != check.head.length ||
          !GitGraphHistory._oid.hasMatch(fields.first) ||
          RegExp(r'^0+$').hasMatch(fields.first)) {
        return unknown;
      }
      return fields.first == check.head
          ? GitPushVerification.matches
          : GitPushVerification.differs;
    } on GitRunFailure {
      return unknown;
    } on GitError {
      return unknown;
    } on GitUnavailable {
      return unknown;
    } on FormatException {
      return unknown;
    }
  }

  Future<GitPushInterrupted> _checkInterruptedPush(
      GitPushPlan plan, bool Function() current) async {
    final branch = plan.branch;
    if (branch == null) {
      return GitPushInterrupted._(null, GitPushVerification.unknown);
    }
    final check = GitPushCheck._(
        root, plan.remote.name, branch, plan.head, plan._catalog._stamp!);
    final verification = await verifyPush(check, current: current);
    return GitPushInterrupted._(check, verification,
        extra: plan._publishing
            ? '请另行确认本地上游设置。'
            : plan.followTags
                ? '请另行核对附注标签。'
                : '');
  }

  Future<GitRemote?> _defaultPushOverride(
      GitRemoteCatalog catalog, String branch) async {
    for (final key in [
      if (branch != 'HEAD') 'branch.$branch.pushRemote',
      'remote.pushDefault',
    ]) {
      final result = await _git(['config', '--get', key], allowedExitCode: 1);
      if (result.exitCode == 1) continue;
      final name =
          (result.stdout as String).replaceFirst(RegExp(r'\r?\n$'), '');
      final remote = catalog.entries.where((r) => r.name == name).singleOrNull;
      if (remote == null) {
        throw GitError('未找到配置指定的推送远端，请显式选择推送目标。');
      }
      return remote;
    }
    return null;
  }

  // Tag objects themselves are the source of a push. Peeling them to commits
  // would hide changes to annotations and lose tags pointing to trees/blobs.
  Future<String> _pushTagStamp() async {
    final result = await _git(_graphReferenceArgs);
    final rows = const LineSplitter().convert(result.stdout as String);
    if (rows.length > 1024) throw GitGraphCatalogLimit();
    final stamp = StringBuffer();
    for (final row in rows) {
      final fields = row.split('\x00');
      if (fields.length != 7) throw GitError('无法核对本地标签。');
      final ref = fields.first;
      if (!ref.startsWith('refs/tags/')) continue;
      if (!GitGraphHistory._oid.hasMatch(fields[1]) ||
          !GitGraphHistory._ref.hasMatch(ref) ||
          fields.last.isNotEmpty) {
        throw GitError('本地标签引用无效，请刷新后重试。');
      }
      stamp.write('\n${fields[1]} $ref');
    }
    return stamp.toString();
  }

  Future<GitPushPlan> planPush(GitRemoteCatalog catalog,
          {GitRemote? remote,
          String? branch,
          bool tags = false,
          bool followTags = false}) =>
      _planTransfer(catalog,
          remote: remote,
          branch: branch,
          tags: tags,
          followTags: followTags,
          publishing: false);

  Future<GitPushPlan> planPublish(GitRemoteCatalog catalog, GitRemote remote) =>
      _planTransfer(catalog, remote: remote, publishing: true);

  Future<GitPushPlan> planForcePush(GitRemoteCatalog catalog,
      {required bool allowForcePush,
      bool useForcePushWithLease = true,
      bool useForcePushIfIncludes = true,
      GitRemote? remote,
      String? branch,
      bool followTags = false}) async {
    if (!allowForcePush) {
      throw GitError('未允许强制推送，请先检查 git.allowForcePush 设置。');
    }
    var mode = GitForcePushMode.force;
    if (useForcePushWithLease) {
      mode = GitForcePushMode.lease;
      if (useForcePushIfIncludes) {
        final installation =
            await (resolveInstallation?.call() ?? _discovery.resolve());
        if (_supportsForceIfIncludes(installation.version)) {
          mode = GitForcePushMode.leaseIfIncludes;
        }
      }
    }
    return _planTransfer(catalog,
        remote: remote,
        branch: branch,
        followTags: followTags,
        publishing: false,
        forceMode: mode);
  }

  bool _supportsForceIfIncludes(String? version) {
    final match = RegExp(r'^(\d+)\.(\d+)\b').firstMatch(version ?? '');
    final major = int.tryParse(match?[1] ?? '');
    final minor = int.tryParse(match?[2] ?? '');
    if (major == null || minor == null) {
      throw GitError('无法确认 Git 版本，未执行强制推送。');
    }
    return major > 2 || major == 2 && minor >= 30;
  }

  // Snapshot the tracking object before the confirmation dialog. An absent
  // ref means that only creation of a missing remote branch is allowed.
  Future<String> _forceLease(GitRemote remote, String target) async {
    final result = await _git([
      'rev-parse',
      '--verify',
      '--quiet',
      'refs/remotes/${remote.name}/$target',
    ], allowedExitCode: 1);
    if (result.exitCode == 1) return '';
    final oid = (result.stdout as String).trim();
    if (!GitGraphHistory._oid.hasMatch(oid)) {
      throw GitError('无法读取远端跟踪引用，请先获取再重试。');
    }
    return oid;
  }

  Future<GitPushPlan> _planTransfer(GitRemoteCatalog catalog,
      {required bool publishing,
      GitStatusData? afterPull,
      GitForcePushMode? forceMode,
      GitRemote? remote,
      String? branch,
      bool tags = false,
      bool followTags = false}) async {
    if (catalog._root != root || catalog._stamp == null) {
      throw GitError('远端列表已变化，请刷新后重试。');
    }
    if (catalog.entries.isEmpty) throw GitError('此仓库没有远端。');
    if (tags && (followTags || branch != null) ||
        remote == null && branch != null) {
      throw GitError('请选择一个推送目标或仅推送标签。');
    }
    final state = await readStatus(hideUntracked: true);
    final head = state.head;
    if (afterPull != null &&
        (state.branch != afterPull.branch ||
            head != afterPull.head ||
            state.tracking.upstream != afterPull.tracking.upstream ||
            state.tracking.operation != null ||
            state.tracking.rebasePending ||
            state.entries.any((entry) => entry.isConflict))) {
      throw GitError('拉取后本地分支、提交、上游或操作状态已变化，未执行推送。');
    }
    if (head == null) throw GitError('当前仓库尚无提交，无法推送。');
    if (!tags && state.branch == 'HEAD') throw GitError('请先检出一个本地分支再推送。');
    if (publishing && state.tracking.upstream != null) {
      throw GitError('当前分支已有上游，请使用推送。');
    }
    final implicit = remote == null;
    if (implicit) {
      final upstream = _pullUpstream(catalog, state.tracking.upstream);
      // Plain push/pushRef supply an explicit upstream refspec. Only the
      // tag commands use Git's implicit push destination.
      final override = tags || followTags
          ? await _defaultPushOverride(catalog, state.branch)
          : null;
      if (override != null) {
        remote = override;
        if (followTags) branch = state.branch;
      } else if (tags && state.tracking.upstream == null) {
        remote = defaultFetchRemote(catalog, null);
        if (remote == null) throw GitError('请显式选择推送标签的远端。');
      } else {
        if (upstream == null) {
          throw GitError('当前分支没有可用的上游分支，请指定推送目标。',
              diagnostic: forceMode == null && state.tracking.upstream == null
                  ? 'noPushUpstream'
                  : null);
        }
        remote = upstream.remote;
        if (!tags) branch = upstream.branch;
      }
    }
    if (!catalog.supportsPush(remote)) {
      throw GitError('请检查推送地址是否唯一、受支持且不含凭据。');
    }
    if (!tags) {
      branch ??= state.branch;
      if (!_validRemoteBranch(state.branch) ||
          validateFetchBranch(branch) != null) {
        throw GitError('请指定有效的目标分支短名称。');
      }
    }
    final tagStamp = tags || followTags ? await _pushTagStamp() : '';
    if (tags && tagStamp.isEmpty) throw GitError('没有可推送的本地标签。');
    var stamp = _pullStamp(catalog, head, state.branch);
    String? lease;
    if (forceMode != null) {
      if (forceMode != GitForcePushMode.force) {
        lease = await _forceLease(remote, branch!);
      }
      final policy = switch (forceMode) {
        GitForcePushMode.force => 'force',
        GitForcePushMode.lease => 'lease:$lease',
        GitForcePushMode.leaseIfIncludes => 'includes:$lease',
      };
      stamp += '\n$policy ${remote.name} refs/heads/$branch';
    }
    return GitPushPlan._(
        catalog,
        '$stamp$tagStamp',
        implicit,
        head,
        state.branch,
        remote,
        branch,
        tags,
        followTags,
        publishing,
        forceMode,
        lease);
  }

  /// Returns false only after a successful branch push when the corresponding
  /// tracking ref could not be verified. Never repeat a write on that basis.
  Future<bool> push(GitPushPlan plan, {required bool Function() current}) =>
      _pushTransfer(plan, publishing: false, current: current);

  Future<bool> forcePush(GitPushPlan plan,
          {required bool Function() current}) =>
      _pushTransfer(plan, publishing: false, force: true, current: current);

  Future<void> publish(GitPushPlan plan,
      {required bool Function() current}) async {
    final tracked =
        await _pushTransfer(plan, publishing: true, current: current);
    GitError incomplete() => GitError(gitDiagnostic('publicationIncomplete'),
        diagnostic: 'publicationIncomplete');
    if (!tracked || !current()) throw incomplete();
    // A successful transfer alone cannot establish a local upstream. The
    // supervisor also verifies branch.remote and branch.merge before return.
    final GitStatusData state;
    try {
      state = await readStatus(hideUntracked: true);
    } on GitError {
      throw incomplete();
    } on GitRunFailure {
      throw incomplete();
    }
    if (!current() ||
        state.branch != plan.localBranch ||
        state.head != plan.head ||
        state.tracking.upstream != '${plan.remote.name}/${plan.localBranch}') {
      throw incomplete();
    }
  }

  Future<bool> _pushTransfer(GitPushPlan plan,
      {required bool publishing,
      bool force = false,
      required bool Function() current}) async {
    if (publishing != plan._publishing || force != (plan.forceMode != null)) {
      throw GitError('操作已变化，请重新选择推送目标。');
    }
    if (plan._catalog._root != root || !current()) {
      throw GitError('仓库已变化，请重新选择推送目标。');
    }
    try {
      await _git([
        'push',
        '--porcelain',
        '--no-recurse-submodules',
        if (plan.forceMode == GitForcePushMode.force)
          '--force'
        else if (plan.forceMode != null)
          '--force-with-lease',
        if (plan.forceMode == GitForcePushMode.leaseIfIncludes)
          '--force-if-includes',
        if (publishing) '--set-upstream',
        if (plan.tags) '--tags',
        if (plan.followTags) '--follow-tags',
        if (plan._implicit) '--alula-default-push',
        '--',
        plan.remote.name,
        plan._catalog._pushTargets[plan.remote]!,
        if (!plan.tags)
          'refs/heads/${plan.localBranch}:refs/heads/${plan.branch!}',
      ], retryStamp: plan._stamp, current: current);
    } on GitRunFailure catch (error) {
      if (error.status == 'writeUnknown') {
        throw await _checkInterruptedPush(plan, current);
      }
      throw GitError(error.status == 'writeChanged'
          ? '远端、分支、标签或推送配置已变化，请刷新后重新选择。'
          : error.toString());
    }
    if (plan.tags) return true;
    if (!current()) return false;
    try {
      final ref = 'refs/remotes/${plan.remote.name}/${plan.branch!}';
      final result = await _git(['rev-parse', '--verify', '--quiet', ref],
          allowedExitCode: 1, current: current);
      return result.exitCode == 0 &&
          (result.stdout as String).trim() == plan.head;
    } on GitError {
      return false;
    } on GitRunFailure {
      return false;
    }
  }
}
