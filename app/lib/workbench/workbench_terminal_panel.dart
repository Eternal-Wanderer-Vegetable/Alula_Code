part of 'workbench_page.dart';

extension _WorkbenchTerminalPanel on _WorkbenchPageState {
  bool get _terminalVisible =>
      !_layout.isCollapsed('panel') &&
      _panelTab.index == PanelViewTab.terminal.index &&
      !(_layout.root.panelGroupCollapsedPanes[PanelViewTab.terminal]
              ?.contains(panelGroupOriginalPane) ??
          false);

  void _syncTerminalContext() {
    if (!mounted || _disposing) return;
    final count = _terminalPanel.items.length;
    final focus = _mainWindowFocused != false &&
        _terminalVisible &&
        _terminalPanel.focus.hasFocus &&
        count != 0;
    _commands.context.setValues({
      'terminalProcessSupported': Platform.isWindows,
      'terminalIsOpen': count > 0,
      'terminalCount': count,
      'terminalGroupCount': count,
      'terminalViewShowing': _terminalVisible,
      'terminalFocus': focus,
      'terminalFocusInAny': focus,
      'terminalTabsFocus': _terminalVisible && _terminalPanel.tabFocus.hasFocus,
      'terminalTabsSingularSelection': _terminalPanel.selectedTabs.length == 1,
      'isTerminalTabsNarrow': _terminalPanel.tabsNarrow,
      'terminalTabsMouse': _terminalPanel.tabsMouse,
      'terminalHasBeenCreated': _terminalPanel.created,
      'terminalStarting': _terminalPanel.starting,
      'terminalLaunchFailed': _terminalPanel.failed != null,
    });
  }

  void _registerTerminalPanelCommands() {
    _registerTerminalIdentityCommands();
    _registerTerminalEntryCommands();
    _registerTerminalChangeCommands();
    void register(String id, String title, Future<void> Function() run,
        {String? enablement, Future<void> Function(Object?)? arguments}) {
      _commands.register(Command(
          id: id,
          title: title,
          category: '终端',
          run: run,
          shortcut: _keybindings.shortcutFor(id),
          enablement: enablement,
          runWithArguments: arguments));
    }

    register(toggleTerminalCommand, '切换终端', () async {
      if (_terminalVisible) {
        _togglePanel();
      } else {
        await _showTerminal();
      }
    });
    register(focusTerminalCommand, '聚焦终端', _showTerminal);
    register(focusTerminalTabsCommand, '聚焦终端标签', () async {
      if (_terminalVisible && _terminalPanel.tabFocus.context != null) {
        _terminalPanel.tabFocus.requestFocus();
      }
    }, enablement: 'terminalIsOpen');
    _commands.register(Command(
        id: killTerminalTabsCommand,
        title: '终止选中的终端',
        category: '终端',
        showInPalette: false,
        enablement: 'terminalIsOpen && !terminalStarting',
        run: () => _killTerminalTabs(_terminalPanel.tabTargets())));
    register(newTerminalCommand, '新建终端', _createTerminal,
        enablement: 'terminalProcessSupported && !terminalStarting');
    const canClose =
        '(terminalIsOpen || terminalLaunchFailed) && !terminalStarting';
    register(closeTerminalCommand, '终止活动终端', () => _killTerminals(all: false),
        enablement: canClose);
    register(killAllTerminalsCommand, '终止所有终端', () => _killTerminals(all: true),
        enablement: canClose);
    register(relaunchTerminalCommand, '重新启动活动终端', _relaunchTerminal,
        enablement: canClose);
    for (final (id, label, step) in [
      (previousTerminalCommand, '聚焦上一个终端', -1),
      (nextTerminalCommand, '聚焦下一个终端', 1)
    ]) {
      register(id, label, () async {
        _terminalPanel.cycle(step);
        _revealTerminal();
      }, enablement: 'terminalIsOpen');
    }
    register(switchTerminalCommand, '切换活动终端',
        () => _runQuickOpenAction(_terminalPrefix),
        enablement: 'terminalIsOpen', arguments: (value) async {
      if (value == null) {
        await _runQuickOpenAction(_terminalPrefix);
      } else if (value is int) {
        _switchTerminal(value);
      }
    });
  }

  void _switchTerminal(int id) {
    if (!mounted ||
        _disposing ||
        !_terminalPanel.items.any((item) => item.id == id)) {
      return;
    }
    _terminalPanel.select(id);
    _revealTerminal();
  }

  void _revealTerminal({bool focus = true}) {
    const tab = PanelViewTab.terminal;
    _layout.showRegion('panel');
    _panelTab.index = tab.index;
    _layout.setPanelGroupPaneCollapsed(tab, panelGroupOriginalPane, false);
    if (focus) _focusVisiblePanel();
  }

