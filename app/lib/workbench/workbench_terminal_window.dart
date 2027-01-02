part of 'workbench_page.dart';

const _newTerminalWindow = 'workbench.action.terminal.newInNewWindow';
const _movePanelToWindow = 'workbench.action.terminal.moveIntoNewWindow';
const _moveEditorToWindow = 'workbench.action.moveEditorToNewWindow';
const _restoreMainWindow = 'workbench.action.restoreEditorsToMainWindow';

extension _WorkbenchTerminalWindows on _WorkbenchPageState {
  TerminalWindowLink? _windowForTerminal(PanelTerminal item) =>
      _terminalWindows.values.where((s) => s.item == item).firstOrNull;

  TerminalWindowLink? get _focusedTerminalWindow {
    final owner = _auxiliaryFocusRegistry.snapshot?.windowId;
    final link = _terminalWindows[owner];
    return link != null && link.focused && !link.lost ? link : null;
  }

  void _registerTerminalWindows() {
    const ready = 'terminalProcessSupported && !terminalStarting';
    _commands.register(Command(
      id: _newTerminalWindow,
      title: '在新窗口中新建终端',
      category: '终端',
      shortcut: _keybindings.shortcutFor(_newTerminalWindow),
      when: 'terminalProcessSupported',
      enablement: ready,
      run: _createTerminalWindow,
    ));
    _commands.register(Command(
      id: _movePanelToWindow,
      title: '将终端移动到新窗口',
      category: '终端',
      when: 'terminalPanelHasSessions',
      enablement: 'terminalPanelHasSessions && !terminalStarting',
      run: () async {
        for (final item in _terminalPanel.tabTargets()) {
          if (!mounted || _disposing || _closingWorkbenchWindow) return;
          if (_terminalPanel.items.contains(item)) {
            await _moveTerminalToWindow(item);
          }
        }
      },
    ));
    _commands.register(Command(
      id: _restoreMainWindow,
      title: '将编辑器还原到主窗口',
      category: '查看',
      when: 'terminalHasAuxiliaryWindow',
      enablement: 'terminalHasAuxiliaryWindow && !terminalStarting',
      run: () async {
        for (final link in _terminalWindows.values.toList()) {
          if (!link.deciding && _restoreTerminalWindow(link)) {
            await link.update('dispose');
          }
        }
      },
    ));
    for (final (id, title, invoke) in [
      (terminalPasteCommand, '粘贴到终端', TerminalViewport.paste),
      (terminalHtmlCommand, '将终端选区复制为 HTML', TerminalViewport.copyAsHtml),
      if (defaultTargetPlatform == TargetPlatform.linux)
        (terminalPrimaryCommand, '将选择剪贴板粘贴到终端', TerminalViewport.pastePrimary),
      (
        'workbench.action.terminal.copySelection',
        '复制终端选区',
        TerminalViewport.copySelection
      ),
    ]) {
      _commands.register(Command(
        id: id,
        title: title,
        category: '终端',
        when: 'terminalFocus',
        enablement: 'terminalFocus',
        run: () async {
          final target = _commandTerminal;
          if (target != null) await invoke(target.focus);
        },
      ));
    }
  }

  Future<void> _createTerminalWindow() async {
    final before = _terminalPanel.editorSessions;
    await _newEditorTerminal();
    if (!mounted || _disposing || _closingWorkbenchWindow) return;
    final item = _editorTerminal;
    if (item != null && !before.contains(item)) {
      await _moveTerminalToWindow(item, compact: true);
    }
  }

  Future<void> _tearOutTerminal(EditorGroup group, PanelTerminal item) async {
    if (!Platform.isWindows || HardwareKeyboard.instance.isAltPressed) return;
    try {
      final bounds = await windowManager.getBounds();
      final pointer = await windowManager.getCursorScreenPoint();
      if (!EditorTabTearOutPolicy.shouldTearOut(
              windowBounds: bounds, pointerPosition: pointer) ||
          !await _refreshAuxiliaryDropBounds() ||
          _auxiliaryWindowBounds.windowCountAt(pointer) != 0 ||
          !mounted ||
          _disposing ||
          _terminalOwner(item) != group) {
        return;
      }
      await _moveTerminalToWindow(item);
    } on Object {
      if (mounted && !_disposing) _profileWarning('无法确认释放位置，终端仍在原组');
    }
  }

