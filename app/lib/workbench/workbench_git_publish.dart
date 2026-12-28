part of 'workbench_page.dart';

extension _GitPublishWorkbench on _WorkbenchPageState {
  // An old toolbar callback must never publish a new HEAD, even on the
  // same branch. Check both the view and the live repository.
  void _publishFromStatus(GitStatusSnapshot status) {
    final actions = _currentGitActions();
    if (actions == null ||
        !actions.canPublish ||
        actions.status.root != status.root ||
        actions.status.branch != status.branch ||
        actions.status.head != status.head ||
        _gitWrites.contains(status.root)) {
      return;
    }
    _runCommand('git.publish',
        arguments: (status.root, status.branch, status.head));
  }

  void _offerGitPublish(
      String root, String label, GitStatusData state, String message) {
    final workspace = _quickOpenWorkspaceGeneration;
    _notifications.notify(
        severity: WorkbenchNotificationSeverity.warning,
        source: 'Git',
        sourceId: 'alula.git',
        message: '$label · ${state.branch} · $message',
        actions: [
          if (state.branch != 'HEAD' &&
              state.head != null &&
              state.tracking.upstream == null &&
              state.tracking.operation == null &&
              !state.tracking.rebasePending)
            WorkbenchNotificationAction(
                label: '发布分支…',
                key: 'git-publish-branch',
                run: () async {
                  if (!mounted ||
                      _disposing ||
                      workspace != _quickOpenWorkspaceGeneration ||
                      !_gitSelection.open.contains(root)) {
                    return;
                  }
                  await _commands.execute('git.publish',
                      arguments: (root, state.branch, state.head));
                })
        ]);
  }

  void _checkGitPublishBranch(
      GitStatusData state, (String, String?)? expected) {
    if (state.head == null || state.branch == 'HEAD') {
      throw GitError('请先检出有提交的本地分支再发布。');
    }
    if (expected != null && expected != (state.branch, state.head)) {
      throw GitError('发布前当前分支或提交已变化，请重新选择。');
    }
    if (state.tracking.upstream != null) {
      throw GitError('当前分支已有上游，请使用推送。');
    }
    if (state.tracking.operation != null || state.tracking.rebasePending) {
      throw GitError('请先完成当前 Git 操作再发布。');
    }
  }

  Future<String?> _publishGitBranch(
      GitCli git,
      String label,
      GitRemoteCatalog catalog,
      bool Function() current,
      bool Function() reserve,
      (String, String?)? expected) async {
    final before = await git.readStatus(hideUntracked: true);
    if (!current() || !mounted) return null;
    _checkGitPublishBranch(before, expected);
    if (catalog.entries.isEmpty) {
      return _publishToProvider(git, before, current, reserve);
    }
    final GitRemote remote;
    if (catalog.entries.length == 1) {
      remote = catalog.entries.single;
    } else {
      final selection = await _pickGitPushRemote(
          git, label, before.branch, catalog, current, reserve,
          publish: true);
      if (selection == null || !current()) return null;
      (catalog, remote) = selection;
    }
    final plan = await git.planPublish(catalog, remote);
    if (plan.head != before.head || plan.localBranch != before.branch) {
      throw GitError('发布前当前分支或提交已变化，请重新选择。');
    }
    if (!reserve()) return null;
    await git.publish(plan, current: current);
    if (!current()) return null;
    final result = '已发布并跟踪 ${plan.remote.name}/${plan.localBranch}';
    if (_currentExplorerSettings.configuration
            .forResource()
            .getValue('git.showPushSuccessNotification') ==
        true) {
      _notifications.notify(
          severity: WorkbenchNotificationSeverity.info,
          source: 'Git',
          sourceId: 'alula.git',
          message: result);
    }
    await _offerGitAutoFetch(git.root);
    return result;
  }

  Future<String?> _publishToProvider(GitCli git, GitStatusData before,
      bool Function() current, bool Function() reserve) async {
    final providers = widget.gitPublishProviders?.toList();
    if (providers == null) {
      if (!reserve()) return null;
      return _showGitHubPublisher(git, current, expected: before);
    }
    if (providers.isEmpty) {
      _notifications.notify(
          severity: WorkbenchNotificationSeverity.warning,
          source: 'Git',
          sourceId: 'alula.git',
          message: '此仓库没有远端，也没有可用的发布提供程序。');
      return null;
    }
    GitPublishProvider? selected = providers.singleOrNull;
    if (selected == null) {
      await QuickInput.show(context,
          hint: '选择要将分支“${before.branch}”发布到的提供程序',
          topInset: _quickAccessTopInset,
          position: _quickInputPosition,
          items: [
            for (final provider in providers)
              QuickItem(
                  label: '发布到 ${provider.name}',
                  onRun: () async {
                    selected = provider;
                  })
          ]);
    }
    final provider = selected;
    if (provider == null) return null;
    bool available() =>
        current() &&
        widget.gitPublishProviders?.any((item) => identical(item, provider)) == true;
    if (!available() || !reserve()) return null;
    final live = await git.readStatus(hideUntracked: true);
    _checkGitPublishBranch(live, (before.branch, before.head));
    if ((await git.remotes()).entries.isNotEmpty) {
      throw GitError('远端列表已变化，请重新选择发布目标。');
    }
    if (!available()) return null;
    try {
      final accepted = await provider.publishRepository(
          root: git.root,
          branch: before.branch,
          head: before.head!,
          current: available);
      if (!accepted || !available()) return null;
    } catch (_) {
      // Provider errors may contain transport URLs or authentication data.
      throw GitError('发布提供程序未能完成请求，请检查仓库状态。');
    }
    // This acknowledges the handoff only. The ordinary post-write refresh
    // reads tracking from Git, including after a cancelled or failed handoff.
    final result = '分支“${before.branch}”已交给 ${provider.name}';
    _notifications.notify(
        severity: WorkbenchNotificationSeverity.info,
        source: 'Git',
        sourceId: 'alula.git',
        message: result);
    return result;
  }
}
