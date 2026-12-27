part of 'workbench_page.dart';

typedef _GitRemoteSource = ({
  String root,
  String branch,
  String head,
  String? upstream,
  bool committed
});

extension _GitSyncWorkbench on _WorkbenchPageState {
  void _syncFromStatus(GitStatusSnapshot status) {
    final actions = _currentGitActions();
    if (actions == null ||
        !actions.canSync ||
        !identical(status, actions.status) ||
        _gitWrites.contains(status.root)) {
      return;
    }
    _runCommand('git.sync', arguments: (
      root: status.root,
      branch: status.branch,
      head: status.head!,
      upstream: status.tracking.upstream,
      committed: false,
    ));
  }

  Future<void> _runPostCommitRemote(
      String command, String root, String branch, String head) async {
    if (command != 'git.push' && command != 'git.sync') return;
    if (!mounted || _disposing || _closingWorkbenchWindow) return;
    if (!_gitSelection.open.contains(root) || _gitWrites.contains(root)) {
      _gitViewFailure('本地提交已完成。仓库已关闭或正在写入，未执行后续操作。');
      return;
    }
    await _manageGitRemote(command, (
      root: root,
      branch: branch,
      head: head,
      upstream: null,
      committed: true,
    ));
  }

  void _checkPostTarget(_GitRemoteSource? source, String branch, String? head) {
    if (source != null && (branch != source.branch || head != source.head)) {
      throw GitError('当前分支或提交已变化。请刷新后核对本地提交及上游，再手动操作。');
    }
  }

