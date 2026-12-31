part of 'workbench_page.dart';

extension _WorkbenchTerminalExplorer on _WorkbenchPageState {
  bool _canOpenExplorerTerminal(WorkspaceConfiguration config, String cwd) {
    if (!p.isAbsolute(cwd) ||
        config.rootForResource(localFileUri(cwd)) == null) {
      _profileWarning('所选目录已不在当前工作区中');
      return false;
    }
    if (!config.workspaceTrusted &&
        config
                .forResource(localFileUri(cwd))
                .getValue('terminal.integrated.allowInUntrustedWorkspace') !=
            true) {
      _profileWarning('受限模式下无法在所选目录启动终端。请先在“管理工作区信任”中确认信任。');
      return false;
    }
    return true;
  }

  Future<void> _openExplorerTerminals(
      TreeNode node, List<String> paths, bool Function() isCurrent) async {
    final override = widget.openIntegratedTerminal;
    if (override == null && !Platform.isWindows) {
      _profileWarning('当前平台尚不支持集成终端');
      return;
    }
    if (_openingExplorerTerminals || _terminalPanel.starting) {
      _profileWarning('正在启动终端，请稍后再试');
      return;
    }
    final profile = _activeProfileId;
    final trust = _workspaceTrustGeneration;
    bool current() =>
        isCurrent() &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        profile == _activeProfileId &&
        trust == _workspaceTrustGeneration;
    _openingExplorerTerminals = true;
    try {
      final opened = <String>{};
      for (final path in paths) {
        if (!current()) return;
        // Keep the original single-target embedding hook synchronous up to
        // dispatch. The built-in host rechecks every selected resource.
        var directory = node.isDir;
        if (override == null || paths.length > 1) {
          FileSystemEntityType type;
          try {
            type = await FileSystemEntity.type(path)
                .timeout(const Duration(seconds: 3));
          } on FileSystemException {
            type = FileSystemEntityType.notFound;
          } on TimeoutException {
            type = FileSystemEntityType.notFound;
          }
          if (!current()) return;
          directory = type == FileSystemEntityType.directory;
          if (!directory && type != FileSystemEntityType.file ||
              _pathsEqual(path, node.path) && directory != node.isDir) {
            _profileWarning('无法打开终端，所选文件或目录已变化或不可访问：$path');
            continue;
          }
        }
        final cwd = WorkbenchPathActions.terminalWorkingDirectory(path,
            isDirectory: directory);
        // The pinned externalTerminal handler returns on the first repeated cwd.
        if (!opened.add(cwd)) return;
        if (override != null) {
          await override(
            cwd: cwd,
            openGitSession: ({bool strictEnv = false}) async {
              if (strictEnv || !current()) return null;
              final root = _gitRepositories.ownerOf(cwd);
              return root == null ? null : _gitTerminals.open(root);
            },
          );
          continue;
        }
        if (_terminalPanel.starting) {
          _profileWarning('另一个终端正在启动，已停止打开剩余目录');
          return;
        }
        final before = _terminalPanel.items;
        await _selectTerminalProfile(
            save: false,
            useDefault: true,
            explorerCwd: cwd,
            activate: paths.length == 1 ||
                _pathsEqual(cwd, node.path) ||
                _pathsEqual(cwd, p.dirname(node.path)));
        if (!current() ||
            !_terminalPanel.items.any((item) => !before.contains(item))) {
          return;
        }
      }
    } finally {
      _openingExplorerTerminals = false;
    }
  }
}
