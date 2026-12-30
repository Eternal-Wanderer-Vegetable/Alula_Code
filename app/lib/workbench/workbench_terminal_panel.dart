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
    final focus =
        _terminalVisible && _terminalPanel.focus.hasFocus && count != 0;
    _commands.context.setValues({
      'terminalProcessSupported': Platform.isWindows,
      'terminalIsOpen': count > 0,
      'terminalCount': count,
      'terminalGroupCount': count,
      'terminalViewShowing': _terminalVisible,
      'terminalFocus': focus,
      'terminalFocusInAny': focus,
      'terminalHasBeenCreated': _terminalPanel.created,
      'terminalStarting': _terminalPanel.starting,
    });
  }

  void _registerTerminalPanelCommands() {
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
    register(newTerminalCommand, '新建终端', _createTerminal,
        enablement: 'terminalProcessSupported && !terminalStarting');
    register(closeTerminalCommand, '终止活动终端', () async {
      final session = _terminalPanel.active;
      if (session == null) return;
      await _terminalPanel.remove(session);
      if (mounted && !_disposing && _terminalVisible) _focusVisiblePanel();
    }, enablement: 'terminalIsOpen');
    for (final (id, label, step) in [
      (previousTerminalCommand, '聚焦上一个终端', -1),
      (nextTerminalCommand, '聚焦下一个终端', 1)
    ]) {
      register(id, label, () async {
        _terminalPanel.cycle(step);
        _revealTerminal();
      }, enablement: 'terminalIsOpen');
    }
    register(
        switchTerminalCommand,
        '切换活动终端',
        () async {
          final items = _terminalPanel.items;
          await QuickInput.show(context,
              position: _quickInputPosition,
              hint: '选择终端',
              items: [
                for (final item in items)
                  QuickItem(
                      label: item.label,
                      initiallyActive: item == _terminalPanel.active,
                      onRun: () async => _switchTerminal(item.id))
              ]);
        },
        enablement: 'terminalIsOpen',
        arguments: (value) async {
          if (value is int) _switchTerminal(value);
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

  void _revealTerminal() {
    const tab = PanelViewTab.terminal;
    _layout.showRegion('panel');
    _panelTab.index = tab.index;
    _layout.setPanelGroupPaneCollapsed(tab, panelGroupOriginalPane, false);
    _focusVisiblePanel();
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
      TerminalProfileLaunch item, WorkspaceConfiguration config) async {
    if (item.location == 'editor') {
      _profileWarning('当前仅支持在面板中新建终端');
      return;
    }
    final profile = _activeProfileId;
    final generation = _quickOpenWorkspaceGeneration;
    final trust = _workspaceTrustGeneration;
    final roots = _workspaceRoots;
    final resource = _active?.path;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        profile == _activeProfileId &&
        generation == _quickOpenWorkspaceGeneration &&
        trust == _workspaceTrustGeneration &&
        roots == _workspaceRoots;
    _revealTerminal();
    final probe = widget.terminalProfileProbe;
    final launch = TerminalLaunchContext(
        window: _terminalPanel.window,
        profileId: profile,
        workspace: _workspaceRoot ?? 'empty-${_terminalPanel.window}',
        configuration: config,
        probe: probe,
        resourceUri: resource == null ? null : _pathToUri(resource),
        userHome:
            probe.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ??
                Directory.current.path);
    await _terminalPanel.launch(
        item.name,
        () => launch.resolve(
            profileName: item.name, confirmedUnsafePath: item.shell.unsafePath),
        current);
    if (!current()) return;
    if (_terminalPanel.problem case final message?) _profileWarning(message);
    if (_terminalVisible) _focusVisiblePanel();
  }

  Widget _buildTerminalPanel() => TerminalPanel(
      model: _terminalPanel,
      supported: Platform.isWindows,
      create: () => _runCommand(newTerminalCommand),
      choose: () => _runCommand(newTerminalWithProfile),
      kill: () => _runCommand(closeTerminalCommand),
      select: (id) => _runCommand(switchTerminalCommand, arguments: id));
}
