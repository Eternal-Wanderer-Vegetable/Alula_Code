part of 'workbench_page.dart';

extension _GitPullWorkbench on _WorkbenchPageState {
  Future<GitPullPlan?> _selectPullTarget(
      String command,
      GitCli git,
      GitRemoteCatalog catalog,
      String label,
      bool Function() current,
      String? ref) async {
    if (catalog.entries.isEmpty) throw GitError('此仓库没有远端。');
    if (command == 'git.pullRef') {
      // The graph and fetchRef accept only existing, non-symbolic remote refs.
      final pick = await selectGitFetch(
          context, 'git.fetchRef', git, label, catalog,
          current: current, ref: ref);
      if (pick == null || !current()) return null;
      final plan = ref == null
          ? await git.planPull(catalog)
          : await git.planPull(catalog,
              remote: pick.targets.single, branch: pick.branch);
      if (plan.remote != pick.targets.single || plan.branch != pick.branch) {
        throw GitError('上游已变化，请刷新提交图。');
      }
      return plan;
    }
    if (command != 'git.pullFrom') return git.planPull(catalog);
    final remotes = catalog.entries.where(catalog.supportsPull).toList();
    if (remotes.isEmpty) throw GitError('没有可用于拉取的远端，请检查地址。');
    final selection = catalog.entries.length == 1
        ? remotes
        : await showDialog<List<GitRemote>>(
            context: context,
            builder: (_) => GitRemotePicker(
                repository: label, catalog: catalog, pull: true));
    if (selection == null || !current()) return null;
    final remote = selection.single;
    final prefix = '${GitRefKind.remote.prefix}${remote.name}/';
    final history = GitGraphHistory()..open(git);
    try {
      final refs = await history.references();
      final branches =
          refs.where((r) => r.target.isEmpty && r.id.startsWith(prefix));
      if (!current() || !mounted) return null;
      if (branches.isEmpty) throw GitError('没有找到远程分支，请先从该远端获取。');
      String? branch;
      await QuickInput.show(context,
          hint: '选择要从 ${remote.name} 拉取的分支',
          topInset: _quickAccessTopInset,
          position: _quickInputPosition,
          items: [
            for (final item in branches)
              QuickItem(
                  label: item.id.substring(prefix.length),
                  description: item.tip.substring(
                      0, _multiShort(git.root).clamp(1, item.tip.length)),
                  onRun: () async {
                    branch = item.id.substring(prefix.length);
                  }),
          ]);
      if (branch == null || !current()) return null;
      return await git.planPull(catalog, remote: remote, branch: branch);
    } finally {
      history.close();
    }
  }

  Future<bool> _confirmPull(GitPullPlan plan, bool Function() current,
      {List<String>? tags}) async {
    if (!current() || !mounted) return false;
    final path = _userSettingsPath;
    final source = '${plan.remote.name}/${plan.branch}';
    final action = tags == null ? '拉取' : '替换本地标签';
    final key = tags == null ? 'git-pull-rebased' : 'git-pull-replace';
    final answer = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
              title: Text(tags == null ? '仍要拉取吗？' : '替换本地标签？'),
              scrollable: true,
              content: Text(tags == null
                  ? '分支 ${plan.localBranch} 可能已经变基。从 $source 拉取可能会重复引入提交。'
                  : '远端 ${plan.remote.name} 的以下标签与本地指向不同。替换后将重试拉取。\n\n${tags.join('\n')}'),
              actions: [
                for (final (choice, text) in [
                  ('cancel', '取消'),
                  ('once', action),
                  ('always', '始终$action'),
                ])
                  TextButton(
                      key: ValueKey('$key-$choice'),
                      onPressed: () => Navigator.pop(context, choice),
                      child: Text(text)),
              ],
            ));
    if (!current() ||
        path != _userSettingsPath ||
        answer == null ||
        answer == 'cancel') {
      return false;
    }
    if (answer == 'always') {
      final name =
          tags == null ? 'git.ignoreRebaseWarning' : 'git.replaceTagsWhenPull';
      try {
        await _updateSettingsJson(SettingsJsonWrite(
            SettingsJsonScope.user, JsoncPropertyEdit.set([name], true)));
        if (!current() || path != _userSettingsPath) return false;
        _reloadExplorerSettings(paths: {path, _defaultProfileSettingsPath});
      } on Exception {
        throw GitError('无法更新用户设置，已取消拉取。');
      }
    }
    return current();
  }

  Future<String> _runGitPull(String command, GitCli git, GitPullPlan plan,
      bool Function() current) async {
    final settings = _currentExplorerSettings.configuration
        .forResource(localFileUri(git.root));
    final result = await git.pull(plan,
        current: current,
        rebase: command == 'git.pullRebase',
        pullTags: settings.getValue('git.pullTags') != false,
        autoStash: settings.getValue('git.autoStash') == true,
        fetchOnPull: settings.getValue('git.fetchOnPull') == true,
        pruneOnFetch: settings.getValue('git.pruneOnFetch') == true,
        replaceTagsWhenPull:
            settings.getValue('git.replaceTagsWhenPull') == true,
        confirmReplaceTags: (tags) => _confirmPull(plan, current, tags: tags),
        confirmRebased: settings.getValue('git.ignoreRebaseWarning') == true
            ? null
            : () => _confirmPull(plan, current));
    if (!current()) return '';
    switch (result) {
      case GitPullOutcome.success:
        await _offerGitAutoFetch(git.root);
        return '已从 ${plan.remote.name}/${plan.branch} 拉取';
      case GitPullOutcome.cancelled:
        return '拉取已取消';
      case GitPullOutcome.mergeConflict:
      case GitPullOutcome.rebaseConflict:
        final rebase = result == GitPullOutcome.rebaseConflict;
        _notifyGitConflict(git, rebase: rebase);
        return rebase ? '拉取时发生变基冲突' : '拉取时发生合并冲突';
      case GitPullOutcome.stashConflict:
        const message = '拉取已完成，但恢复本地更改时发生冲突。请解决冲突并检查保留的自动储藏。';
        _notifications.notify(
            severity: WorkbenchNotificationSeverity.warning,
            source: 'Git',
            sourceId: 'alula.git',
            message: '[${_gitOutput.label(git.root)}] $message');
        return message;
    }
  }

  Future<GitCheckout> _beforeGitCheckout(GitCli git, GitCommitDetails reader,
      GitCheckout plan, bool Function() current) async {
    final local = plan.local;
    if (local == null ||
        local.ref.upstream.isEmpty ||
        local.name == plan.catalog.branch ||
        _currentExplorerSettings.configuration
                .forResource(localFileUri(git.root))
                .getValue('git.pullBeforeCheckout') !=
            true) {
      return plan;
    }
    // Only the prefetch is optional. A failure must still validate the
    // original choice. After a fast-forward, bind checkout to the new tip.
    try {
      final remotes = await git.remotes();
      if (!await git.pullBeforeCheckout(remotes, local.name, local.ref.tip,
          current: current)) {
        return plan;
      }
    } on GitError {
      return plan;
    } on GitRunFailure {
      return plan;
    }
    final fresh = await reader.referenceCatalog();
    final item = fresh.rows.where((r) => r.ref.id == local.ref.id).singleOrNull;
    if (!current() ||
        fresh.branch != plan.catalog.branch ||
        fresh.head != plan.catalog.head ||
        item == null ||
        item.ref.upstream != local.ref.upstream) {
      throw GitError('仓库或跟踪关系已变化，请重新选择检出目标。');
    }
    return GitCheckout.reference(fresh, item);
  }
}