  /// Complete the child handshake before removing the source input. The
  /// engine gets no PTY handle, process credentials or launch configuration.
  Future<void> _moveTerminalToWindow(PanelTerminal item,
      {bool compact = false}) async {
    final source = _terminalOwner(item);
    bool valid() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_terminalConfirmationPending &&
        !_terminalPanel.starting &&
        _windowForTerminal(item) == null &&
        (source == null
            ? _terminalPanel.items.contains(item)
            : _terminalOwner(item) == source);
    if (!Platform.isWindows || !valid() || !_openingTerminalWindows.add(item)) {
      return;
    }
    _auxiliaryWindowCreationsInProgress++;
    TerminalWindowLink? pending;
    var committed = false;
    try {
      await _auxiliaryWindowHandlersReady.future;
      if (!valid()) return;
      final owner = _mainWindowController;
      if (owner == null ||
          !_auxiliaryFocusHandlerReady ||
          _terminalRenderers.length +
                  _auxiliaryWindowIds.length +
                  _auxiliaryWindowCreationsInProgress >
              maxAuxiliaryFocusWindows) {
        _profileWarning('辅助窗口不可用或已达到上限，终端仍在原位置');
        return;
      }
      final token =
          '${owner.windowId}:${item.id}:${DateTime.now().microsecondsSinceEpoch}';
      final payload = AuxiliaryWindowPayload(
          isAuxiliary: true,
          mainWindowId: owner.windowId,
          name: item.identity.title,
          terminalToken: token,
          terminalCompact: compact);
      final open = widget.openTerminalWindow ?? TerminalWindowProcess.start;
      final child = await open(payload.toArguments(), (method, data) async {
        final link = pending;
        if (link == null ||
            method != terminalWindowRequestMethod ||
            data is! Map ||
            data['windowId'] != link.windowId ||
            !_ownsTerminalWindow(link)) {
          return false;
        }
        return _terminalWindowRequest(data);
      });
      if (child.windowId == owner.windowId ||
          _terminalWindows.containsKey(child.windowId) ||
          _auxiliaryWindowIds.contains(child.windowId)) {
        child.kill();
        return;
      }
      final link = pending = TerminalWindowLink(
          child.windowId,
          token,
          item,
          (data) async =>
              await child.invoke(terminalWindowUpdateMethod, data) == true,
          _terminalWindowLost,
          () => unawaited(retireTerminalRenderer(child)));
      _terminalRenderers.add(child);
      unawaited(child.exitCode.then((_) {
        _terminalRenderers.remove(child);
        _terminalWindowLost(link);
      }));
      final clock = Stopwatch()..start();
      while (valid() &&
          _terminalRenderers.contains(child) &&
          !await link.update('ready')) {
        if (!valid() || !_terminalRenderers.contains(child)) return;
        if (clock.elapsed > const Duration(seconds: 6)) {
          throw TimeoutException('terminal window');
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!valid() || !_terminalRenderers.contains(child)) return;
      if (source != null) {
        final input = source._terminals.firstWhere((t) => t.item == item);
        _updateTerminalEditors(() => _detachTerminalInput(source, input));
      } else {
        _terminalPanel.moveToEditor(item);
        if (!_terminalPanel.inEditor(item)) return;
        _afterTerminalClose(focus: false);
      }
      _terminalWindows[link.windowId] = link;
      committed = true;
      _publishTerminalWindowFocus(link, false, register: true);
      link.start();
      _syncCommandContext();
      _scheduleStateSave();
    } on Object {
      if (valid()) _profileWarning('无法打开终端辅助窗口，已保留原会话');
    } finally {
      _openingTerminalWindows.remove(item);
      if (--_auxiliaryWindowCreationsInProgress == 0) {
        _auxiliaryWindowCreationDrain?.complete();
        _auxiliaryWindowCreationDrain = null;
      }
      if (!committed) {
        final link = pending;
        if (link != null) {
          link.detach();
          unawaited(link.update('dispose'));
        }
        if (valid()) {
          if (source != null) {
            _focusTerminalInput(item);
          } else if (_terminalPanel.active == item && _terminalVisible) {
            _focusVisiblePanel();
          }
        }
      }
    }
  }

  void _publishTerminalWindowFocus(TerminalWindowLink link, bool focused,
      {bool register = false}) {
    link.focused = focused;
    final result = _auxiliaryFocusRegistry.apply(AuxiliaryFocusContextEvent(
        kind: register
            ? AuxiliaryFocusEventKind.register
            : AuxiliaryFocusEventKind.update,
        windowId: link.windowId,
        sequence: ++link.focusSequence,
        groupId: '${link.windowId}:terminal-${link.item.id}',
        focused: focused));
    if (result.snapshotChanged) {
      _notifyAuxiliaryFocusContextChanged();
      unawaited(_broadcastAuxiliaryFocusSnapshot());
    }
    _syncTerminalContext();
  }

  bool _ownsTerminalWindow(TerminalWindowLink link) =>
      _terminalWindows[link.windowId] == link &&
      _terminalPanel.inEditor(link.item);

  void _forgetTerminalWindow(TerminalWindowLink link) {
    if (_terminalWindows[link.windowId] != link) return;
    _terminalWindows.remove(link.windowId);
    link.detach();
    final result = _auxiliaryFocusRegistry.removeAuxiliaryWindow(link.windowId);
    if (!mounted || _disposing) return;
    if (result.snapshotChanged) {
      _notifyAuxiliaryFocusContextChanged();
      unawaited(_broadcastAuxiliaryFocusSnapshot());
    }
    _syncTerminalContext();
  }

  bool _restoreTerminalWindow(TerminalWindowLink link, {bool panel = false}) {
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        _terminalConfirmationPending ||
        _terminalPanel.starting ||
        !_ownsTerminalWindow(link)) {
      return false;
    }
    _forgetTerminalWindow(link);
    if (panel) {
      _returnTerminalToPanel(link.item);
    } else {
      _putTerminalsInEditor([link.item]);
    }
    unawaited(windowManager.focus().catchError((Object _) {}));
    return true;
  }

