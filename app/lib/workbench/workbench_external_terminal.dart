part of 'workbench_page.dart';

extension _WorkbenchExternalTerminal on _WorkbenchPageState {
  Future<void> _openExternalTerminal(
      {String? directory, bool Function()? targetCurrent}) async {
    if (_openingExternalTerminal ||
        _disposing ||
        _closingWorkbenchWindow ||
        _profileSwitchPending) {
      return;
    }
    final roots = _workspaceRoots;
    final profile = _activeProfileId;
    final generation = _quickOpenWorkspaceGeneration;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        _activeProfileId == profile &&
        _quickOpenWorkspaceGeneration == generation &&
        identical(roots, _workspaceRoots) &&
        (targetCurrent?.call() ?? true);
    _openingExternalTerminal = true;
    try {
      var cwd = directory;
      if (cwd == null && roots.paths.length > 1) {
        await QuickInput.show(context,
            hint: '选择工作区文件夹',
            topInset: _quickAccessTopInset,
            position: _quickInputPosition,
            restoreFocus: QuickInput.externalFocus(),
            items: [
              for (final root in roots.paths)
                QuickItem(
                    label: roots.label(root),
                    description: roots.duplicateLabelDescription(root) ?? root,
                    onRun: () async => cwd = root),
            ]);
        if (cwd == null || !current()) return;
      }
      cwd ??= roots.primary;
      final file = _active?.path;
      if (cwd == null && file != null && p.isAbsolute(file)) {
        cwd = p.dirname(file);
      }
      final debian =
          Platform.isLinux && await File('/etc/debian_version').exists();
      if (!current()) return;
      final plan = ExternalTerminalLaunch.resolve(
          settings: _readExplorerSettings().configuration.forUser(),
          host: widget.terminalProfileProbe.environment,
          directory: cwd,
          platform: Platform.operatingSystem,
          debian: debian);
      final launch = widget.externalTerminalLauncher;
      if (launch != null) {
        await launch(plan);
      } else {
        await plan.start(isCurrent: current);
      }
    } on ExternalTerminalFailure catch (error) {
      if (current()) _profileWarning(error.message);
    } on TimeoutException {
      if (current()) _profileWarning('启动外部终端超时，请检查目录和程序路径');
    } on Object {
      if (current()) _profileWarning(ExternalTerminalFailure.launch.message);
    } finally {
      _openingExternalTerminal = false;
    }
  }
}
