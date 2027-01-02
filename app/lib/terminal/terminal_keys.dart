import 'package:flutter/services.dart';

import 'terminal_skip_shell.dart';

const terminalDetectedLink = 'workbench.action.terminal.openDetectedLink';
const terminalFileLink = 'workbench.action.terminal.openFileLink';
const terminalUrlLink = 'workbench.action.terminal.openUrlLink';
const terminalLinkCommands = {
  terminalDetectedLink: '打开检测到的链接...',
  terminalFileLink: '打开上一个本地文件链接',
  terminalUrlLink: '打开上一个 URL 链接',
};

const terminalRecentCommand = 'workbench.action.terminal.runRecentCommand';
const terminalRecentDirectory = 'workbench.action.terminal.goToRecentDirectory';
const terminalRecentCommands = {
  terminalRecentCommand: '运行最近的命令...',
  terminalRecentDirectory: '转到最近的目录...',
};

const terminalPreviousCommand =
    'workbench.action.terminal.scrollToPreviousCommand';
const terminalNextCommand = 'workbench.action.terminal.scrollToNextCommand';
const terminalSelectPreviousCommand =
    'workbench.action.terminal.selectToPreviousCommand';
const terminalSelectNextCommand =
    'workbench.action.terminal.selectToNextCommand';
const terminalSelectPreviousLine =
    'workbench.action.terminal.selectToPreviousLine';
const terminalSelectNextLine = 'workbench.action.terminal.selectToNextLine';
const terminalCopyLast = 'workbench.action.terminal.copyLastCommand';
const terminalCopyOutput = 'workbench.action.terminal.copyLastCommandOutput';
const terminalCopyBoth =
    'workbench.action.terminal.copyLastCommandAndLastCommandOutput';
const terminalMarkCommands = {
  terminalPreviousCommand: '滚动到上一条命令',
  terminalNextCommand: '滚动到下一条命令',
  terminalSelectPreviousCommand: '选择到上一条命令',
  terminalSelectNextCommand: '选择到下一条命令',
  terminalSelectPreviousLine: '选择到上一行',
  terminalSelectNextLine: '选择到下一行',
  terminalCopyLast: '复制上一条命令',
  terminalCopyOutput: '复制上一条命令的输出',
  terminalCopyBoth: '复制上一条命令及其输出',
};

const terminalFindFocus = 'workbench.action.terminal.focusFind';
const terminalFindHide = 'workbench.action.terminal.hideFind';
const terminalFindCase = 'workbench.action.terminal.toggleFindCaseSensitive';
const terminalFindWord = 'workbench.action.terminal.toggleFindWholeWord';
const terminalFindRegex = 'workbench.action.terminal.toggleFindRegex';
const terminalFindPrevious = 'workbench.action.terminal.findPrevious';
const terminalFindNext = 'workbench.action.terminal.findNext';
const terminalFindCommands = {
  terminalFindFocus: '聚焦查找',
  terminalFindHide: '隐藏查找',
  terminalFindCase: '切换查找区分大小写',
  terminalFindWord: '切换查找全字匹配',
  terminalFindRegex: '切换查找正则表达式',
  terminalFindPrevious: '查找上一个',
  terminalFindNext: '查找下一个',
};

const terminalSelectAllCommand = 'workbench.action.terminal.selectAll';
const terminalClearSelectionCommand =
    'workbench.action.terminal.clearSelection';
const terminalTabModeCommand = 'editor.action.toggleTabFocusMode';
const sendSequenceCommand = 'workbench.action.terminal.sendSequence';
const copyClearCommand = 'workbench.action.terminal.copyAndClearSelection';
const terminalCopyCommand = 'workbench.action.terminal.copySelection';
const terminalHtmlCommand = 'workbench.action.terminal.copySelectionAsHtml';
const terminalPrimaryCommand = 'workbench.action.terminal.pasteSelection';
const terminalPasteCommand = 'workbench.action.terminal.paste';

typedef TerminalKeyHandler = bool Function(
    KeyEvent, TerminalKeySettings, bool selected);

/// Keep the owner's overrides private. A detached renderer only handles its
/// own local commands, never arbitrary commands from the main workbench.
class TerminalKeySettings {
  const TerminalKeySettings(
      {this.allowChords = true,
      this.sendToShell = false,
      this.optionIsMeta = false,
      this.mnemonics = false,
      Map<String, bool> overrides = const {}})
      : _overrides = overrides;

  final bool allowChords, sendToShell, optionIsMeta, mnemonics;
  final Map<String, bool> _overrides;

  factory TerminalKeySettings.read(Object? Function(String) setting) {
    final commands = setting('commandsToSkipShell');
    final overrides = <String, bool>{};
    if (commands is List) {
      for (final entry in commands.whereType<String>()) {
        final add = !entry.startsWith('-');
        final id = add ? entry : entry.substring(1);
        if (id.isNotEmpty &&
            id.length <= 512 &&
            (overrides.length < 4096 || overrides.containsKey(id))) {
          overrides[id] = add;
        }
      }
    }
    return TerminalKeySettings(
      allowChords: setting('allowChords') != false,
      sendToShell: setting('sendKeybindingsToShell') == true,
      optionIsMeta: setting('macOptionIsMeta') == true,
      mnemonics: setting('allowMnemonics') == true,
      overrides: Map.unmodifiable(overrides),
    );
  }

  bool intercept(String id, {bool meta = false}) =>
      !sendToShell &&
      (meta ||
          (_overrides[id] ??
              (id == terminalDetectedLink || terminalSkipShell.contains(id))));

