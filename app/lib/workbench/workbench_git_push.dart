part of 'workbench_page.dart';

extension _GitPushWorkbench on _WorkbenchPageState {
  Future<void> _openGitTags(String root) async {
    final revision = _gitViewRevision;
    if (!_gitSelection.open.contains(root)) return;
    final command = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
                title: Text('标签 · ${_gitOutput.label(root)}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                children: [
                  for (final (id, title) in const [
                    ('git.createTag', '创建标签…'),
                    ('git.deleteTag', '删除标签…'),
                    ('git.deleteRemoteTag', '删除远端标签…'),
                    ('git.pushTags', '推送标签'),
                  ])
                    SimpleDialogOption(
                        key: ValueKey(id),
                        onPressed: () => Navigator.pop(context, id),
                        child: Text(title)),
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消')),
                ]));
    if (command == null ||
        !_gitViewCurrent(revision) ||
        !_gitSelection.open.contains(root)) {
      return;
    }
    if (command == 'git.pushTags' || command == 'git.deleteRemoteTag') {
      await _commands.execute(command, arguments: root);
      return;
    }
    if (_git?.root != root) await _selectGitRepository(root);
    if (mounted &&
        !_disposing &&
        _gitReady &&
        _git?.root == root &&
        _gitSelection.active == root &&
        !_gitWrites.contains(root)) {
      await _commands.execute(command);
    }
  }

  Future<({String name, String url})?> _inputGitRemote(
      String label, GitRemoteCatalog catalog, bool Function() current) async {
    final url = await showDialog<String>(
        context: context, builder: (_) => GitRemoteInput(repository: label));
    if (url == null || !current() || !mounted) return null;
    final name = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => GitRemoteInput(repository: label, catalog: catalog));
    return name == null || !current() ? null : (name: name, url: url);
  }

  // An explicit refspec can choose the destination, never an unrelated
  // source, a deletion, a wildcard or a forced update.
  String _pushRefBranch(String spec, String source) {
    final parts = spec.split(':');
    if (parts.length > 2 ||
        parts.length == 2 &&
            !{source, 'refs/heads/$source', 'HEAD'}.contains(parts.first)) {
      throw GitError('只能从当前分支推送到指定的远端分支。');
    }
    const heads = 'refs/heads/';
    final target = parts.last;
    if (target.startsWith('refs/') && !target.startsWith(heads)) {
      throw GitError('推送目标必须是远端分支。');
    }
    final branch =
        target.startsWith(heads) ? target.substring(heads.length) : target;
    if (branch.isEmpty ||
        branch.startsWith('+') ||
        validateFetchBranch(branch) != null) {
      throw GitError('推送目标分支无效。');
    }
    return branch;
  }

  Future<(GitRemoteCatalog, GitRemote)?> _pickGitPushRemote(
      GitCli git,
      String label,
      String branch,
      GitRemoteCatalog catalog,
      bool Function() current,
      bool Function() reserve,
      {bool publish = false}) async {
    final selected = await showDialog<List<GitRemote>>(
        context: context,
        builder: (_) => GitRemotePicker(
            repository: '$label · $branch',
            catalog: catalog,
            push: true,
            publish: publish));
    if (selected == null || !current()) return null;
    if (selected.isNotEmpty) return (catalog, selected.single);
    final input = await _inputGitRemote(label, catalog, current);
    if (input == null || !reserve()) return null;
    await git.addRemote(catalog, input.name, input.url, current: current);
    if (!current()) return null;
    catalog = await git.remotes();
    final added = catalog.entries
        .where((r) => r.name == sanitizeRemoteName(input.name))
        .singleOrNull;
    if (added == null || !catalog.matchesNewPushTarget(added, input.url)) {
      throw GitError('新增的远端地址已变化，请重新选择推送目标。');
    }
    return (catalog, added);
  }

  Future<String?> _runGitPush(
      String command,
      GitCli git,
      String label,
      GitRemoteCatalog catalog,
      bool Function() current,
      bool Function() reserve,
      String? pushRemote,
      String? ref,
      {_GitRemoteSource? source}) async {
    final policy = command.endsWith('Force') ? _gitForcePolicy : null;
    if (policy != null && !policy.allowed) {
      throw GitError('请先在设置中启用 git.allowForcePush。');
    }
    if (catalog.entries.isEmpty) {
      final add = await showDialog<bool>(
          context: context,
          builder: (context) =>
              AlertDialog(title: const Text('此仓库没有可推送的远端。'), actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消')),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('添加远端…')),
              ]));
      if (add != true || !current()) return null;
      final input = await _inputGitRemote(label, catalog, current);
      if (input == null || !reserve()) return null;
      await git.addRemote(catalog, input.name, input.url, current: current);
      if (current()) await _offerGitAutoFetch(git.root);
      return '已添加远端 ${sanitizeRemoteName(input.name)}';
    }
    final GitPushPlan plan;
    if (command == 'git.pushTo' || command == 'git.pushToForce') {
      final before = await git.readStatus(hideUntracked: true);
      if (!current() || !mounted) return null;
      if (before.head == null || before.branch == 'HEAD') {
        throw GitError('请先检出有提交的本地分支再推送。');
      }
      final branch =
          ref == null ? before.branch : _pushRefBranch(ref, before.branch);
      final GitRemote remote;
      if (pushRemote == null) {
        final selected = await _pickGitPushRemote(
            git, label, before.branch, catalog, current, reserve);
        if (selected == null) return null;
        (catalog, remote) = selected;
      } else {
        final match =
            catalog.entries.where((r) => r.name == pushRemote).singleOrNull;
        if (match == null) throw GitError('找不到指定的推送远端。');
        remote = match;
      }
      if (!current()) return null;
      plan = policy == null
          ? await git.planPush(catalog, remote: remote, branch: branch)
          : await git.planForcePush(catalog,
              allowForcePush: policy.allowed,
              useForcePushWithLease: policy.lease,
              useForcePushIfIncludes: policy.includes,
              remote: remote,
              branch: branch);
      if (plan.head != before.head || plan.localBranch != before.branch) {
        throw GitError('推送前当前分支或提交已变化，请重新选择。');
      }
    } else if (policy != null) {
      plan = await git.planForcePush(catalog,
          allowForcePush: policy.allowed,
          useForcePushWithLease: policy.lease,
          useForcePushIfIncludes: policy.includes,
          followTags: command == 'git.pushWithTagsForce');
    } else {
      try {
        plan = await git.planPush(catalog,
            tags: command == 'git.pushTags',
            followTags: command == 'git.pushWithTags');
      } on GitError catch (error) {
        if (command != 'git.push' || error.diagnostic != 'noPushUpstream') {
          rethrow;
        }
        final state = await git.readStatus(hideUntracked: true);
        _checkPostTarget(source, state.branch, state.head);
        if (current()) {
          _offerGitPublish(
              git.root,
              label,
              state,
              source?.committed == true
                  ? '本地提交已完成。${error.message}'
                  : error.message);
        }
        return null;
      }
    }
    _checkPostTarget(source, plan.localBranch, plan.head);
    if (policy != null &&
        !await _confirmGitForcePush(git, label, plan, policy, current)) {
      return null;
    }
    if (!reserve()) return null;
    final verified = policy == null
        ? await git.push(plan, current: current)
        : await git.forcePush(plan, current: current);
    if (!current()) return null;
    final destination = plan.tags
        ? '${plan.remote.name} 的标签'
        : '${plan.remote.name}/${plan.branch}';
    const warning = '已推送，请刷新核对远端跟踪引用。';
    if (!verified ||
        _currentExplorerSettings.configuration
                .forResource()
                .getValue('git.showPushSuccessNotification') ==
            true) {
      _notifications.notify(
          severity: verified
              ? WorkbenchNotificationSeverity.info
              : WorkbenchNotificationSeverity.warning,
          source: 'Git',
          sourceId: 'alula.git',
          message: verified ? '推送成功。' : warning);
    }
    await _offerGitAutoFetch(git.root);
    return verified ? '已推送到 $destination' : warning;
  }
}
