part of 'workbench_page.dart';

/// Keep foreground reservations synchronous, even for a command that returns
/// without ever launching Git. Releasing the reservation wakes due work.
final class _GitWriteLocks {
  _GitWriteLocks(this._background);

  final GitAutoFetchScheduler _background;
  final _roots = <String>{};

  bool contains(String? root) => _roots.contains(root);

  bool add(String root) {
    if (!_roots.add(root)) return false;
    if (_background.running(root)) unawaited(_background.interrupt(root));
    return true;
  }

  void remove(String root) {
    if (_roots.remove(root)) _background.idle();
  }
}

extension _GitAutoFetchWorkbench on _WorkbenchPageState {
  bool _gitAutoFetchBusy(String root) =>
      _disposing ||
      _closingWorkbenchWindow ||
      _gitRefreshCommands != null ||
      _manualGitRemoteRoot == root ||
      _gitWrites.contains(root);

  void _syncGitAutoFetch() {
    if (_disposing || _closingWorkbenchWindow) return;
    final settings = _currentExplorerSettings;
    final config = settings.configuration;
    final roots = _gitInstallation?.path != null && settings.workspaceTrusted
        ? _gitSelection.open.where(_gitEnabled).toList()
        : const <String>[];
    _gitAutoFetchPrompt.retain(roots);
    _gitAutoFetch.retain(roots);
    _gitAutoFetch.setFocused(_mainWindowFocused != false);
    _gitAutoFetch.setMetered(
        config.forResource().getValue('network.meteredConnection') == 'on');
    for (final root in roots) {
      final resource = config.forResource(localFileUri(root));
      _gitAutoFetch.configure(root,
          mode: resource.getValue('git.autofetch'),
          period: resource.getValue('git.autofetchPeriod'));
    }
  }

  // Scope command tickets to one attempt. Background requests never inherit
  // a foreground askpass panel or expose a credential prompt through Output.
  Future<GitAutoFetchOutcome> _runGitAutoFetch(
      String root, bool all, bool Function() current) async {
    final core = _core;
    final tool = _gitInstallation;
    bool live() =>
        current() &&
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        _currentExplorerSettings.workspaceTrusted &&
        _gitSelection.open.contains(root) &&
        _gitEnabled(root);

    if (core == null || tool == null || tool.path == null || !live()) {
      return GitAutoFetchOutcome.cancelled;
    }
    final owner = _gitAutoFetchOwners[root] = AlulaGitRunner(core);
    final git = GitCli(
        root: root, commands: owner, resolveInstallation: () async => tool);
    try {
      final settings = _currentExplorerSettings.configuration
          .forResource(localFileUri(root));
      var changed = false;
      final result = await git.autoFetch(
          all: all,
          onReferencesChanged: () => changed = true,
          prune: settings.getValue('git.pruneOnFetch') == true,
          current: live);
      if (!live()) return GitAutoFetchOutcome.cancelled;
      if (result == GitAutoFetchOutcome.noRemote) return result;
      if (result == GitAutoFetchOutcome.success) {
        await _offerGitAutoFetch(root);
      }
      // A failed multi-remote fetch can still advance an upstream ref.
      if (changed && live() && result != GitAutoFetchOutcome.cancelled) {
        if (_gitSelection.active == root) _gitGraph.currentState?.refresh();
        await _refreshGitVisibility([root]);
      }
      return result;
    } finally {
      _gitAutoFetchOwners.remove(root);
      owner.close();
    }
  }

  Future<void> _offerGitAutoFetch(String root) async {
    final path = _userSettingsPath;
    bool live() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        path == _userSettingsPath &&
        _gitSelection.open.contains(root) &&
        _currentExplorerSettings.workspaceTrusted &&
        _gitEnabled(root);
    if (!live()) return;
    final mode = _currentExplorerSettings.configuration
        .forResource(localFileUri(root))
        .getValue('git.autofetch');
    await _gitAutoFetchPrompt.offer(root, path,
        enabled: mode == true || mode == 'all', enable: () async {
      if (!live()) return;
      try {
        await _updateSettingsJson(SettingsJsonWrite(SettingsJsonScope.user,
            JsoncPropertyEdit.set(['git.autofetch'], true)));
        if (live()) {
          _reloadExplorerSettings(paths: {path, _defaultProfileSettingsPath});
        }
      } on Exception {
        if (live()) _gitViewFailure('无法启用自动获取，请检查用户设置。');
      }
    });
  }
}
