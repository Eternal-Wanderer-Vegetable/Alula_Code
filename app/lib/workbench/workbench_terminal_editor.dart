part of 'workbench_page.dart';

/// A live terminal is an editor input, never an OpenDoc. The per-window
/// terminal owner controls its process, exit handling and generation.
final class _TerminalEditorInput implements _EditorTabInput {
  _TerminalEditorInput(this.id, this.item);
  @override
  final int id;
  PanelTerminal item;
  int lastActivationOrder = 0;
  @override
  String get name => item.identity.title;
  @override
  String? get path => null;
  @override
  bool get isDirty => false;
  @override
  DiskDocumentState get diskState => DiskDocumentState.current;
}

const _createTerminalEditor = 'workbench.action.createTerminalEditor';
const _createTerminalSame = 'workbench.action.createTerminalEditorSameGroup';
const _createTerminalSide = 'workbench.action.createTerminalEditorSide';
const _moveTerminalEditor = 'workbench.action.terminal.moveToEditor';
const _moveTerminalTab = 'workbench.action.terminal.moveToEditorActiveTab';
const _moveTerminalPanel = 'workbench.action.terminal.moveToTerminalPanel';
const _killTerminalEditor = 'workbench.action.terminal.killEditor';

extension _WorkbenchTerminalEditors on _WorkbenchPageState {
  PanelTerminal? get _editorTerminal =>
      _groups.isEmpty ? null : _focused._activeTerminal?.item;

  PanelTerminal? get _commandTerminal {
    final panel = _terminalPanel;
    if (panel.focus.hasFocus || panel.tabFocus.hasFocus) return panel.active;
    return _editorTerminal ?? panel.active;
  }

  void _registerTerminalEditors() {
    _registerTerminalWindows();
    void command(
        String id, String title, Future<void> Function() run, String enabled,
        {bool hidden = false,
        String? when,
        Future<void> Function(Object?)? arguments}) {
      _commands.register(Command(
          id: id,
          title: title,
          category: '终端',
          showInPalette: !hidden,
          enablement: enabled,
          when: when,
          shortcut: _keybindings.shortcutFor(id),
          run: run,
          runWithArguments: arguments));
    }

    const ready = 'terminalProcessSupported && !terminalStarting';
    const editor = 'terminalEditorActive && !terminalStarting';
    const panel = 'terminalPanelHasSessions && !terminalStarting';
    command(
        _createTerminalEditor, '在编辑器区域新建终端', () => _newEditorTerminal(), ready,
        arguments: (args) => _newEditorTerminal(arguments: args));
    command(_createTerminalSame, '在当前组新建终端',
        () => _newEditorTerminal(group: _focused), ready,
        hidden: true);
    command(_createTerminalSide, '在侧边新建终端',
        () => _newEditorTerminal(side: true), ready);
    command(_moveTerminalEditor, '移入编辑器区域', () async {
      final item = _terminalPanel.active;
      if (item != null) _putTerminalsInEditor([item]);
    }, panel, when: 'terminalPanelHasSessions');
    command(_moveTerminalTab, '将所选终端移入编辑器区域', () async {
      _putTerminalsInEditor(_terminalPanel.tabTargets());
    }, panel, hidden: true);
    command(_moveTerminalPanel, '移到面板', () async {
      final item = _editorTerminal;
      if (item != null) _returnTerminalToPanel(item);
    }, editor, when: 'terminalEditorActive');
    command(_killTerminalEditor, '关闭终端编辑器', () async {
      final item = _editorTerminal;
      if (item != null) await _closeEditorTerminals([item]);
    }, editor, when: 'terminalEditorActive');
  }

  Future<void> _newEditorTerminal(
      {EditorGroup? group, bool side = false, Object? arguments}) async {
    final origin = group ?? _focused;
    if (_terminalPanel.starting || !identical(_groups[origin.region], origin)) {
      return;
    }
    final profile = arguments is Map ? arguments['profileName'] : null;
    if (profile != null && profile is! String) return;
    final location = arguments is Map ? arguments['location'] : null;
    final beside = side || location is Map && location['viewColumn'] == -2;
    await _selectTerminalProfile(
        save: false,
        useDefault: profile == null,
        arguments: {
          if (profile != null) 'profileName': profile,
          'location': 'editor',
          if (arguments is Map) 'waitOnExit': arguments['waitOnExit'],
        },
        editorGroup: group,
        editorSide: beside,
        targetCurrent: () => identical(_groups[origin.region], origin));
  }

