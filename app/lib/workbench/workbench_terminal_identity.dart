part of 'workbench_page.dart';

extension _WorkbenchTerminalIdentity on _WorkbenchPageState {
  Map<String, int?> _terminalIconColors() {
    final theme = WorkbenchColors.of(context).id;
    final rules = _currentExplorerSettings.configuration
        .forResource()
        .getValue(colorCustomizationsSettingKey);
    return resolveTerminalProfileColors(
        theme,
        _syntaxThemeFor(theme)?.colors ?? const {},
        rules is Map<String, Object?> ? rules : const {});
  }

  void _registerTerminalIdentityCommands() {
    for (final (id, title) in [
      (renameTerminalCommand, '重命名活动终端'),
      (changeTerminalIcon, '更改终端图标'),
      (changeTerminalColor, '更改终端颜色'),
      (resetTerminalIdentity, '重置终端名称、图标和颜色'),
    ]) {
      for (final key in [
        id,
        if (id != resetTerminalIdentity) '${id}ActiveTab'
      ]) {
        _commands.register(Command(
            id: key,
            title: title,
            category: '终端',
            enablement: 'terminalIsOpen && !terminalStarting',
            showInPalette: key == id,
            run: () => _editTerminalIdentity(id,
                targetSession: key == id ? null : _terminalPanel.tabCursor)));
      }
    }
    _commands.register(Command(
        id: renameTerminalWithArg,
        title: '使用参数重命名终端',
        category: '终端',
        showInPalette: false,
        enablement: 'terminalIsOpen && !terminalStarting',
        run: () async => _profileWarning('请指定终端名称'),
        runWithArguments: (args) async {
          final name = args is Map ? args['name'] : null;
          if (name is! String || TerminalIdentity.clean(name).isEmpty) {
            _profileWarning('请指定终端名称');
            return;
          }
          final session = _commandTerminal;
          if (session != null) {
            _terminalPanel.updateIdentity(
                session, (identity) => identity.rename(name));
          }
        }));
  }

  Future<void> _editTerminalIdentity(String command,
      {PanelTerminal? targetSession}) async {
    final session = targetSession ?? _commandTerminal;
    if (session == null) return;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        (targetSession == null
            ? _commandTerminal == session
            : _terminalPanel.allSessions.contains(session));
    if (!current()) return;
    final identity = session.identity;
    if (command == renameTerminalCommand) {
      final input = await QuickInput.input(context,
          prompt: '输入终端名称，留空恢复默认名称',
          value: identity.title,
          selectInitialValue: true,
          position: _quickInputPosition);
      if (input != null && current()) {
        _terminalPanel.updateIdentity(
            session, (target) => target.rename(input));
      }
    } else if (command == resetTerminalIdentity) {
      _terminalPanel.updateIdentity(session, (target) => target.restore());
    } else {
      final icon = command == changeTerminalIcon;
      final colors = _terminalIconColors();
      Future<void> apply(String? id) async {
        if (!current()) return;
        _terminalPanel.updateIdentity(session, (target) {
          if (icon) {
            target.setIcon(id);
          } else {
            target.setColor(id);
          }
        });
      }

      final choices =
          icon ? ProductIcons.registeredIds : terminalColorChoices.keys;
      await QuickInput.show(context,
          position: _quickInputPosition,
          hint: icon ? '选择终端图标' : '选择终端颜色',
          items: [
            QuickItem(
                label: icon ? '恢复默认图标' : '恢复默认颜色', onRun: () => apply(null)),
            for (final id in choices)
              QuickItem(
                  label: icon ? id : terminalColorChoices[id]!,
                  description: icon ? null : id,
                  leading: ProductIcon(icon ? id : identity.icon,
                      size: 16,
                      color: icon || colors[id] == null
                          ? null
                          : Color(colors[id]!)),
                  initiallyActive:
                      id == (icon ? identity.icon : identity.color),
                  onRun: () => apply(id)),
          ]);
    }
    if (!current()) return;
    if (_terminalPanel.inEditor(session)) {
      _focusTerminalInput(session);
    } else if (_terminalVisible) {
      _focusVisiblePanel();
    }
  }
}
