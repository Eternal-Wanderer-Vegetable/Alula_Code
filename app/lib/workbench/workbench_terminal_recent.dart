part of 'workbench_page.dart';

enum _RecentAction { run, insert, output, file }

extension _WorkbenchTerminalRecent on _WorkbenchPageState {
  Future<void> _showTerminalRecent(bool directories,
      {PanelTerminal? target, TerminalWindowLink? detached}) async {
    if (_terminalRecentOpen ||
        _disposing ||
        _closingWorkbenchWindow ||
        _terminalConfirmationPending ||
        _terminalPanel.starting) {
      return;
    }
    _terminalRecentOpen = true;
    final workspace = _quickOpenWorkspaceGeneration, profile = _activeProfileId;
    bool live() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        !_terminalConfirmationPending &&
        workspace == _quickOpenWorkspaceGeneration &&
        profile == _activeProfileId;
    try {
      // An auxiliary renderer sends only a request for its own session. Keep
      // the history files, picker and validation in the owning workbench.
      if (detached != null) {
        if (!_ownsTerminalWindow(detached) ||
            _focusedTerminalWindow != detached) {
          return;
        }
        await windowManager.focus();
        for (var i = 0;
            i < 25 &&
                live() &&
                (_mainWindowFocused != true ||
                    _focusedTerminalWindow == detached);
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        if (_mainWindowFocused != true ||
            _focusedTerminalWindow != null ||
            !_ownsTerminalWindow(detached)) {
          return;
        }
      }
      // Focusing the owner starts a trust refresh. Capture its generation
      // after the handoff and revoke on any subsequent transition.
      final focus = _mainNativeFocusGeneration;
      final trust = _workspaceTrustGeneration;
      final trusted = _currentExplorerSettings.configuration.workspaceTrusted;
      bool active() =>
          live() &&
          focus == _mainNativeFocusGeneration &&
          trust == _workspaceTrustGeneration &&
          trusted == _currentExplorerSettings.configuration.workspaceTrusted &&
          _mainWindowFocused != false &&
          _focusedTerminalWindow == null;
      if (!active()) return;
      var selected = target ?? _runTarget;
      if (selected == null && !directories) {
        await _selectTerminalProfile(
            save: false,
            useDefault: true,
            targetCurrent: active,
            onCreated: (item) => selected = item);
      }
      final item = selected;
      if (item == null ||
          !active() ||
          item.controller.closed ||
          _windowForTerminal(item) != detached) {
        return;
      }
      if (detached == null && item.focus.context == null) {
        _switchTerminal(item.id);
        await WidgetsBinding.instance.endOfFrame;
      }
      final owner = _terminalPanel.history;
      final view = item.controller.history;
      if (owner == null || view == null || !active() || !view.enabled) return;
      final editor = _terminalPanel.inEditor(item);
      final version = item.controller.inputVersion;
      bool current() =>
          active() &&
          !item.controller.closed &&
          item.controller.inputVersion == version &&
          _terminalPanel.allSessions.contains(item) &&
          _windowForTerminal(item) == detached &&
          _terminalPanel.inEditor(item) == editor &&
          (detached != null
              ? _ownsTerminalWindow(detached)
              : editor
                  ? _editorTerminal == item
                  : _terminalPanel.active == item && _terminalVisible);
      if (!current()) return;
      final scope = workspaceStateFileKey(jsonEncode([
        profile,
        _profileWorkspace ??
            _workspaceRoots.paths.map(workspaceStateIdentity).toList(),
        item.shellType,
        directories
      ]));
      final restore =
          await _recentPicker(item, view, owner, scope, directories, current);
      if (restore &&
          active() &&
          _terminalPanel.allSessions.contains(item) &&
          _windowForTerminal(item) == detached &&
          (detached != null ||
              (editor
                  ? _editorTerminal == item
                  : _terminalPanel.active == item && _terminalVisible))) {
        _switchTerminal(item.id);
      }
    } on Object {
      if (live()) _profileWarning('无法读取终端历史或目标已关闭');
    } finally {
      _validateRecentPicker = null;
      _terminalRecentOpen = false;
    }
  }

  Future<bool> _recentPicker(
      PanelTerminal item,
      TerminalHistorySession view,
      TerminalHistory owner,
      String scope,
      bool directories,
      bool Function() current) async {
    final controller = item.controller;
    final screen = controller.screen;
    final metadata = directories ? null : await controller.commands();
    if (!current() || screen.alternate || (!directories && metadata == null)) {
      return true;
    }
    final content = screen.content;
    final original = screen.viewport;
    var valid = true, previewing = false, fuzzy = false, busy = false;
    ModalRoute<Object?>? route;
    bool usable() =>
        valid &&
        current() &&
        view.enabled &&
        !screen.alternate &&
        screen.content == content;
    void check() {
      if (usable()) return;
      valid = false;
      final shown = route;
      if (shown != null) {
        scheduleMicrotask(() {
          if (shown.isActive) shown.navigator?.removeRoute(shown);
        });
      }
    }

    void preview(TerminalRecentItem? row) {
      if (!usable()) return;
      final start = row?.first;
      if (start == null && !previewing) return;
      previewing = start != null;
      TerminalViewport.previewRecent(item.focus, content,
          start: start, last: row?.last);
      controller.previewScroll(start ?? original);
    }

    _validateRecentPicker = check;
    var rows =
        await terminalRecentItems(view, metadata, directories: directories);
    if (rows.isEmpty || !usable()) return true;
    var pins = await owner.recentPins(scope);
    if (!mounted || !usable()) return true;
    final refresh = ValueNotifier(0);
    (_RecentAction, TerminalRecentItem)? chosen;
    Future<void> choose(_RecentAction action, TerminalRecentItem row) async {
      if (!busy && usable()) chosen = (action, row);
    }

    Future<bool> fresh(TerminalRecentItem row) async {
      if (!usable()) return false;
      if (row.executing) return true;
      final latest = await view.entries(
          directories: directories,
          refreshNative: row.entry.source == TerminalHistorySource.native);
      return usable() &&
          latest.any((entry) =>
              entry.value == row.raw &&
              entry.source == row.entry.source &&
              entry.file == row.entry.file);
    }

    Future<void> update(Future<void> Function() change) async {
      if (busy || !usable()) return;
      busy = true;
      try {
        await change();
        if (!usable()) return;
        rows =
            await terminalRecentItems(view, metadata, directories: directories);
        pins = await owner.recentPins(scope);
        if (usable() && route?.isCurrent == true) refresh.value++;
      } finally {
        busy = false;
      }
    }

    Future<void> copy(TerminalRecentItem row) async {
      if (!await fresh(row) || route?.isCurrent != true) return;
      try {
        await Clipboard.setData(ClipboardData(text: row.raw))
            .timeout(const Duration(seconds: 3));
      } on Object {
        if (usable()) _profileWarning('无法复制终端历史记录');
      }
    }

    Future<void> clear() async {
      await owner.clearPrevious();
      if (usable() && !owner.lastWriteSucceeded) _profileWarning('无法清除终端历史记录');
    }

    QuickItem make(TerminalRecentItem row, {bool pinned = false}) => QuickItem(
            label: row.label,
            description: row.description,
            onPreview: () => preview(row),
            onRun: () => choose(_RecentAction.run, row),
            buttons: [
              QuickItemButton(
                  icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  tooltip: pinned ? '取消固定' : '固定',
                  keepOpen: true,
                  onRun: () => update(() async {
                        if (!await owner.setRecentPin(
                                scope, row.pin, !pinned) &&
                            usable()) {
                          _profileWarning('无法保存固定项');
                        }
                      })),
              QuickItemButton(
                  icon: Icons.copy,
                  tooltip: directories ? '复制目录' : '复制命令',
                  keepOpen: true,
                  onRun: () => copy(row)),
              QuickItemButton(
                  icon: Icons.edit_outlined,
                  tooltip: '插入但不执行 (Alt+Enter)',
                  altEnter: true,
                  acceptModifiedClick: true,
                  onRun: () => choose(_RecentAction.insert, row)),
              if (row.hasOutput)
                QuickItemButton(
                    icon: Icons.subject,
                    tooltip: '查看命令输出',
                    onRun: () => choose(_RecentAction.output, row)),
              if (row.entry.source == TerminalHistorySource.previous)
                QuickItemButton(
                    icon: Icons.close,
                    tooltip: '从历史记录中移除',
                    keepOpen: true,
                    onRun: () => update(() async {
                          if (!await fresh(row)) return;
                          await owner.remove(row.raw, directory: directories);
                          if (usable() && !owner.lastWriteSucceeded) {
                            _profileWarning('无法移除历史记录');
                          }
                        })),
              if (row.entry.file != null)
                QuickItemButton(
                    icon: Icons.file_open_outlined,
                    tooltip: '打开 Shell 历史记录文件',
                    onRun: () => choose(_RecentAction.file, row)),
            ]);
    List<QuickItem> provide(String query) {
      final items = <QuickItem>[];
      if (!usable()) return items;
      if (query.isEmpty && pins.isNotEmpty) {
        final byPin = {for (final row in rows) row.pin: row};
        for (final pin in pins) {
          final row = byPin[pin];
          if (row == null) continue;
          if (items.isEmpty) {
            items.add(
                const QuickItem(label: '已固定', kind: QuickItemKind.separator));
          }
          items.add(make(row, pinned: true));
        }
      }
      TerminalHistorySource? previous;
      for (final row in rows) {
        if (!row.matches(query, fuzzy: fuzzy)) continue;
        final source = row.entry.source;
        if (source != previous) {
          previous = source;
          final label = switch (source) {
            TerminalHistorySource.current => '当前会话',
            TerminalHistorySource.previous => '先前会话',
            TerminalHistorySource.native =>
              '${item.shellType} 历史记录 · ${row.entry.file!.label}',
          };
          items.add(QuickItem(label: label, kind: QuickItemKind.separator));
        }
        items.add(make(row));
      }
      if (items.isEmpty) preview(null);
      return items;
    }

    controller.addListener(check);
    _commands.context.setValue('inTerminalRunCommandPicker', true);
    try {
      await QuickInput.show(context,
          position: _quickInputPosition,
          hint: directories
              ? '选择要转到的目录 (按住 Alt 可编辑命令)'
              : '选择要运行的命令 (按住 Alt 可编辑命令)',
          items: const [],
          itemsProvider: provide,
          itemsRefresh: refresh,
          resolveRestoreFocus: () => null,
          inputActionBuilder: (ctx, value, rebuild) {
            route = ModalRoute.of(ctx);
            check();
            return Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  tooltip: '模糊搜索',
                  isSelected: fuzzy,
                  icon: const Icon(Icons.filter_alt_outlined),
                  selectedIcon: const Icon(Icons.filter_alt),
                  onPressed: () {
                    fuzzy = !fuzzy;
                    refresh.value++;
                  }),
              if (!directories)
                IconButton(
                    tooltip: '清除上一会话历史记录',
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: () => update(clear))
            ]);
          });
    } finally {
      route = null;
      controller.removeListener(check);
      _commands.context.setValue('inTerminalRunCommandPicker', false);
      if (previewing &&
          mounted &&
          !_disposing &&
          !controller.closed &&
          screen.content == content) {
        TerminalViewport.previewRecent(item.focus, content);
        controller.previewScroll(original);
      }
      refresh.dispose();
    }
    final selection = chosen;
    if (selection == null || !usable()) return true;
    final (action, row) = selection;
    if (action == _RecentAction.output) {
      final text = await row.output(controller, content);
      if (text == null || !usable()) return true;
      await _openReadOnlyPreference('终端输出',
          'terminal-output://${item.pid}/$content/${row.first}', () => text);
      return false;
    }
    if (action == _RecentAction.file) {
      if (!await fresh(row)) return true;
      await _openFileAndFocus(row.entry.file!.path);
      return false;
    }
    final execute = action == _RecentAction.run;
    final raw = directories
        ? terminalDirectoryCommand(row.raw, item.shellType,
            windows: Platform.isWindows)
        : row.raw;
    final bracketed = screen.modes['paste'] == true;
    final data = raw == null
        ? null
        : terminalRecentInput(raw, execute: execute, bracketed: bracketed);
    if (data == null) {
      _profileWarning('无法安全发送此项。插入多行命令需要终端支持括号粘贴。');
      return true;
    }
    if (execute &&
        !directories &&
        (row.record?['trusted'] != true ||
            row.raw.contains(RegExp(r'[\r\n]')))) {
      if (!mounted) return true;
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) {
            route = ModalRoute.of(ctx);
            check();
            return AlertDialog(
                title: const Text('运行此历史命令？'),
                content: SingleChildScrollView(child: Text(row.raw)),
                actions: [
                  TextButton(
                      autofocus: true,
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('运行')),
                ]);
          });
      if (confirmed != true || !usable()) return true;
    }
    if (!await fresh(row) ||
        !usable() ||
        bracketed != (screen.modes['paste'] == true)) {
      if (current()) _profileWarning('历史记录已更改，请重新选择');
      return true;
    }
    if (!controller.sendExecution(data)) {
      _profileWarning('终端当前无法接收输入');
    } else {
      controller.previewScroll(screen.base);
    }
    return true;
  }
}