  void _terminalWindowLost(TerminalWindowLink link) {
    if (!mounted || _disposing || !_ownsTerminalWindow(link)) return;
    link.lost = true;
    if (link.deciding) return;
    if (_restoreTerminalWindow(link)) unawaited(link.update('dispose'));
  }

  void _syncTerminalWindows() {
    if (!mounted || _disposing) return;
    for (final link in _terminalWindows.values.toList()) {
      if (!_ownsTerminalWindow(link)) {
        _forgetTerminalWindow(link);
        if (!link.deciding) unawaited(link.update('dispose'));
      } else if (link.lost) {
        _terminalWindowLost(link);
      } else {
        link.changed();
      }
    }
  }

  void _disposeTerminalWindows() {
    for (final link in _terminalWindows.values.toList()) {
      _forgetTerminalWindow(link);
      unawaited(link.update('dispose'));
    }
  }

  Future<bool> _closeTerminalWindowsForExit() async {
    final windows = _terminalWindows.values.toList();
    // A restore may already have detached a view while its last reply is in
    // flight. Drain those renderers too before retiring the terminal panel.
    await Future.wait(windows.map((link) => link.update('dispose')));
    final results = await Future.wait(
        _terminalRenderers.toList().map(retireTerminalRenderer));
    if (results.contains(false)) {
      _profileWarning('终端辅助窗口尚未退出，主窗口保持打开');
      return false;
    }
    for (final link in windows) {
      _forgetTerminalWindow(link);
    }
    return true;
  }

