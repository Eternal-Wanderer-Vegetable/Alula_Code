part of 'workbench_page.dart';

typedef GitForcePolicy = ({
  bool allowed,
  bool confirm,
  bool lease,
  bool includes,
});

extension _GitForceWorkbench on _WorkbenchPageState {
  bool get _allowGitForcePush =>
      _currentExplorerSettings.configuration
          .forResource()
          .getValue('git.allowForcePush') ==
      true;

  GitForcePolicy get _gitForcePolicy {
    final settings = _currentExplorerSettings.configuration.forResource();
    return (
      allowed: _allowGitForcePush,
      confirm: settings.getValue('git.confirmForcePush') != false,
      lease: settings.getValue('git.useForcePushWithLease') != false,
      includes: settings.getValue('git.useForcePushIfIncludes') != false,
    );
  }

  Future<bool> _confirmGitForcePush(GitCli git, String label, GitPushPlan plan,
      GitForcePolicy policy, bool Function() current) async {
    final path = _userSettingsPath;
    final target = plan.branch!;
    bool protected() {
      final rules = GitBranchProtection(_currentExplorerSettings.configuration
          .forResource(localFileUri(git.root))
          .getValue('git.branchProtection'));
      return rules.matches(plan.localBranch) || rules.matches(target);
    }

    final guarded = protected();
    // Recheck all settings after remote selection and after the modal. A
    // changed policy must never be used to relax an existing force plan.
    void check({bool remembered = false}) {
      final live = _gitForcePolicy;
      if (path != _userSettingsPath ||
          !live.allowed ||
          live.lease != policy.lease ||
          live.includes != policy.includes ||
          !remembered && live.confirm != policy.confirm ||
          guarded != protected()) {
        throw GitError('强制推送设置已变化，请重新确认目标和保护选项。');
      }
    }

    if (!current() || !mounted) return false;
    check();
    if (!policy.confirm) return true;
    final mode = switch (plan.forceMode!) {
      GitForcePushMode.force => '未启用租约，远端在确认期间新增的提交也可能被覆盖。',
      GitForcePushMode.lease => policy.includes
          ? '使用租约。当前 Git 版本低于 2.30，无法检查是否已纳入远端更改。'
          : '使用租约，目标分支变化时拒绝推送。',
      GitForcePushMode.leaseIfIncludes => '使用租约，并检查本地分支是否已纳入远端更改。',
    };
    final answer = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
              key: const ValueKey('git-force-confirm'),
              scrollable: true,
              title: const Text('强制推送会改写远端历史，是否继续？'),
              content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '$label · ${plan.localBranch} → ${plan.remote.name}/$target'),
                    SelectableText('本地提交  ${plan.head}'),
                    if (plan.lease case final lease?)
                      SelectableText(lease.isEmpty
                          ? '没有本地跟踪引用，仅允许新建远端分支。'
                          : '预期远端提交  $lease'),
                    const SizedBox(height: 12),
                    if (guarded) const Text('此操作涉及受保护的分支，请先核对推送权限。'),
                    if (plan.followTags) const Text('同时推送此分支可达且远端缺少的附注标签。'),
                    Text(mode),
                    const Text('其他人的提交可能丢失。请确认已与协作者协调。'),
                  ]),
              actions: [
                TextButton(
                    key: const ValueKey('git-force-cancel'),
                    autofocus: true,
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消')),
                TextButton(
                    key: const ValueKey('git-force-remember'),
                    onPressed: () => Navigator.pop(context, 'remember'),
                    child: const Text('强制推送并不再询问')),
                FilledButton(
                    key: const ValueKey('git-force-accept'),
                    onPressed: () => Navigator.pop(context, 'once'),
                    child: const Text('强制推送')),
              ],
            ));
    if (answer == null || !current()) return false;
    check();
    if (answer == 'remember') {
      try {
        await _updateSettingsJson(SettingsJsonWrite(SettingsJsonScope.user,
            JsoncPropertyEdit.set(['git.confirmForcePush'], false)));
        if (!current() || path != _userSettingsPath) return false;
        _reloadExplorerSettings(paths: {path, _defaultProfileSettingsPath});
      } on Exception {
        throw GitError('无法更新用户设置，已取消强制推送。');
      }
      if (!current()) return false;
      check(remembered: true);
    }
    return current();
  }
}