  EditorGroup? _terminalOwner(PanelTerminal item) => _groups.values
      .where((group) => group._terminals.any((input) => input.item == item))
      .firstOrNull;

  void _focusTerminalInput(PanelTerminal item) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _disposing ||
          _editorTerminal != item ||
          item.focus.context == null) {
        return;
      }
      item.focus.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _activateTerminalInput(EditorGroup group, _TerminalEditorInput input,
      {bool focus = true}) {
    if (!mounted ||
        _disposing ||
        !identical(_groups[group.region], group) ||
        !group._terminals.contains(input)) {
      return;
    }
    if (_active case final doc?) _flushInput(doc, commitComposition: true);
    if (_layout.panelMaximized && _layout.canMaximizePanel) {
      _layout.togglePanelMaximization();
    }
    _updateTerminalEditors(() {
      group._activateTerminal(input);
      _focusedRegion = group.region;
      _noteActiveDocument(group, input.id);
    });
    _syncCommandContext();
    _scheduleStateSave();
    if (focus) _focusTerminalInput(input.item);
  }

  void _putTerminalsInEditor(List<PanelTerminal> items,
      {EditorGroup? group, bool side = false, bool activate = true}) {
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        _terminalConfirmationPending ||
        _terminalPanel.starting ||
        items.isEmpty ||
        items.any((item) => _windowForTerminal(item) != null) ||
        !items.every(_terminalPanel.allSessions.contains)) {
      return;
    }
    final origin = group ?? _focused;
    if (!identical(_groups[origin.region], origin)) return;
    final target = side
        ? _quickAccessSideGroup(origin, null)
        : group ?? _editorGroupForImplicitOpen();
    if (target == null) {
      // A process created directly for a group must remain reachable.
      for (final item in items) {
        if (_terminalPanel.inEditor(item) && _terminalOwner(item) == null) {
          _returnTerminalToPanel(item);
        }
      }
      return;
    }
    final fromPanel = items.any(_terminalPanel.items.contains);
    _TerminalEditorInput? last;
    for (final item in items) {
      final source = _terminalOwner(item);
      final input = source?._terminals.firstWhere((t) => t.item == item) ??
          _TerminalEditorInput(--_nextWelcomeInputId, item);
      if (source != target) {
        if (source != null) _detachTerminalInput(source, input);
        if (!_terminalPanel.inEditor(item)) _terminalPanel.moveToEditor(item);
        if (!_terminalPanel.inEditor(item)) continue;
        target._terminals.add(input);
      }
      last = input;
    }
    if (last == null) return;
    if (fromPanel) _afterTerminalClose(focus: false);
    if (activate) {
      _activateTerminalInput(target, last);
    } else {
      _updateTerminalEditors(() {});
      _syncCommandContext();
    }
  }

  void _returnTerminalToPanel(PanelTerminal item,
      {PanelTerminal? target, bool after = true}) {
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        _terminalConfirmationPending ||
        _terminalPanel.starting ||
        _windowForTerminal(item) != null ||
        !_terminalPanel.inEditor(item) ||
        target != null &&
            (target.controller.closed ||
                !_terminalPanel.items.contains(target))) {
      return;
    }
    final source = _terminalOwner(item);
    if (source != null) {
      _updateTerminalEditors(() => _detachTerminalInput(
          source, source._terminals.firstWhere((t) => t.item == item)));
    }
    _terminalPanel.moveToPanel(item, target: target, after: after);
    _syncCommandContext();
    _scheduleStateSave();
    _revealTerminal();
  }

  void _detachTerminalInput(EditorGroup group, _TerminalEditorInput input) {
    if (!group._terminals.remove(input)) return;
    group.recentDocIds.remove(input.id);
    _editorTabLastWidths[group.region]?.remove(input.id);
    _editorTabHeldWidths[group.region]?.remove(input.id);
    if (group._activeTerminal == input) {
      group._restoreInput();
      _noteActiveDocument(group, group._activeInputId,
          activateGroup: group.region == _focusedRegion);
    }
    if (group._tabInputs.isEmpty &&
        _groups.length > 1 &&
        _layout.removeRegion(group.region)) {
      _groups.remove(group.region);
      if (_focusedRegion == group.region) {
        _focusedRegion = _mostRecentlyActiveRegion(excluding: group.region) ??
            _groups.keys.first;
      }
    }
  }

  /// Reconcile process replacements and root removal, including background
  /// editors. Matches are local to this window and a stable terminal id.
  void _terminalEditorsChanged() {
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        _groups.values.every((g) => g._terminals.isEmpty)) {
      return;
    }
    final editors = _terminalPanel.editorSessions;
    for (final group in _groups.values.toList()) {
      for (final input in group._terminals.toList()) {
        final next = editors.where((s) => s.id == input.item.id).firstOrNull;
        if (next == null) {
          _detachTerminalInput(group, input);
        } else {
          input.item = next;
        }
      }
    }
    if (_terminalEditorFramePending) return;
    _terminalEditorFramePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _terminalEditorFramePending = false;
      if (!mounted || _disposing || _closingWorkbenchWindow) return;
      _updateTerminalEditors(() {});
      _syncTerminalContext();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<bool> _closeEditorTerminals(List<PanelTerminal> items,
      {bool confirmed = false}) async {
    if (items.isEmpty) return true;
    if (!confirmed && _terminalConfirmationPending ||
        _closingWorkbenchWindow ||
        !items.every(_terminalPanel.inEditor)) {
      return false;
    }
    if (!confirmed && !await _confirmTerminalClose(items, window: false)) {
      return false;
    }
    if (!mounted || _disposing || !items.every(_terminalPanel.inEditor)) {
      return false;
    }
    final restore = items.contains(_editorTerminal);
    await Future.wait(items.map(_terminalPanel.remove));
    if (!mounted || _disposing) return true;
    _syncCommandContext();
    _scheduleStateSave();
    if (restore) _focusActiveEditorGroup();
    return true;
  }

  Widget _terminalEditorBody(EditorGroup group, _TerminalEditorInput input) =>
      Focus(
          canRequestFocus: false,
          onFocusChange: (focused) {
            if (focused &&
                group._activeTerminal == input &&
                group != _focused) {
              _activateTerminalInput(group, input, focus: false);
            }
          },
          child: TerminalEditorViewport(
            item: input.item,
            colors: _terminalIconColors(),
            showDimensions: _currentExplorerSettings.configuration
                    .forResource()
                    .getValue(
                        'terminal.integrated.resizeDimensionsOverlay.enabled') !=
                false,
            kill: () => unawaited(_closeEditorTerminals([input.item])),
          ));

  Widget _terminalEditorIcon(PanelTerminal item) {
    final tint = _terminalIconColors()[item.identity.color];
    return SizedBox(
        width: EditorTabFileIcon.slotWidth,
        child: ProductIcon(item.identity.icon,
            size: 16, color: tint == null ? null : Color(tint)));
  }

  Future<void> _terminalEditorMenu(
      EditorGroup group, _TerminalEditorInput input, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final item = input.item;
    final menu = await showMenu<String>(
        context: context,
        position: RelativeRect.fromRect(
            position & Size.zero, Offset.zero & overlay.size),
        items: const [
          PopupMenuItem(value: _moveTerminalPanel, child: Text('移到面板')),
          PopupMenuItem(value: _moveEditorToWindow, child: Text('移动到新窗口')),
          PopupMenuItem(value: _createTerminalSame, child: Text('在当前组新建终端')),
          PopupMenuItem(value: _createTerminalSide, child: Text('在侧边新建终端')),
          PopupMenuDivider(),
          PopupMenuItem(value: _killTerminalEditor, child: Text('关闭终端编辑器')),
        ]);
    if (!mounted ||
        _disposing ||
        menu == null ||
        input.item != item ||
        _terminalOwner(item) != group) {
      return;
    }
    switch (menu) {
      case _moveTerminalPanel:
        _returnTerminalToPanel(item);
      case _moveEditorToWindow:
        await _moveTerminalToWindow(item);
      case _killTerminalEditor:
        await _closeEditorTerminals([item]);
      case _createTerminalSame:
        await _newEditorTerminal(group: group);
      case _createTerminalSide:
        await _newEditorTerminal(group: group, side: true);
    }
  }
}
