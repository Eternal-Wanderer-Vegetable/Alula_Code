part of 'workbench_page.dart';

extension _GitInterruptWorkbench on _WorkbenchPageState {
  void _reportGitPushInterruption(
      GitPushInterrupted error, String label, String prefix) {
    final check = error.check;
    final generation = _quickOpenWorkspaceGeneration;
    final target =
        check == null ? label : '$label · ${check.head.substring(0, 8)}';
    var consumed = false;
    _notifications.notify(
      severity: WorkbenchNotificationSeverity.warning,
      source: '源代码管理',
      sourceId: 'alula.git',
      message: '[$target] $prefix${error.message}',
      actions: [
        if (check != null)
          WorkbenchNotificationAction(
            label: '再次核对远端分支',
            key: 'git-verify-push',
            run: () async {
              if (consumed) return;
              consumed = true;
              await _verifyGitPush(check, label, generation);
            },
          ),
        WorkbenchNotificationAction(
          label: '刷新仓库状态',
          key: _WorkbenchPageState._workspaceRetryActionKey,
          run: () => _retryGitOutput(label),
        ),
      ],
    );
  }

  Future<void> _verifyGitPush(
      GitPushCheck check, String label, int generation) async {
    // A notification can outlive the original workbench or repository.
    // Only the original destination is eligible, even after a selection change.
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        generation == _quickOpenWorkspaceGeneration &&
        _currentExplorerSettings.workspaceTrusted &&
        _gitSelection.open.contains(check.root) &&
        _gitOutput.rootFor(label) == check.root &&
        _gitEnabled(check.root);
    if (!current()) return;
    final git = _timelineGitForDirectory(check.root);
    final verification = await git.verifyPush(check, current: current);
    if (!current()) return;
    _setGitPushOutcome(label, verification, '');
    _notifications.notify(
      severity: verification == GitPushVerification.matches
          ? WorkbenchNotificationSeverity.info
          : WorkbenchNotificationSeverity.warning,
      source: '源代码管理',
      sourceId: 'alula.git',
      message:
          '[$label · ${check.head.substring(0, 8)}] ${gitPushVerificationMessage(verification)}',
    );
  }
}
