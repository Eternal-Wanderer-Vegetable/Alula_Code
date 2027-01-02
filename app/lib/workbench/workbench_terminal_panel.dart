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
    _validateRecentPicker?.call();
    _validateLinkPicker?.call();
    for (final item in _terminalPanel.allSessions) {
      item.suggestions.validate();
    }
    final count = _terminalPanel.allSessions.length;
    final editor = _editorTerminal;
    final floating = _focusedTerminalWindow;
    final editorFocus = floating == null &&
        _mainWindowFocused != false &&
        editor?.focus.hasFocus == true;
    final panelFocus = floating == null &&
        _mainWindowFocused != false &&
        _terminalVisible &&
        _terminalPanel.focus.hasFocus &&
        _terminalPanel.active != null;
    final target = editorFocus ? editor : _terminalPanel.active;
    final visible = target != null &&
        target.focus.hasFocus &&
        TerminalViewport.findVisible(target.focus);
    final finding = visible && !target.focus.hasPrimaryFocus;
    final focus = (panelFocus || editorFocus) && !finding;
    // Keep the last active session when focus goes back to a text editor.
    // Store only ids so a closed terminal cannot be retained.
    final panelId = _terminalPanel.active?.id;
    if (floating != null) {
      _terminalRunTarget = floating.item.id;
    } else if (editorFocus) {
      _terminalRunTarget = editor?.id;
    } else if (panelFocus || panelId != null && panelId != _lastPanelTerminal) {
      _terminalRunTarget = panelId;
    }
    _lastPanelTerminal = panelId;
    _commands.context.setValues({
      'terminalProcessSupported': Platform.isWindows,
      'terminalIsOpen': count > 0,
      'terminalCount': count,
      'terminalPanelHasSessions': _terminalPanel.items.isNotEmpty,
      'terminalHasAuxiliaryWindow': _terminalWindows.isNotEmpty,
      'terminalAuxiliaryFocus': floating != null,
      'terminalAuxiliaryId': floating?.item.id,
      'terminalEditorActive': editor != null,
      'terminalEditorFocus': editorFocus,
      'terminalGroupCount': _terminalPanel.groupCount,
      'terminalSplitPaneActive':
          !editorFocus && _terminalPanel.activePanes.length > 1,
      'terminalHasFixedWidth': _commandTerminal?.fixedCols != null,
      'terminalDimensionsEditable':
          _commandTerminal?.controller.closed == false,
      'terminalViewShowing': _terminalVisible,
      'terminalFindVisible': visible,
      'terminalFindFocus': finding,
      'terminalFindInputFocus': finding,
      'terminalFocus': focus,
      'terminalShellIntegrationEnabled':
          focus && target?.controller.integrationEnabled == true,
      'terminalShellType': focus ? _commandTerminal?.shellType : null,
      'terminalFocusInAny': focus || floating != null,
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
    _registerTerminalEditors();
    _registerTerminalKeys();
    _registerTerminalFontCommands();
    _registerTerminalIdentityCommands();
    _registerTerminalEntryCommands();
    _registerTerminalChangeCommands();
    void register(String id, String title, Future<void> Function() run,
        {String? when,
        String? enablement,
        Future<void> Function(Object?)? arguments}) {
      _commands.register(Command(
          id: id,
          title: title,
          category: '终端',
          run: run,
          when: when,
          shortcut: _keybindings.shortcutFor(id),
          enablement: enablement,
          runWithArguments: arguments));
    }

    register('workbench.action.terminal.toggleStickyScroll', '切换粘性滚动',
        _toggleTerminalSticky);
    for (final entry in terminalLinkCommands.entries) {
      register(
          entry.key,
          entry.value,
          () => _openTerminalLinks(_runTarget, entry.key,
              detached: _focusedTerminalWindow),
          when: 'terminalHasBeenCreated',
          enablement: 'terminalIsOpen && !terminalStarting');
    }
    for (final entry in terminalRecentCommands.entries) {
      register(entry.key, entry.value,
          () => _showTerminalRecent(entry.key == terminalRecentDirectory),
          when: 'terminalProcessSupported || terminalHasBeenCreated',
          enablement: '!terminalStarting && !inTerminalRunCommandPicker');
    }
    register(clearTerminalHistory, '清除上一会话历史记录', () async {
      final history = _terminalPanel.history;
      if (history == null) return;
      await history.clearPrevious();
      if (mounted && !_disposing && !history.lastWriteSucceeded) {
        _profileWarning('无法清除终端历史记录，请检查文件权限');
      }
    }, when: 'terminalProcessSupported || terminalHasBeenCreated');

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
    const canResize = 'terminalDimensionsEditable && !terminalStarting';
    register(fixedTerminalDimensionsCommand, '设置固定尺寸', _setTerminalDimensions,
        when: 'terminalIsOpen',
        enablement: canResize,
        arguments: _setTerminalDimensions);
    register(terminalContentWidthCommand, '按内容调整宽度', _toggleTerminalWidth,
        when: 'terminalIsOpen', enablement: canResize);
    _commands.register(Command(
        id: terminalTabContentWidthCommand,
        title: '按内容调整所选终端宽度',
        category: '终端',
        showInPalette: false,
        enablement: 'terminalIsOpen && !terminalStarting',
        run: () => _toggleTerminalWidth(tabs: true)));
    const canSplit =
        'terminalProcessSupported && terminalIsOpen && !terminalStarting';
    const grouped = 'terminalSplitPaneActive && !terminalStarting';
    register(splitTerminalCommand, '拆分终端', _splitTerminal,
        when: 'terminalIsOpen',
        enablement: canSplit,
        arguments: (args) => _splitTerminal(arguments: args));
    register('workbench.action.terminal.splitInActiveWorkspace',
        '拆分终端（在活动工作区中）', _splitTerminal,
        when: 'terminalIsOpen', enablement: canSplit);
    _commands.register(Command(
        id: splitTerminalTabsCommand,
        title: '拆分所选终端',
        category: '终端',
        shortcut: _keybindings.shortcutFor(splitTerminalTabsCommand),
        showInPalette: false,
        enablement: canSplit,
        run: () => _splitTerminal(tabs: true)));
    register(unsplitTerminalCommand, '取消拆分终端', () async {
      _terminalPanel.unsplit();
      _revealTerminal();
    }, when: 'terminalSplitPaneActive', enablement: grouped);
    register(equalizeTerminalCommand, '均分终端窗格', () async {
      _terminalPanel.equalizePanes();
    }, enablement: grouped);
    register(killTerminalGroupCommand, '终止终端组',
        () => _killTerminals(all: false, group: true),
        enablement: 'terminalIsOpen && !terminalStarting');
    for (final (direction, title) in [
      ('Left', '左'),
      ('Right', '右'),
      ('Up', '上'),
      ('Down', '下')
    ]) {
      register('workbench.action.terminal.resizePane$direction',
          '向$title调整终端大小', () async => _resizeTerminal(direction),
          enablement: 'terminalIsOpen');
    }
    for (final (id, label, step) in [
      ('workbench.action.terminal.focusPreviousPane', '聚焦组内上一个终端', -1),
      ('workbench.action.terminal.focusNextPane', '聚焦组内下一个终端', 1)
    ]) {
      register(id, label, () async {
        _terminalPanel.cyclePane(step);
        _revealTerminal();
      }, enablement: 'terminalSplitPaneActive');
    }
    const canClose =
        '(terminalIsOpen || terminalLaunchFailed) && !terminalStarting';
    register(closeTerminalCommand, '终止活动终端', () => _killTerminals(all: false),
        enablement: canClose);
    register(killAllTerminalsCommand, '终止所有终端', () => _killTerminals(all: true),
        enablement: canClose);
    register(relaunchTerminalCommand, '重新启动活动终端', _relaunchTerminal,
        enablement: canClose);
    for (final (id, label, step) in [
      (previousTerminalCommand, '聚焦上一个终端组', -1),
      (nextTerminalCommand, '聚焦下一个终端组', 1)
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

  void _switchTerminal(int id, {bool focus = true}) {
    if (!mounted || _disposing) return;
    for (final link in _terminalWindows.values) {
      if (link.item.id == id) {
        if (focus) unawaited(link.update('focus'));
        return;
      }
    }
    for (final group in _groups.values) {
      for (final input in group._terminals) {
        if (input.item.id == id) {
          _activateTerminalInput(group, input, focus: focus);
          return;
        }
      }
    }
    if (!mounted ||
        _disposing ||
        !_terminalPanel.items.any((item) => item.id == id)) {
      return;
    }
    _terminalPanel.select(id);
    _revealTerminal(focus: focus);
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
      _revealTerminal();
      await _selectTerminalProfile(
          save: false, useDefault: true, forcePanel: true);
    } else {
      _revealTerminal();
    }
  }

  Future<void> _createTerminal() async {
    if (_terminalSetting('defaultLocation') != 'editor') _revealTerminal();
    await _selectTerminalProfile(save: false, useDefault: true);
  }

  Future<void> _toggleTerminalWidth(
      {bool tabs = false, PanelTerminal? target}) async {
    final targets = tabs
        ? _terminalPanel.tabTargets()
        : [if (target ?? _commandTerminal case final item?) item];
    for (final item in targets) {
      if (!await _terminalPanel.toggleContentWidth(item,
              cellWidth: _mainTerminalMetrics.width) &&
          mounted &&
          !_disposing &&
          !item.controller.closed &&
          _terminalPanel.allSessions.contains(item)) {
        _profileWarning('无法读取终端内容宽度');
      }
    }
    if (mounted &&
        !_disposing &&
        _terminalVisible &&
        _terminalPanel.active != null &&
        targets.contains(_terminalPanel.active)) {
      _focusVisiblePanel();
    }
  }

  Future<void> _setTerminalDimensions(
      [Object? arguments, PanelTerminal? target]) async {
    final item = target ?? _commandTerminal;
    if (item == null) return;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        item == (target == null ? _commandTerminal : _terminalPanel.active) &&
        !item.controller.closed;
    int? cols, rows;
    if (arguments != null) {
      if (arguments is! Map ||
          (!arguments.containsKey('cols') && !arguments.containsKey('rows')) ||
          arguments['cols'] is! int? ||
          arguments['rows'] is! int?) {
        _profileWarning('终端尺寸必须是整数或留空');
        return;
      }
      cols = arguments['cols'] as int?;
      rows = arguments['rows'] as int?;
    } else {
      String? validate(String value, bool width) {
        if (value.isEmpty) return null;
        final n = int.tryParse(value, radix: 10);
        final limit = width ? 512 : 256;
        if (!RegExp(r'^[0-9]+$').hasMatch(value) ||
            n == null ||
            n < 1 ||
            n > limit) {
          return '请输入 1 至 $limit 的整数，或留空';
        }
        if (!width && !validTerminalDimensions(cols, n)) return '总格数不能超过 32768';
        return null;
      }

      final x = await QuickInput.input(context,
          prompt: '设置固定尺寸：列数，留空自动调整宽度',
          position: _quickInputPosition,
          validateInput: (value) => validate(value, true));
      if (!current() || x == null) return;
      cols = int.tryParse(x);
      if (!mounted) return;
      final y = await QuickInput.input(context,
          prompt: '设置固定尺寸：行数，留空自动调整高度',
          position: _quickInputPosition,
          validateInput: (value) => validate(value, false));
      if (!current() || y == null) return;
      rows = int.tryParse(y);
    }
    if (!validTerminalDimensions(cols, rows)) {
      _profileWarning('终端尺寸范围为 1–512 列、1–256 行，最多 32768 格');
      return;
    }
    if (!current()) return;
    _terminalPanel.setDimensions(item, cols, rows);
    if (_terminalPanel.inEditor(item)) {
      _focusTerminalInput(item);
    } else if (_terminalVisible) {
      _focusVisiblePanel();
    }
  }

  void _resizeTerminal(String direction) {
    final horizontal = direction == 'Left' || direction == 'Right';
    final position = _layout.panelPosition;
    final dockedSide =
        position == PanelPosition.left || position == PanelPosition.right;
    final delta =
        TerminalPanelModel.resizeStep(horizontal, _mainTerminalMetrics);
    if (horizontal == dockedSide) {
      final shrink = position == PanelPosition.left && direction == 'Left' ||
          position == PanelPosition.right && direction == 'Right' ||
          position == PanelPosition.top && direction == 'Up' ||
          position == PanelPosition.bottom && direction == 'Down';
      WorkbenchGrid.resizeDockedView(
          _workbenchGridKey, 'panel', shrink ? -delta : delta);
    } else {
      _terminalPanel.resizePane(
          direction == 'Left' || direction == 'Up' ? -delta : delta);
    }
  }

  Future<void> _splitTerminal(
      {bool tabs = false, Object? arguments, PanelTerminal? target}) async {
    if (!tabs &&
        target == null &&
        _commandTerminal != null &&
        _commandTerminal == _editorTerminal) {
      await _newEditorTerminal(side: true, arguments: arguments);
      return;
    }
    final model = _terminalPanel;
    final targets = tabs
        ? model.tabTargets()
        : [if (target ?? model.active case final session?) session];
    final roots = _workspaceRoots;
    final profile = _activeProfileId;
    final trust = _workspaceTrustGeneration;
    final generation = _quickOpenWorkspaceGeneration;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_terminalConfirmationPending &&
        profile == _activeProfileId &&
        trust == _workspaceTrustGeneration &&
        generation == _quickOpenWorkspaceGeneration &&
        identical(roots, _workspaceRoots);
    final policy = _terminalSetting('splitCwd');
    String? root;
    if (policy == 'workspaceRoot') {
      if (roots.paths.length > 1) {
        await QuickInput.show(context,
            position: _quickInputPosition,
            hint: '选择拆分终端的工作区文件夹',
            items: [
              for (final path in roots.paths)
                QuickItem(
                    label: p.basename(path),
                    description: path,
                    onRun: () async {
                      root = path;
                    }),
            ]);
        if (root == null || !current()) return;
      } else {
        root = roots.paths.firstOrNull ??
            widget.terminalProfileProbe
                .environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'] ??
            Directory.current.path;
      }
    }
    for (final parent in targets) {
      bool valid() => current() && model.items.contains(parent);
      if (!valid() || model.starting) return;
      // Without shell cwd detection Windows inherited falls back to initial.
      final directory = (
        path: root ?? parent.initialCwd,
        resourceUri: root == null ? parent.resourceUri : localFileUri(root!)
      );
      final explorer = root == null ? parent.explorerCwd : null;
      await _selectTerminalProfile(
          save: false,
          useDefault: arguments == null,
          arguments: arguments,
          parent: parent,
          targetCurrent: valid,
          explorerCwd: explorer,
          splitDirectory: directory);
      if (!current() || model.failed != null) return;
    }
  }

  Future<void> _launchTerminal(
      TerminalProfileLaunch item, WorkspaceConfiguration config,
      {EditorGroup? editorGroup,
      bool editorSide = false,
      PanelTerminal? replace,
      PanelTerminal? parent,
      SplitDirectory? splitDirectory,
      String? waitMessage,
      String? explorerCwd,
      bool Function()? targetCurrent,
      ValueChanged<PanelTerminal>? onCreated,
      bool activate = true}) async {
    final asEditor = replace != null
        ? _terminalPanel.inEditor(replace)
        : parent == null &&
            explorerCwd == null &&
            (item.location ?? _terminalSetting('defaultLocation')) == 'editor';
    final before = _terminalPanel.editorSessions;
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
        (!asEditor || !_terminalConfirmationPending) &&
        profile == _activeProfileId &&
        generation == _quickOpenWorkspaceGeneration &&
        trust == _workspaceTrustGeneration &&
        roots == _workspaceRoots &&
        (targetCurrent?.call() ?? true);
    if (!asEditor) _revealTerminal(focus: activate);
    final probe = widget.terminalProfileProbe;
    final launch = TerminalLaunchContext(
        window: _terminalPanel.window,
        profileId: profile,
        workspace: _workspaceRoot ?? 'empty-${_terminalPanel.window}',
        configuration: config,
        probe: probe,
        resourceUri: splitDirectory != null
            ? splitDirectory.resourceUri
            : replace == null
                ? (resource == null ? null : _pathToUri(resource))
                : replace.resourceUri,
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
            literalDirectory: explorerCwd ?? splitDirectory?.path,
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
        editor: asEditor,
        onCreated: onCreated,
        replace: replace,
        splitDirectory: splitDirectory,
        parent: parent,
        explorerCwd: explorerCwd,
        activate: activate,
        waitMessage: waitMessage);
    if (!current()) return;
    if (_terminalPanel.problem case final message?) _profileWarning(message);
    if (asEditor) {
      final created =
          _terminalPanel.editorSessions.where((s) => !before.contains(s));
      if (created.firstOrNull case final terminal?) {
        _putTerminalsInEditor([terminal],
            group: replace == null ? editorGroup : _terminalOwner(terminal),
            side: editorSide,
            activate: activate);
      }
    } else if (activate && _terminalVisible) {
      _focusVisiblePanel();
    }
  }

  Object? _terminalSetting(String name) => _readExplorerSettings()
      .configuration
      .forResource()
      .getValue('terminal.integrated.$name');

  Future<bool> _confirmTerminalClose(List<PanelTerminal> sessions,
      {required bool window}) async {
    if (_terminalConfirmationPending) return false;
    final policy = _terminalSetting(window ? 'confirmOnExit' : 'confirmOnKill');
    final live = sessions
        .where((s) =>
            !s.controller.closed &&
            (window ||
                policy == 'always' ||
                (_terminalPanel.inEditor(s)
                    ? (policy ?? 'editor') == 'editor'
                    : policy == 'panel')))
        .toList();
    if (live.isEmpty) return true;
    if (window && policy != 'always' && policy != 'hasChildProcesses') {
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
          .where((s) =>
              _terminalPanel.allSessions.contains(s) && !s.controller.closed)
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
          _terminalPicker == null) {
        if (live.contains(_editorTerminal)) {
          _focusTerminalInput(_editorTerminal!);
        } else if (_terminalVisible) {
          _focusVisiblePanel();
        }
      }
      return confirmed == true && mounted && !_disposing;
    } finally {
      _terminalConfirmationPending = false;
      if (mounted && !_disposing) _syncTerminalWindows();
    }
  }

  Future<void> _killTerminals(
      {required bool all,
      bool group = false,
      PanelTerminal? target,
      bool panel = false}) async {
    if (_closingWorkbenchWindow || _terminalConfirmationPending) return;
    if (target != null && !_terminalPanel.allSessions.contains(target)) return;
    final active = target ?? (panel ? _terminalPanel.active : _commandTerminal);
    if (!all && !group && active != null && _terminalPanel.inEditor(active)) {
      await _closeEditorTerminals([active]);
      return;
    }
    final targets = all
        ? _terminalPanel.allSessions
        : group
            ? _terminalPanel.activePanes
            : [if (active != null) active];
    if (!await _confirmTerminalClose(targets, window: false) ||
        !mounted ||
        _disposing) {
      return;
    }
    if (target == null && _terminalPanel.failed != null) {
      _terminalPanel.dismissFailure();
    }
    final restoreEditor = targets.contains(_editorTerminal);
    await Future.wait(targets.map(_terminalPanel.remove));
    if (!mounted || _disposing) return;
    _afterTerminalClose(focus: target == null && !restoreEditor);
    if (restoreEditor) {
      _syncCommandContext();
      _focusActiveEditorGroup();
    }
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
    if (_terminalPanel.inEditor(session)) {
      unawaited(_closeEditorTerminals([session], confirmed: true));
      return;
    }
    final restore = active && session.focus.hasFocus;
    unawaited(_terminalPanel.remove(session));
    _afterTerminalClose(focus: restore);
  }

  Future<void> _relaunchTerminal(
      {bool approved = false, PanelTerminal? target}) async {
    final failed = target == null ? _terminalPanel.failed : null;
    final old = failed == null ? target ?? _commandTerminal : failed.replace;
    if (old != null && !_terminalPanel.allSessions.contains(old)) return;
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
        parent: failed?.parent,
        splitDirectory: failed?.splitDirectory ?? old?.splitDirectory,
        explorerCwd: failed?.explorerCwd ?? old?.explorerCwd,
        arguments: {
          'profileName': name,
          if (failed != null) 'location': failed.editor ? 'editor' : 'view',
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

  // A toolbar button or tab menu identifies the panel even when an
  // editor still owns keyboard focus. Capture its session before any prompt.
  void _runPanelTerminalCommand(String id) {
    final panel = _terminalPanel;
    if (panel.starting || _closingWorkbenchWindow || _disposing) return;
    final item = panel.active;
    if (id == closeTerminalCommand) {
      unawaited(_killTerminals(all: false, panel: true));
      return;
    }
    if (id == relaunchTerminalCommand && panel.failed != null) {
      unawaited(_relaunchTerminal());
      return;
    }
    if (item == null) return;
    switch (id) {
      case relaunchTerminalCommand:
        unawaited(_relaunchTerminal(target: item));
      case splitTerminalCommand:
        unawaited(_splitTerminal(target: item));
      case 'workbench.action.terminal.moveIntoNewWindowActiveTab':
        _runCommand(_movePanelToWindow);
      case _movePanelToWindow:
        unawaited(_moveTerminalToWindow(item));
      case fixedTerminalDimensionsCommand:
        unawaited(_setTerminalDimensions(null, item));
      case terminalContentWidthCommand:
        unawaited(_toggleTerminalWidth(target: item));
      case renameTerminalCommand ||
            changeTerminalIcon ||
            changeTerminalColor ||
            resetTerminalIdentity:
        unawaited(_editTerminalIdentity(id, targetSession: item));
      case showTerminalEnvironment:
        unawaited(_showTerminalEnvironment(item));
      case unsplitTerminalCommand:
        panel.unsplit();
        _revealTerminal();
      case equalizeTerminalCommand:
        panel.equalizePanes();
      default:
        _runCommand(id);
    }
  }

  Widget _buildTerminalPanel() => TerminalPanelDropZone(
      model: _terminalPanel,
      vertical: _layout.panelPosition == PanelPosition.left ||
          _layout.panelPosition == PanelPosition.right,
      child: TerminalPanel(
          vertical: _layout.panelPosition == PanelPosition.left ||
              _layout.panelPosition == PanelPosition.right,
          showDimensions: _currentExplorerSettings.configuration
                  .forResource()
                  .getValue(
                      'terminal.integrated.resizeDimensionsOverlay.enabled') !=
              false,
          option: (key) => _currentExplorerSettings.configuration
              .forResource()
              .getValue('terminal.integrated.tabs.$key'),
          closeTabs: (targets) => unawaited(_killTerminalTabs(targets)),
          model: _terminalPanel,
          colors: _terminalIconColors(),
          edit: _runPanelTerminalCommand,
          supported: Platform.isWindows,
          create: () => _runCommand(newTerminalCommand),
          choose: () => _runCommand(newTerminalWithProfile),
          retry: () => _runPanelTerminalCommand(relaunchTerminalCommand),
          kill: () => _runPanelTerminalCommand(closeTerminalCommand),
          select: (id) => _runCommand(switchTerminalCommand, arguments: id)));
}