  List<Object> get wire => [
        allowChords,
        sendToShell,
        optionIsMeta,
        mnemonics,
        {
          for (final id in const [
            terminalPreviousCommand,
            terminalNextCommand,
            terminalSelectPreviousCommand,
            terminalSelectNextCommand,
            terminalSelectAllCommand,
            terminalClearSelectionCommand,
            terminalTabModeCommand,
            sendSequenceCommand,
            copyClearCommand,
            terminalCopyCommand,
            terminalPasteCommand,
            terminalHtmlCommand,
            terminalPrimaryCommand,
            'workbench.action.terminal.new',
            'workbench.action.terminal.killEditor',
            'workbench.action.closeWindow'
          ])
            if (_overrides.containsKey(id)) id: _overrides[id]!,
        }
      ];
  factory TerminalKeySettings.decode(List data) => TerminalKeySettings(
        allowChords: data[0] as bool,
        sendToShell: data[1] as bool,
        optionIsMeta: data[2] as bool,
        mnemonics: data[3] as bool,
        overrides: Map<String, bool>.unmodifiable(data[4] as Map),
      );
}

/// VT fallback for keys not consumed by a command. Printable input, including
/// IME and dead-key commits, stays on the text-input channel.
String? terminalKeySequence(
  LogicalKeyboardKey key, {
  required bool cursor,
  bool control = false,
  bool alt = false,
  bool shift = false,
  bool meta = false,
  bool mac = false,
  bool optionIsMeta = false,
}) {
  if (meta) return null;
  final modifier = 1 + (control ? 4 : 0) + (alt ? 2 : 0) + (shift ? 1 : 0);
  final prefix = alt ? '\x1b' : '';
  final direction = switch (key) {
    LogicalKeyboardKey.arrowUp => 'A',
    LogicalKeyboardKey.arrowDown => 'B',
    LogicalKeyboardKey.arrowRight => 'C',
    LogicalKeyboardKey.arrowLeft => 'D',
    LogicalKeyboardKey.home => 'H',
    LogicalKeyboardKey.end => 'F',
    _ => null,
  };
  final function = switch (key) {
    LogicalKeyboardKey.f1 => 'P',
    LogicalKeyboardKey.f2 => 'Q',
    LogicalKeyboardKey.f3 => 'R',
    LogicalKeyboardKey.f4 => 'S',
    _ => null,
  };
  final code = direction ?? function;
  if (code != null) {
    if (modifier != 1) return '\x1b[1;$modifier$code';
    return cursor || function != null ? '\x1bO$code' : '\x1b[$code';
  }
  final tilde = switch (key) {
    LogicalKeyboardKey.delete => 3,
    LogicalKeyboardKey.f5 => 15,
    LogicalKeyboardKey.f6 => 17,
    LogicalKeyboardKey.f7 => 18,
    LogicalKeyboardKey.f8 => 19,
    LogicalKeyboardKey.f9 => 20,
    LogicalKeyboardKey.f10 => 21,
    LogicalKeyboardKey.f11 => 23,
    LogicalKeyboardKey.f12 => 24,
    _ => null,
  };
  final n = tilde;
  if (n != null) return modifier == 1 ? '\x1b[$n~' : '\x1b[$n;$modifier~';
  switch (key) {
    case LogicalKeyboardKey.insert:
      return control || shift ? null : '\x1b[2~';
    case LogicalKeyboardKey.pageUp:
    case LogicalKeyboardKey.pageDown:
      final page = key == LogicalKeyboardKey.pageUp ? 5 : 6;
      return control ? '\x1b[$page;$modifier~' : '\x1b[$page~';
    case LogicalKeyboardKey.enter:
    case LogicalKeyboardKey.numpadEnter:
      return '$prefix\r';
    case LogicalKeyboardKey.backspace:
      return prefix + (control ? '\b' : '\x7f');
    case LogicalKeyboardKey.escape:
      return '$prefix\x1b';
    case LogicalKeyboardKey.tab:
      return shift ? '\x1b[Z' : '\t';
  }
  final letter = key.keyId - LogicalKeyboardKey.keyA.keyId;
  if (alt && (!mac || optionIsMeta)) {
    if (letter >= 0 && letter < 26) {
      return prefix +
          String.fromCharCode(letter +
              (control
                  ? 1
                  : shift
                      ? 65
                      : 97));
    }
    if (key == LogicalKeyboardKey.space) {
      return prefix + (control ? '\x00' : ' ');
    }
    const plain = '0123456789;-=/,.[]\\\'' '\x60';
    const upper = ')!@#\$%^&*(:_+?<>{}|"~';
    final index = key.keyLabel.length == 1 ? plain.indexOf(key.keyLabel) : -1;
    if (index >= 0) return prefix + (shift ? upper : plain)[index];
  }
  if (!control || alt) return null;
  if (shift) {
    return switch (key) {
      LogicalKeyboardKey.minus => '\x1f',
      LogicalKeyboardKey.digit2 => '\x00',
      LogicalKeyboardKey.digit6 => '\x1e',
      _ => null,
    };
  }
  if (letter >= 0 && letter < 26) return String.fromCharCode(letter + 1);
  return switch (key) {
    LogicalKeyboardKey.space => '\x00',
    LogicalKeyboardKey.digit3 || LogicalKeyboardKey.bracketLeft => '\x1b',
    LogicalKeyboardKey.digit4 || LogicalKeyboardKey.backslash => '\x1c',
    LogicalKeyboardKey.digit5 || LogicalKeyboardKey.bracketRight => '\x1d',
    LogicalKeyboardKey.digit6 => '\x1e',
    LogicalKeyboardKey.digit7 || LogicalKeyboardKey.slash => '\x1f',
    LogicalKeyboardKey.digit8 => '\x7f',
    _ => null,
  };
}
