part of 'workbench_page.dart';

const _terminalPrefix = 'term ';

// All title bar renderers resolve visibility and enablement from CommandService.
const _terminalMenuGroups = [
  [
    (newTerminalCommand, '新建终端(&&N)'),
    (_newTerminalWindow, '在新窗口中新建终端'),
    (newTerminalWithProfile, '使用配置文件新建终端…(&&P)'),
    (selectDefaultTerminalProfile, '选择默认配置文件…(&&D)'),
  ],
  [
    (runTerminalFile, '运行活动文件(&&A)'),
    (runTerminalSelection, '运行所选文本(&&T)'),
  ],
  [
    (quickOpenTerminalCommand, '切换活动终端…(&&S)'),
    (previousTerminalCommand, '上一个终端(&&B)'),
    (nextTerminalCommand, '下一个终端(&&F)'),
  ],
  [
    (renameTerminalCommand, '重命名活动终端…(&&R)'),
    (changeTerminalIcon, '更改图标…(&&I)'),
    (changeTerminalColor, '更改颜色…(&&C)'),
    (resetTerminalIdentity, '恢复默认外观'),
  ],
  [
    (showTerminalEnvironment, '显示环境贡献…'),
    (relaunchTerminalCommand, '重新启动活动终端'),
    (closeTerminalCommand, '终止活动终端(&&K)'),
    (killAllTerminalsCommand, '终止所有终端'),
  ],
];

extension _WorkbenchTerminalEntry on _WorkbenchPageState {
  WalkthroughDefinition _visibleWalkthrough(WalkthroughDefinition guide) {
    if (_commands.isEnabled(quickOpenTerminalCommand) &&
        _terminalPanel.items.isEmpty) {
      return guide;
    }
    return WalkthroughDefinition(
        id: guide.id,
        title: guide.title,
        description: guide.description,
        steps: guide.steps.where((s) => s.id != 'terminal').toList());
  }

  void _registerTerminalEntryCommands() {
    _registerTerminalRunCommands();
    for (final route in TerminalRoute.values) {
      _commands.register(Command(
          id: route.id,
          category: '终端',
          title: route.title,
          showInPalette: false,
          run: () => _routeTerminal(route, const []),
          runWithPositionalArguments: (args) => _routeTerminal(route, args)));
    }
    _commands.register(Command(
        id: openNativeConsoleCommand,
        category: '终端',
        title: '打开新的外部终端',
        shortcut: _keybindings.shortcutFor(openNativeConsoleCommand),
        run: _openExternalTerminal));
    _commands.register(Command(
        id: quickOpenTerminalCommand,
        category: '终端',
        title: '显示所有打开的终端',
        when: 'terminalProcessSupported || terminalHasBeenCreated',
        enablement: '!terminalStarting',
        run: () => _runQuickOpenAction(_terminalPrefix)));
    for (final (direction, title, step) in [
      ('Next', '选择下一个终端', 1),
      ('Previous', '选择上一个终端', -1),
    ]) {
      _commands.register(Command(
          id: 'workbench.action.quickOpenNavigate${direction}InTerminalPicker',
          title: title,
          category: '终端',
          showInPalette: false,
          enablement: 'inTerminalPicker',
          run: () async => QuickInput.navigate(_commands, 'term', step)));
    }
  }

  Future<void> _showTerminalQuickAccess(String value, FocusNode? restoreFocus,
      _QuickAccessRedirect redirect) async {
    final owner = _terminalPicker = Object();
    _commands.context.setValues({'inTerminalPicker': true});
    final colors = _terminalIconColors();
    bool current(PanelTerminal item, String command) =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        _terminalPanel.allSessions.contains(item) &&
        _commands.isEnabled(command);

    List<QuickItem> entries(String input) {
      final query = input.startsWith(_terminalPrefix)
          ? input.substring(_terminalPrefix.length).trim()
          : input.trim();
      final rows = <QuickItem>[];
      String? previous;
      for (final item in _terminalPanel.allSessions) {
        if (fuzzyScore(query, item.label) == null) continue;
        final tint = colors[item.identity.color];
        final group = _windowForTerminal(item) != null
            ? '辅助窗口'
            : _terminalPanel.inEditor(item)
                ? '编辑器'
                : '面板';
        if (previous != group) {
          rows.add(QuickItem(label: group, kind: QuickItemKind.separator));
          previous = group;
        }
        rows.add(QuickItem(
            label: item.label,
            description: item.identity.description,
            semanticsLabel: item.details,
            leading: ProductIcon(item.identity.icon,
                size: 16, color: tint == null ? null : Color(tint)),
            initiallyActive: item == _commandTerminal,
            commandId: switchTerminalCommand,
            arguments: item.id,
            onRunInBackground: (_) async {
              if (!current(item, switchTerminalCommand)) return;
              _switchTerminal(item.id, focus: false);
            },
            buttons: [
              QuickItemButton(
                  icon: Icons.edit_outlined,
                  tooltip: '重命名终端',
                  onRun: () async {
                    if (current(item, renameTerminalCommand)) {
                      await _editTerminalIdentity(renameTerminalCommand,
                          targetSession: item);
                    }
                  }),
              QuickItemButton(
                  icon: Icons.delete_outline,
                  tooltip: '终止终端',
                  keepOpen: true,
                  onRun: () async {
                    if (current(item, closeTerminalCommand)) {
                      await _killTerminals(all: false, target: item);
                    }
                  }),
            ]));
      }
      if (rows.isNotEmpty) {
        rows.add(const QuickItem(label: '', kind: QuickItemKind.separator));
      }
      for (final id in [newTerminalCommand, newTerminalWithProfile]) {
        rows.add(QuickItem(
            label: _commands.byId(id)!.title,
            leading: const Icon(Icons.add, size: 16),
            commandId: id));
      }
      return rows;
    }

    await QuickInput.show(context,
        hint: '输入终端名称',
        topInset: _quickAccessTopInset,
        position: _quickInputPosition,
        initialValue: value,
        queryPrefix: 'term',
        restoreFocus: restoreFocus,
        resolveRestoreFocus: _terminalPanel
            .pickerReturn(restoreFocus ?? QuickInput.externalFocus()),
        dismissForKeyEvent: _quickInputFocusTransfer,
        redirectOnInput: redirect,
        itemsProvider: entries,
        itemsRefresh: _terminalPanel,
        commands: _commands,
        items: const [],
        onClose: () => scheduleMicrotask(() {
              if (!mounted || _disposing || owner != _terminalPicker) return;
              _terminalPicker = null;
              _commands.context.setValues({'inTerminalPicker': false});
            }));
  }
}