  Future<void> _showTerminal() async {
    if (Platform.isWindows &&
        _terminalPanel.active == null &&
        !_terminalPanel.starting) {
      await _createTerminal();
    } else {
      _revealTerminal();
    }
  }

  Future<void> _createTerminal() async {
    _revealTerminal();
    await _selectTerminalProfile(save: false, useDefault: true);
  }

  Future<void> _launchTerminal(
      TerminalProfileLaunch item, WorkspaceConfiguration config,
      {PanelTerminal? replace,
      String? waitMessage,
      String? explorerCwd,
      bool Function()? targetCurrent,
      bool activate = true}) async {
    if (item.location == 'editor') {
      _profileWarning('当前仅支持在面板中新建终端');
      return;
    }
    final profile = _activeProfileId;
    final generation = _quickOpenWorkspaceGeneration;
    final trust = _workspaceTrustGeneration;
    final roots = _workspaceRoots;
    final resource = explorerCwd ?? _active?.path;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        profile == _activeProfileId &&
        generation == _quickOpenWorkspaceGeneration &&
        trust == _workspaceTrustGeneration &&
        roots == _workspaceRoots &&
        (targetCurrent?.call() ?? true);
    _revealTerminal(focus: activate);
    final probe = widget.terminalProfileProbe;
    final launch = TerminalLaunchContext(
        window: _terminalPanel.window,
        profileId: profile,
        workspace: _workspaceRoot ?? 'empty-${_terminalPanel.window}',
        configuration: config,
        probe: probe,
        resourceUri: replace == null
            ? (resource == null ? null : _pathToUri(resource))
            : replace.snapshot?.resourceUri,
        userHome:
            probe.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ??
                Directory.current.path);
    final root =
        config.rootForResource(launch.resourceUri) ?? config.roots.primary;
    final preferences =
        config.forResource(root == null ? null : localFileUri(root));
    await _terminalPanel.launch(
        item.name,
        () => launch.resolve(
            literalDirectory: explorerCwd,
            contributions: _terminalPanel.contributions,
            profileName: item.name,
            confirmedUnsafePath: item.shell.unsafePath),
        current,
        identify: (plan) => TerminalIdentity(
            profile: item.name,
            executable: plan.executable,
            cwd: plan.cwd,
            home: launch.userHome,
            root: root,
            windows: Platform.isWindows,
            overrideName: item.shell.settings['overrideName'] == true,
            icon: item.shell.settings['icon'] == null ? null : item.icon,
            color: item.color,
            setting: (key) =>
                preferences.getValue('terminal.integrated.tabs.$key')),
        replace: replace,
        explorerCwd: explorerCwd,
        activate: activate,
        waitMessage: waitMessage);
    if (!current()) return;
    if (_terminalPanel.problem case final message?) _profileWarning(message);
    if (activate && _terminalVisible) _focusVisiblePanel();
  }

  Object? _terminalSetting(String name) => _readExplorerSettings()
      .configuration
      .forResource()
      .getValue('terminal.integrated.$name');