  Future<bool> _confirmGitSync(
      String label, GitSyncPlan plan, bool Function() current,
      {required bool rebase, required bool followTags}) async {
    if (plan.readOnly ||
        _currentExplorerSettings.configuration
                .forResource()
                .getValue('git.confirmSync') ==
            false) {
      return true;
    }
    final path = _userSettingsPath;
    final answer = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        key: const ValueKey('git-sync-confirm'),
        scrollable: true,
        title: const Text('同步更改？'),
        content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  '$label · ${plan.localBranch}  ⇄  ${plan.remote.name}/${plan.branch}'),
              Text('当前落后 ${plan.behind} 个提交，领先 ${plan.ahead} 个提交。'),
              const SizedBox(height: 12),
              Text(rebase ? '先拉取并变基本地提交，再推送待发送的提交。' : '先拉取并整合远端更改，再推送待发送的提交。'),
              if (plan.remote.pushUrl != plan.remote.fetchUrl)
                Text('推送地址  ${plan.remote.pushUrl}'),
              if (followTags) const Text('推送时包含可达且远端缺少的附注标签。'),
            ]),
        actions: [
          TextButton(
              key: const ValueKey('git-sync-cancel'),
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          TextButton(
              key: const ValueKey('git-sync-never'),
              onPressed: () => Navigator.pop(context, 'never'),
              child: const Text('同步并不再询问')),
          FilledButton(
              key: const ValueKey('git-sync-accept'),
              onPressed: () => Navigator.pop(context, 'once'),
              child: const Text('同步')),
        ],
      ),
    );
    if (answer == null || !current() || path != _userSettingsPath) return false;
    if (answer == 'never') {
      try {
        await _updateSettingsJson(SettingsJsonWrite(SettingsJsonScope.user,
            JsoncPropertyEdit.set(['git.confirmSync'], false)));
        if (!current() || path != _userSettingsPath) return false;
        _reloadExplorerSettings(paths: {path, _defaultProfileSettingsPath});
      } on Exception {
        throw GitError('无法更新用户设置，已取消同步。');
      }
    }
    return current();
  }

  Future<String> _runGitSync(
      String command,
      GitCli git,
      String label,
      GitRemoteCatalog catalog,
      bool Function() current,
      bool Function() reserve,
      _GitRemoteSource? source,
      ValueChanged<String> progress) async {
    final GitSyncPlan plan;
    try {
      plan = await git.planSync(catalog);
    } on GitError catch (error) {
      if (error.diagnostic != 'noPushUpstream' || source?.upstream != null) {
        rethrow;
      }
      if (!current() || !mounted) return '同步已取消';
      final sent = await _runGitPush(
          'git.push', git, label, catalog, current, reserve, null, null,
          source: source);
      return sent ?? '未推送，请检查远端和上游设置。';
    }
    if (!current() || !mounted) return '同步已取消';
    _checkPostTarget(source, plan.localBranch, plan.head);
    final destination = '${plan.remote.name}/${plan.branch}';
    if (source?.upstream != null && source!.upstream != destination) {
      throw GitError('上游已变化，请刷新后重新同步。');
    }
    final settings = _currentExplorerSettings.configuration
        .forResource(localFileUri(git.root));
    final rebase = command == 'git.syncRebase' ||
        settings.getValue('git.rebaseWhenSync') == true;
    final followTags = settings.getValue('git.followTagsWhenSync') == true;
    if (!await _confirmGitSync(label, plan, current,
        rebase: rebase, followTags: followTags)) {
      return '同步已取消';
    }
    if (!reserve()) throw GitError('仓库已变化或正在执行其他操作，请重新同步。');

    // Let an in-flight native write settle. Cancellation suppresses every
    // later step and is retired before the push can be dispatched.
    var cancelled = false;
    bool live() => current() && !cancelled;
    WorkbenchNotification? notice;
    void stopOfferingCancel() {
      if (notice != null && mounted && !_disposing) {
        _notifications.dismiss(notice!.id);
      }
      notice = null;
    }

    const stopped = '同步已停止，未推送。请检查拉取结果。';
    final operation = _gitOutput.begin(git.root, const ['sync']);
    if (operation == null) throw GitError('正在执行的 Git 操作过多，请稍后重试。');
    try {
      if (settings.getValue('git.supportCancellation') == true) {
        notice = _notifications.notify(
          severity: WorkbenchNotificationSeverity.info,
          source: 'Git',
          sourceId: 'alula.git',
          message: '$label · 正在同步。取消将停止后续步骤，已开始的拉取可能更新文件。',
          progress: NotificationProgress(
              infinite: true,
              onCancel: () async {
                if (notice != null && current()) cancelled = true;
              }),
        );
      }
      final result = await git.sync(plan,
          current: live,
          rebase: rebase,
          followTags: followTags,
          pullTags: settings.getValue('git.pullTags') != false,
          autoStash: settings.getValue('git.autoStash') == true,
          fetchOnPull: settings.getValue('git.fetchOnPull') == true,
          pruneOnFetch: settings.getValue('git.pruneOnFetch') == true,
          replaceTagsWhenPull:
              settings.getValue('git.replaceTagsWhenPull') == true,
          confirmReplaceTags: (tags) =>
              _confirmPull(plan.pull, live, tags: tags),
          confirmRebased: settings.getValue('git.ignoreRebaseWarning') == true
              ? null
              : () => _confirmPull(plan.pull, live),
          onStep: (step) {
            if (step == GitSyncStep.push) stopOfferingCancel();
            progress(step == GitSyncStep.pull
                ? '正在从 $destination 拉取…'
                : '正在向 $destination 推送…');
          });
      stopOfferingCancel();
      if (!live() || result.pullOutcome == GitPullOutcome.cancelled) {
        operation.failed(const GitRunFailure('cancelled'));
        return stopped;
      }
      if (result.pullOutcome != GitPullOutcome.success) {
        operation.complete(1, diagnostic: 'conflict');
        if (result.pullOutcome == GitPullOutcome.stashConflict) {
          throw GitError('拉取后恢复本地更改时发生冲突，未推送。请解决冲突并检查自动储藏。');
        }
        final rebasing = result.pullOutcome == GitPullOutcome.rebaseConflict;
        _notifyGitConflict(git, rebase: rebasing);
        return '同步时发生${rebasing ? '变基' : '合并'}冲突，未推送';
      }
      operation.complete(0);
      await _offerGitAutoFetch(git.root);
      if (plan.readOnly) return '已从只读远端 $destination 拉取，未推送';
      if (!result.pushed) return '已从 $destination 拉取，没有待推送的提交';
      if (!result.trackingVerified) return '已推送到 $destination，请刷新核对本地跟踪引用';
      return '已与 $destination 同步';
    } catch (error) {
      if (cancelled) {
        operation.failed(const GitRunFailure('cancelled'));
        return stopped;
      }
      operation.failed(error);
      rethrow;
    } finally {
      stopOfferingCancel();
    }
  }
}
