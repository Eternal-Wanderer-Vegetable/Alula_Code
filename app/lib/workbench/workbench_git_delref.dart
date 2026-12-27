part of 'workbench_page.dart';

extension _GitRemoteDeleteWorkbench on _WorkbenchPageState {
  Future<GitRemoteDeletePlan?> _pickRemoteDeletePlan(GitCli git, String label,
      GitRemoteCatalog catalog, bool Function() current,
      {required bool tag, GitGraphBranch? graph}) async {
    if (catalog.entries.isEmpty) throw GitError('此仓库没有远端。');
    final settings = _currentExplorerSettings.configuration
        .forResource(localFileUri(git.root));
    final details = settings.getValue('git.showReferenceDetails') == true;
    final List<GitRemoteDeletePlan> choices;
    final String hint;
    if (tag) {
      final remotes = catalog.entries.where(catalog.supportsPush).toList();
      if (remotes.isEmpty) throw GitError('没有可用于删除标签的远端，请检查推送地址。');
      final selection = remotes.length == 1
          ? remotes
          : await showDialog<List<GitRemote>>(
              context: context,
              builder: (_) => GitRemotePicker(
                  repository: label,
                  catalog: catalog,
                  push: true,
                  deleteTag: true));
      if (selection == null || !current()) return null;
      final remote = selection.single;
      choices =
          await git.remoteTagsForDeletion(catalog, remote, current: current);
      if (!current()) return null;
      if (choices.isEmpty) throw GitError('远端 ${remote.name} 没有标签。');
      hint = '选择要从 ${remote.name} 删除的标签 · $label';
    } else {
      choices = await git.remoteBranchesForDeletion(catalog,
          current: current,
          alphabetical:
              settings.getValue('git.branchSortOrder') == 'alphabetically');
      if (!current()) return null;
      if (graph != null) {
        // A stale graph action must never fall back to a fresh picker.
        for (final item in choices) {
          if (graph.root == item.root &&
              graph.id == item.objectId &&
              graph.ref == 'refs/remotes/${item.remote.name}/${item.name}') {
            return item;
          }
        }
        throw GitError('远端分支已变化或不可删除，请检查当前上游并刷新提交图。');
      }
      if (choices.isEmpty) throw GitError('没有可删除的远端分支，请先获取并检查当前上游和远端地址。');
      hint = '选择要删除的远端分支 · $label';
    }
    if (!mounted || !current()) return null;
    GitRemoteDeletePlan? selection;
    final length = _multiShort(git.root);
    await QuickInput.show(context,
        hint: hint,
        topInset: _quickAccessTopInset,
        position: _quickInputPosition,
        items: [
          for (final item in choices)
            QuickItem(
                label: tag ? item.name : '${item.remote.name}/${item.name}',
                description: details
                    ? item.objectId
                        .substring(0, length.clamp(1, item.objectId.length))
                    : null,
                detail: !details || item.summary == null
                    ? null
                    : '${item.summary!.author} · ${item.summary!.subject}',
                onRun: () async {
                  selection = item;
                }),
        ]);
    return selection;
  }

  Future<bool> _confirmRemoteGitDelete(GitRemoteDeletePlan plan) async {
    final settings = _currentExplorerSettings.configuration
        .forResource(localFileUri(plan.root));
    final protected = !plan.isTag &&
        GitBranchProtection(settings.getValue('git.branchProtection'))
            .matches(plan.name);
    final kind = plan.isTag ? '标签' : '分支';
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            key: const ValueKey('git-delete-remote-confirm'),
            title: Text('删除远端$kind？'),
            scrollable: true,
            content: SizedBox(
                width: 520,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('仓库  ${plan.root}'),
                      Text('远端  ${plan.remote.name}'),
                      Text(plan.remote.pushUrl),
                      const SizedBox(height: 12),
                      Text(plan.ref,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      SelectableText(plan.objectId),
                      const SizedBox(height: 12),
                      if (protected) const Text('此分支匹配本地的受保护分支规则，请确认你有权删除它。'),
                      if (!plan.isTag)
                        Text(
                            '成功后会移除本地跟踪引用 refs/remotes/${plan.remote.name}/${plan.name}。'),
                      const Text('本地同名分支、标签和其他远端上的引用会保留。'),
                    ])),
            actions: [
              TextButton(
                  key: const ValueKey('git-delete-remote-cancel'),
                  autofocus: true,
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消')),
              FilledButton(
                  key: const ValueKey('git-delete-remote-accept'),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text('删除远端$kind')),
            ],
          ),
        ) ==
        true;
  }

  Future<String?> _deleteRemoteGitRef(
      GitCli git,
      String label,
      GitRemoteCatalog catalog,
      bool Function() current,
      bool Function() reserve,
      {required bool tag,
      GitGraphBranch? graph}) async {
    final plan = await _pickRemoteDeletePlan(git, label, catalog, current,
        tag: tag, graph: graph);
    if (plan == null || !current()) return null;
    if (!tag) await git.verifyRemoteBranch(plan, current: current);
    if (!mounted || !current() || !await _confirmRemoteGitDelete(plan)) {
      return null;
    }
    if (!reserve()) throw GitError('仓库已变化或正在执行其他操作，请重新选择。');
    await git.deleteRemoteRef(plan, current: current);
    return '已删除远端${tag ? '标签' : '分支'} ${plan.remote.name} · ${plan.ref}';
  }
}
