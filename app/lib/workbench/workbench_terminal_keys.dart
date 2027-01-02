part of 'workbench_page.dart';

extension _WorkbenchTerminalKeys on _WorkbenchPageState {
  void _registerTerminalKeys() {
    for (final entry in terminalMarkCommands.entries) {
      _commands.register(Command(
        id: entry.key,
        title: entry.value,
        category: '终端',
        shortcut: _keybindings.shortcutFor(entry.key),
        when: 'terminalIsOpen',
        run: () async {
          final item = _commandTerminal;
          if (item == null || item.controller.closed) return;
          if (item.focus.context == null) _switchTerminal(item.id);
          if (!item.focus.hasPrimaryFocus) {
            item.focus.requestFocus();
            await WidgetsBinding.instance.endOfFrame;
          }
          if (mounted && !_disposing && identical(_commandTerminal, item)) {
            await TerminalViewport.markCommand(item.focus, entry.key);
          }
        },
      ));
    }

    for (final entry in terminalFindCommands.entries) {
      _commands.register(Command(
        id: entry.key,
        title: entry.value,
        category: '终端',
        shortcut: _keybindings.shortcutFor(entry.key),
        when: 'terminalIsOpen',
        run: () async {
          final item = _commandTerminal;
          if (item == null || item.controller.closed) return;
          if (item.focus.context == null && entry.key != terminalFindHide) {
            _switchTerminal(item.id);
            await WidgetsBinding.instance.endOfFrame;
          }
          if (mounted && !_disposing && item == _commandTerminal) {
            TerminalViewport.findCommand(item.focus, entry.key);
          }
        },
      ));
    }

    for (final (id, title, all) in [
      (terminalSelectAllCommand, '选择终端全部内容', true),
      (terminalClearSelectionCommand, '清除终端选择', false),
    ]) {
      _commands.register(Command(
          id: id,
          title: title,
          category: '终端',
          shortcut: _keybindings.shortcutFor(id),
          when: 'terminalIsOpen',
          run: () async {
            final item = _commandTerminal;
            if (item == null || item.controller.closed) return;
            if (!item.focus.hasPrimaryFocus) {
              item.focus.requestFocus();
              await WidgetsBinding.instance.endOfFrame;
            }
            if (mounted && !_disposing && identical(_commandTerminal, item)) {
              TerminalViewport.changeSelection(item.focus, all: all);
            }
          }));
    }

    _commands.register(Command(
      id: terminalTabModeCommand,
      title: '切换 Tab 键移动焦点',
      category: '终端',
      shortcut: _keybindings.shortcutFor(terminalTabModeCommand),
      when: 'terminalFocus',
      run: _toggleTerminalTabMode,
    ));
    _commands.register(Command(
      id: sendSequenceCommand,
      title: '发送按键序列',
      category: '终端',
      when: 'terminalFocus',
      showInPalette: false,
      run: () async {},
      runWithArguments: (args) async {
        final node = _commandTerminal?.focus;
        if (node == null) return;
        if (args case {'text': final String text}) {
          TerminalViewport.sendSequence(node, text);
        }
      },
    ));
    _commands.register(Command(
      id: copyClearCommand,
      title: '复制并清除终端选区',
      category: '终端',
      when: 'terminalFocus',
      showInPalette: false,
      run: () async {
        final node = _commandTerminal?.focus;
        if (node != null) await TerminalViewport.copyAndClear(node);
      },
    ));
  }

  bool _dispatchTerminalKey(
      KeyEvent event, TerminalKeySettings settings, bool selected) {
    final item = _commandTerminal;
    if (item == null || !item.focus.hasPrimaryFocus) return false;
    final chord = _commandChordForEvent(event);
    final local = {
      'terminalFocus': true,
      'terminalFocusInAny': true,
      'terminalShellType': item.shellType,
      'terminalShellIntegrationEnabled': item.controller.integrationEnabled,
      'terminalFindVisible': TerminalViewport.findVisible(item.focus),
      'terminalTextSelected': selected,
      'terminalTextSelectedInFocused': selected,
      'editorTextFocus': false,
      'activeEditorTextFocus': false,
      'textInputFocus': false,
    };
    bool matches(String? expression) =>
        _commands.context.matches(expression, overrides: local);

    // Chords are resolved before the skip list, even in send-to-shell mode.
    // A repeat must not be interpreted as the second stroke of a prefix.
    if (_commandChord.isPending && !settings.allowChords) {
      _clearPendingCommandChord();
    }
    if (settings.allowChords &&
        (_commandChord.isPending || chord.key != LogicalKeyboardKey.escape)) {
      if (event is KeyRepeatEvent && _commandChord.isPending) return true;
      if (event is KeyDownEvent &&
          _advanceCommandChord(event, chord, matchesWhen: matches)) {
        return true;
      }
    }
    final binding = _keybindings.bindingForChord(chord, matchesWhen: matches);
    if (binding == null ||
        binding.isUnbound ||
        !settings.intercept(binding.commandId, meta: chord.meta) ||
        !_commands.isEnabled(binding.commandId)) {
      return false;
    }
    if (terminalMarkCommands.containsKey(binding.commandId) &&
        !TerminalViewport.canMark(item.focus, binding.commandId)) {
      return false;
    }
    if (event is KeyDownEvent || binding.commandId == sendSequenceCommand) {
      _runShortcutCommand(binding, event: event is KeyDownEvent ? event : null);
    }
    return true;
  }
}
