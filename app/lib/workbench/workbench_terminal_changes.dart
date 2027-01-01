part of 'workbench_page.dart';

extension _WorkbenchTerminalChanges on _WorkbenchPageState {
  void _registerTerminalChangeCommands() {
    _commands.register(Command(
      id: showTerminalEnvironment,
      title: '显示环境贡献',
      category: '终端',
      enablement: 'terminalIsOpen && !terminalStarting',
      run: () => _showTerminalEnvironment(_commandTerminal),
    ));
  }

  Future<void> _showTerminalEnvironment(PanelTerminal? item) async {
    if (item != null && await _confirmEnvironmentRelaunch(item)) {
      await _relaunchTerminal(approved: true, target: item);
    }
  }

  Future<bool> _confirmEnvironmentRelaunch(PanelTerminal item) async {
    final changes = item.environmentChanges;
    final revision = _terminalEnvironmentEpoch;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('terminal-environment-dialog'),
        title: Text('终端 ${item.id} 的环境贡献'),
        content: Text([
          item.snapshot?.summary ?? '终端已退出',
          if (changes != null) ...[
            changes,
            '重新启动会结束当前进程和正在运行的任务。',
          ],
        ].join('\n')),
        actions: [
          TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(changes == null ? '关闭' : '保留当前会话')),
          if (changes != null && _terminalPanel.failed == null)
            FilledButton(
                key: const ValueKey('terminal-environment-relaunch'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('重新启动')),
        ],
      ),
    );
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        (item != _terminalPanel.active && item != _editorTerminal)) {
      return false;
    }
    if (_terminalPanel.inEditor(item)) {
      _focusTerminalInput(item);
    } else if (_terminalVisible) {
      _focusVisiblePanel();
    }
    return result == true &&
        revision == _terminalEnvironmentEpoch &&
        item.environmentChanges == changes &&
        _terminalPanel.failed == null;
  }

  void _cancelTerminalChanges() {
    _terminalEnvironmentEpoch++;
    _terminalEnvironmentTimer?.cancel();
    _terminalEnvironmentTimer = null;
  }

  void _scheduleTerminalChanges() {
    _cancelTerminalChanges();
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        (_terminalPanel.allSessions.isEmpty && !_terminalPanel.starting)) {
      return;
    }
    final revision = _terminalEnvironmentEpoch;
    _terminalEnvironmentTimer = Timer(const Duration(milliseconds: 300), () {
      _terminalEnvironmentTimer = null;
      if (!_checkingTerminalEnvironment) {
        unawaited(_checkTerminalChanges(revision));
      }
    });
  }

  Future<void> _checkTerminalChanges(int revision) async {
    final workspace = _quickOpenWorkspaceGeneration;
    final profile = _activeProfileId;
    final trust = _workspaceTrustGeneration;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        profile == _activeProfileId &&
        workspace == _quickOpenWorkspaceGeneration &&
        trust == _workspaceTrustGeneration &&
        revision == _terminalEnvironmentEpoch;
    _checkingTerminalEnvironment = true;
    try {
      await _terminalPanel.pendingLaunch;
      if (!current()) return;
      final config = _currentExplorerSettings.configuration;
      final probe = widget.terminalProfileProbe;
      for (final item in _terminalPanel.allSessions) {
        if (!current()) return;
        final previous = item.snapshot;
        if (previous == null || item.controller.closed) continue;
        bool live() =>
            current() && item.snapshot == previous && !item.controller.closed;
        final settings = config.forResource(previous.resourceUri);
        final launch = TerminalLaunchContext(
            window: _terminalPanel.window,
            profileId: profile,
            workspace: _workspaceRoot ?? 'empty-${_terminalPanel.window}',
            configuration: config,
            probe: probe,
            resourceUri: previous.resourceUri,
            userHome: probe
                    .environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ??
                Directory.current.path);
        try {
          final plan = await launch.resolve(
              profileName: item.name,
              literalDirectory: item.explorerCwd ?? item.splitDirectory?.path,
              contributions: _terminalPanel.contributions);
          if (!live()) continue;
          final next = plan.snapshot!;
          final changes = previous.changes(next);
          _terminalPanel.reportEnvironment(item, changes);
          if (changes == null ||
              _windowForTerminal(item) != null ||
              !previous.sameCommand(next) ||
              previous.root != next.root ||
              item.controller.hasWrittenData ||
              settings.getValue(
                      'terminal.integrated.environmentChangesRelaunch') !=
                  true ||
              !config.workspaceTrusted &&
                  settings.getValue(
                          'terminal.integrated.allowInUntrustedWorkspace') !=
                      true) {
            continue;
          }
          await _terminalPanel.refreshEnvironment(
              item,
              plan,
              () =>
                  live() &&
                  !_terminalConfirmationPending &&
                  _windowForTerminal(item) == null &&
                  !_openingExplorerTerminals);
        } on TerminalLaunchException {
          if (live()) _terminalPanel.reportEnvironment(item, '无法解析当前启动配置');
        } on StateError {
          if (live()) _terminalPanel.reportEnvironment(item, '无法应用环境贡献');
        }
      }
    } finally {
      _checkingTerminalEnvironment = false;
      if (revision != _terminalEnvironmentEpoch &&
          _terminalEnvironmentTimer == null &&
          workspace == _quickOpenWorkspaceGeneration) {
        _scheduleTerminalChanges();
      }
    }
  }
}