  Future<bool> _confirmTerminalClose(List<PanelTerminal> sessions,
      {required bool window}) async {
    if (_terminalConfirmationPending) return false;
    final live = sessions.where((s) => !s.controller.closed).toList();
    if (live.isEmpty) return true;
    final policy = _terminalSetting(window ? 'confirmOnExit' : 'confirmOnKill');
    if (window
        ? policy != 'always' && policy != 'hasChildProcesses'
        : policy != 'panel' && policy != 'always') {
      return true;
    }
    _terminalConfirmationPending = true;
    try {
      if (!window || policy != 'always') {
        final names = _terminalSetting('ignoreProcessNames');
        final ignored =
            names is List ? names.whereType<String>().toSet() : <String>{};
        final busy = await Future.wait(
            live.map((s) => s.controller.hasChildProcesses(ignored)));
        if (!busy.contains(true)) return true;
      }
      if (!mounted || _disposing) return false;
      final remaining = live
          .where(
              (s) => _terminalPanel.items.contains(s) && !s.controller.closed)
          .length;
      if (remaining == 0) return true;
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  key: const ValueKey('terminal-confirm'),
                  title: Text(window ? '关闭窗口并终止终端？' : '终止终端？'),
                  content: Text([
                    if (!window && live.length == 1) live.single.label,
                    '将终止 $remaining 个终端及其运行的进程。',
                  ].join('\n')),
                  actions: [
                    TextButton(
                        autofocus: true,
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消')),
                    FilledButton(
                        key: const ValueKey('terminal-confirm-accept'),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('终止'))
                  ]));
      if (confirmed != true &&
          mounted &&
          !_disposing &&
          _terminalVisible &&
          _terminalPicker == null) {
        _focusVisiblePanel();
      }
      return confirmed == true && mounted && !_disposing;
    } finally {
      _terminalConfirmationPending = false;
    }
  }

  Future<void> _killTerminals(
      {required bool all, PanelTerminal? target}) async {
    if (_closingWorkbenchWindow || _terminalConfirmationPending) return;
    if (target != null && !_terminalPanel.items.contains(target)) return;
    final active = target ?? _terminalPanel.active;
    final targets = all ? _terminalPanel.items : [if (active != null) active];
    if (!await _confirmTerminalClose(targets, window: false) ||
        !mounted ||
        _disposing) {
      return;
    }
    if (target == null && _terminalPanel.failed != null) {
      _terminalPanel.dismissFailure();
    }
    await Future.wait(targets.map(_terminalPanel.remove));
    _afterTerminalClose(focus: target == null);
  }

  void _afterTerminalClose({required bool focus}) {
    if (!mounted ||
        _disposing ||
        !_terminalVisible ||
        _closingWorkbenchWindow) {
      return;
    }
    if (_terminalPanel.active == null &&
        _terminalPanel.failed == null &&
        !_terminalPanel.starting &&
        _terminalSetting('hideOnLastClosed') != false) {
      _togglePanel();
    } else if (focus) {
      _focusVisiblePanel();
    }
  }

  void _terminalExited(PanelTerminal session) {
    if (!mounted || _disposing) return;
    final active = _terminalPanel.active == session;
    final code = session.controller.exit?['code'];
    final status = code ??
        session.controller.exit?['signal'] ??
        session.controller.error ??
        '未知';
    if (code != 0 && _terminalSetting('showExitAlert') != false) {
      _profileWarning('终端进程已退出，状态为 $status');
    }
    unawaited(_terminalPanel.remove(session));
    _afterTerminalClose(focus: active && _terminalPanel.focus.hasFocus);
  }

  Future<void> _relaunchTerminal({bool approved = false}) async {
    final failed = _terminalPanel.failed;
    final old = failed == null ? _terminalPanel.active : null;
    final name = failed?.name ?? old?.name;
    if (name == null ||
        _terminalConfirmationPending ||
        _closingWorkbenchWindow) {
      return;
    }
    if (!approved &&
        old != null &&
        old.environmentChanges != null &&
        !await _confirmEnvironmentRelaunch(old)) {
      return;
    }
    await _selectTerminalProfile(
        save: false,
        replace: old,
        explorerCwd: failed?.explorerCwd ?? old?.explorerCwd,
        arguments: {
          'profileName': name,
          'waitOnExit': failed?.waitMessage ?? old?.waitMessage,
        });
  }

  Future<void> _killTerminalTabs(List<PanelTerminal> targets) async {
    // Keep the actual instances across prompts. A relaunched terminal may
    // reuse a UI id and an unrelated terminal may move into the same row.
    if (_terminalConfirmationPending ||
        _terminalPanel.starting ||
        _terminalPanel.closingTabs ||
        targets.isEmpty) {
      return;
    }
    _terminalPanel.closingTabs = true;
    try {
      for (final target in targets) {
        if (!mounted || _disposing || _closingWorkbenchWindow) return;
        if (_terminalPanel.items.contains(target)) {
          await _killTerminals(all: false, target: target);
        }
      }
    } finally {
      _terminalPanel.closingTabs = false;
    }
    if (!mounted || _disposing || !_terminalVisible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _disposing || !_terminalVisible) return;
      if (_terminalPanel.tabFocus.context != null) {
        _terminalPanel.tabFocus.requestFocus();
      } else if (_terminalPanel.active != null) {
        _focusVisiblePanel();
      }
    });
  }

  Widget _buildTerminalPanel() => TerminalPanel(
      vertical: _layout.panelPosition == PanelPosition.left ||
          _layout.panelPosition == PanelPosition.right,
      option: (key) => _currentExplorerSettings.configuration
          .forResource()
          .getValue('terminal.integrated.tabs.$key'),
      closeTabs: (targets) => unawaited(_killTerminalTabs(targets)),
      model: _terminalPanel,
      colors: _terminalIconColors(),
      edit: (id) => _runCommand(id),
      supported: Platform.isWindows,
      create: () => _runCommand(newTerminalCommand),
      choose: () => _runCommand(newTerminalWithProfile),
      retry: () => _runCommand(relaunchTerminalCommand),
      kill: () => _runCommand(closeTerminalCommand),
      select: (id) => _runCommand(switchTerminalCommand, arguments: id));
}
