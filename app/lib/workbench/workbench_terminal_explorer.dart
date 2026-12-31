part of 'workbench_page.dart';

typedef _TerminalTargets = ({
  TreeNode node,
  List<String> paths,
  bool Function() current,
});

extension _WorkbenchTerminalExplorer on _WorkbenchPageState {
  String? _terminalTargetPath(Object? value) {
    if (value is Map) value = value['rootUri'];
    if (value is TreeNode) value = value.path;
    if (value is Uri || value is String && value.startsWith('file:')) {
      try {
        value = localPathFromFileUri(value.toString());
      } on FormatException {
        return null;
      }
    }
    return value is String && p.isAbsolute(value) && !value.contains('\x00')
        ? value
        : null;
  }

  Future<void> _routeTerminal(TerminalRoute route, List<Object?> args) async {
    if (!mounted || _disposing || _closingWorkbenchWindow) return;
    final roots = _workspaceRoots;
    final generation = _quickOpenWorkspaceGeneration;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        generation == _quickOpenWorkspaceGeneration &&
        identical(roots, _workspaceRoots);
    final target = args.firstOrNull;
    if (route.scm) {
      // A context menu identifies one provider. For a multi-provider
      // invocation, only the integrated command consults the focused row.
      var root = _terminalTargetPath(target);
      if (!route.external && args.length > 1) {
        root = _gitRepositoryFocus.hasFocus ? _gitSelection.focused : null;
        if (root == null || !args.map(_terminalTargetPath).contains(root)) {
          return;
        }
      }
      if (root == null) return;
      final path = root;
      bool open() =>
          current() &&
          _gitSelection.open.contains(path) &&
          _gitRepositories.roots.contains(path);
      if (!open()) return;
      final request = (
        node: TreeNode(name: p.basename(path), path: path, isDir: true),
        paths: [path],
        current: open,
      );
      await _commands.execute(
          (route.external
                  ? TerminalRoute.externalApp
                  : TerminalRoute.integrated)
              .id,
          arguments: request);
      return;
    }
    if (target is _TerminalTargets) {
      if (target.current()) {
        await _openExplorerTerminals(target.node, target.paths, target.current,
            external: route.external);
      }
      return;
    }
    final path = _terminalTargetPath(
        target ?? _explorerMultiSelection.firstOrNull ?? _active?.path);
    if (path == null) return;
    final selected = _explorerMultiSelection.contains(path)
        ? List<String>.of(_explorerMultiSelection)
        : [path];
    final node = target is TreeNode
        ? target
        : TreeNode(name: p.basename(path), path: path, isDir: false);
    await _openExplorerTerminals(node, selected, current,
        external: route.external, resolveTarget: target is! TreeNode);
  }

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
      TreeNode node, List<String> paths, bool Function() isCurrent,
      {required bool external, bool resolveTarget = false}) async {
    final override = external ? null : widget.openIntegratedTerminal;
    if (!external && override == null && !Platform.isWindows) {
      _profileWarning('当前平台尚不支持集成终端');
      return;
    }
    if (_openingExplorerTerminals ||
        (external ? _openingExternalTerminal : _terminalPanel.starting)) {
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
        if (override == null || resolveTarget || paths.length > 1) {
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
              !resolveTarget &&
                  _pathsEqual(path, node.path) &&
                  directory != node.isDir) {
            _profileWarning('无法打开终端，所选文件或目录已变化或不可访问：$path');
            continue;
          }
        }
        final cwd = WorkbenchPathActions.terminalWorkingDirectory(path,
            isDirectory: directory);
        // The two pinned handlers differ on A, A, B. External still opens B.
        if (!opened.add(cwd)) {
          if (external) continue;
          return;
        }
        if (external) {
          await _openExternalTerminal(directory: cwd, targetCurrent: current);
          continue;
        }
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
            targetCurrent: current,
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