  Future<Object?> _terminalWindowRequest(Object? value) async {
    if (!mounted || _disposing || value is! Map) return false;
    final link = _terminalWindows[value['windowId']];
    if (link == null ||
        value['token'] != link.token ||
        !_ownsTerminalWindow(link) ||
        link.lost) {
      return false;
    }
    final op = value['op'];
    if (op == 'focus' && value['focused'] is bool) {
      _publishTerminalWindowFocus(link, value['focused'] as bool);
      return true;
    }
    final item = link.item;
    final controller = item.controller;
    // A prompt can be cancelled. The viewport only sends size changes once,
    // so acknowledge geometry even while interactive operations are blocked.
    if (op == 'resize') {
      final cols = value['cols'], rows = value['rows'];
      if (controller.closed ||
          cols is! int ||
          rows is! int ||
          !validTerminalDimensions(cols, rows)) {
        return false;
      }
      controller.resize(item.fixedCols ?? cols, item.fixedRows ?? rows);
      return true;
    }
    if (_closingWorkbenchWindow ||
        _terminalConfirmationPending ||
        link.deciding) {
      return false;
    }
    switch (op) {
      case 'selection':
        final query = value['query'];
        if (_focusedTerminalWindow != link || query is! Map<String, Object?>) {
          return false;
        }
        if (query.containsKey('linkCell')) {
          final revision = controller.screen.revision;
          if (query['linkCell'] case [int x, int y]) {
            if (controller.closed ||
                query['revision'] != revision ||
                x < 0 ||
                y < 0 ||
                x >= controller.screen.cols ||
                y >= controller.screen.height) {
              return null;
            }
            final spans = await item.links.hint((x: x, y: y));
            if (_focusedTerminalWindow != link ||
                !_ownsTerminalWindow(link) ||
                controller.closed ||
                controller.screen.revision != revision) {
              return null;
            }
            return {
              'revision': revision,
              'spans': [
                for (final s in spans) [s.row, s.left, s.right, s.start, s.end]
              ]
            };
          }
          return null;
        }
        final result = await controller.selection(query);
        return _focusedTerminalWindow == link && _ownsTerminalWindow(link)
            ? result
            : null;
      case 'openLink':
        final screen = controller.screen;
        if (_focusedTerminalWindow != link ||
            controller.closed ||
            value['revision'] != screen.revision) {
          return false;
        }
        if (value['cell'] case [int x, int y]) {
          if (x < 0 || y < 0 || x >= screen.cols || y >= screen.height) {
            return false;
          }
          unawaited(_openTerminalLinks(item, terminalDetectedLink,
              detached: link, cell: (x: x, y: y)));
          return true;
        }
        final command = value['command'];
        if (command is! String || !terminalLinkCommands.containsKey(command)) {
          return false;
        }
        unawaited(_openTerminalLinks(item, command, detached: link));
        return true;
      case 'recent':
        final dirs = value['directories'];
        if (_focusedTerminalWindow != link ||
            dirs is! bool ||
            controller.closed) {
          return false;
        }
        unawaited(_showTerminalRecent(dirs, target: item, detached: link));
        return true;
      case 'toggleSticky':
        if (_focusedTerminalWindow != link || controller.closed) return false;
        await _toggleTerminalSticky();
        return true;
      case 'decorations':
        final mode = value['mode'];
        if (_focusedTerminalWindow != link ||
            mode is! String ||
            !TerminalAppearance.decorationModes.contains(mode)) {
          return false;
        }
        await _changeTerminalDecorations(mode);
        return true;
      case 'neverWarn':
        if (_focusedTerminalWindow != link) return false;
        await _disableTerminalPasteWarning();
        return true;
      case 'paste':
        final text = value['value'], bracketed = value['bracketed'];
        return _focusedTerminalWindow == link &&
            text is String &&
            bracketed is bool &&
            controller.sendPaste(text, bracketed: bracketed);
      case 'input':
        final text = value['text'];
        return _focusedTerminalWindow == link &&
            text is String &&
            (value['binaryMouse'] == true
                ? controller.sendMouse(text)
                : controller.send(text));
      case 'zoom':
        final delta = value['delta'];
        if (_focusedTerminalWindow != link ||
            !_readTerminalFont().wheelZoom ||
            delta is! int ||
            delta.abs() != 1) {
          return false;
        }
        await _zoomTerminal(delta);
        return true;
      case 'scroll':
        final lines = value['lines'];
        if (controller.closed ||
            lines is! int ||
            _focusedTerminalWindow != link) {
          return false;
        }
        controller.scroll(lines.clamp(-100000, 100000));
        return true;
      case 'restore':
      case 'panel':
        return _restoreTerminalWindow(link, panel: op == 'panel');
      case 'drop':
        final x = value['x'], y = value['y'];
        if (x is! double || y is! double || !x.isFinite || !y.isFinite) {
          return false;
        }
        if (!(await windowManager.getBounds()).contains(Offset(x, y))) {
          return false;
        }
        return _restoreTerminalWindow(link);
      case 'new':
        if (_focusedTerminalWindow != link) return false;
        await _createTerminalWindow();
        return true;
      case 'kill':
      case 'close':
        if (_terminalPanel.starting) return false;
        link.deciding = true;
        try {
          if (op == 'close') {
            // X closes idle editors. A session requiring a prompt goes
            // back to the main group intact, just like a dirty document.
            final policy = _terminalSetting('confirmOnKill') ?? 'editor';
            final names = _terminalSetting('ignoreProcessNames');
            if (!controller.closed &&
                (policy == 'editor' || policy == 'always') &&
                await controller.hasChildProcesses(names is List
                    ? names.whereType<String>().toSet()
                    : const {})) {
              return _restoreTerminalWindow(link);
            }
          }
          if (!_ownsTerminalWindow(link)) return true;
          if (op == 'kill') {
            try {
              await windowManager.focus();
            } on Object {
              // The confirmation remains owned by the workbench.
            }
          }
          if (!_ownsTerminalWindow(link) ||
              link.lost ||
              _closingWorkbenchWindow) {
            return false;
          }
          return await _closeEditorTerminals([item], confirmed: op == 'close');
        } finally {
          link.deciding = false;
          if (link.lost) _terminalWindowLost(link);
        }
    }
    return false;
  }
}
