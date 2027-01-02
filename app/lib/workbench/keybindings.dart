/// 键位注册（docs/09 W3-2）：默认键位表 + 用户 keybindings.json 覆盖。
///
/// 用户文件（`~/.alula/keybindings.json`，数组）：
/// ```json
/// [
///   {"key": "ctrl+alt+f", "command": "view.quickOpen"},
///   {"key": "ctrl+p", "command": "-view.quickOpen"}
/// ]
/// ```
/// Entries may also provide `args` and a context-expression `when` condition.
/// - `command` 以 `-` 开头表示移除该命令的这条默认键位；
/// - 其余为追加；同一键位串后写者胜。
///
/// 本文件不含 widget：解析与合成均为纯函数（可单测）。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:path/path.dart' as p;
import 'package:super_native_extensions/raw_keyboard_layout.dart';

import '../terminal/terminal_keys.dart';
import 'commands.dart';
import 'context_keys.dart';
import 'default_keybindings.g.dart';
import 'jsonc.dart';
import 'settings_jsonc_tree.dart';
import 'user_data_profile.dart';

const exitZenModeCommandId = 'workbench.action.exitZenMode';
const defaultKeybindingsName = 'defaultKeybindings.json';
const defaultKeybindingsUri = 'vscode://defaultsettings/keybindings.json';

/// 解析后的键位：主键 + 修饰键。
class KeyChord {
  const KeyChord({
    required this.key,
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  }) : _eventPhysicalKey = null;

  KeyChord.fromEvent(KeyEvent event, {LogicalKeyboardKey? logicalKey})
      : key = logicalKey ?? event.logicalKey,
        _eventPhysicalKey = event.physicalKey,
        control = HardwareKeyboard.instance.isControlPressed,
        shift = HardwareKeyboard.instance.isShiftPressed,
        alt = HardwareKeyboard.instance.isAltPressed,
        meta = HardwareKeyboard.instance.isMetaPressed;

  final KeyboardKey key;
  final PhysicalKeyboardKey? _eventPhysicalKey;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  SingleActivator toActivator() => switch (key) {
        final PhysicalKeyboardKey physical =>
          _ScanCodeActivator(this, physical),
        final LogicalKeyboardKey logical => SingleActivator(
            logical,
            control: control,
            shift: shift,
            alt: alt,
            meta: meta,
          ),
        _ => throw StateError('Unsupported key: $key'),
      };

  KeyChord? get _physicalChord {
    final physical = _eventPhysicalKey;
    if (physical == null) return null;
    return KeyChord(
      key: physical,
      control: control,
      shift: shift,
      alt: alt,
      meta: meta,
    );
  }

  bool _matches(KeyChord event) =>
      this == event || this == event._physicalChord;

  String get display => _displayFor(null);

  String _displayFor(KeyboardLayout? layout) {
    final label = switch (key) {
      final PhysicalKeyboardKey physical => switch (
            layout?.getLogicalKeyForPhysicalKey(physical)) {
          final LogicalKeyboardKey mapped => _displayKey(mapped),
          null => '[${_scanCodeLabels[physical] ?? physical.usbHidUsage}]',
        },
      final LogicalKeyboardKey logical => _displayKey(logical),
      _ => throw StateError('Unsupported key: $key'),
    };
    return [
      if (control) 'Ctrl',
      if (shift) 'Shift',
      if (alt) 'Alt',
      if (meta) 'Meta',
      label,
    ].join('+');
  }

  @override
  bool operator ==(Object other) =>
      other is KeyChord &&
      other.key == key &&
      other.control == control &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key, control, shift, alt, meta);
}

/// Matches the physical position while keeping Flutter's modifier and repeat
/// behavior for single shortcuts.
class _ScanCodeActivator extends SingleActivator {
  _ScanCodeActivator(KeyChord chord, this.physical)
      : super(
          LogicalKeyboardKey.unidentified,
          control: chord.control,
          shift: chord.shift,
          alt: chord.alt,
          meta: chord.meta,
        );

  final PhysicalKeyboardKey physical;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      event.physicalKey == physical &&
      (event is KeyDownEvent || event is KeyRepeatEvent) &&
      state.isControlPressed == control &&
      state.isShiftPressed == shift &&
      state.isAltPressed == alt &&
      state.isMetaPressed == meta;
}

extension PressedShortcutKey on SingleActivator {
  LogicalKeyboardKey? pressedLogicalKey(HardwareKeyboard keyboard) {
    final activator = this;
    if (activator is _ScanCodeActivator) {
      return keyboard.lookUpLayout(activator.physical);
    }
    return keyboard.logicalKeysPressed.contains(trigger) ? trigger : null;
  }
}

/// A multi-stroke binding such as `Ctrl+K Ctrl+X`.
class KeyChordSequence {
  KeyChordSequence(Iterable<KeyChord> chords)
      : chords = List<KeyChord>.unmodifiable(chords) {
    if (this.chords.length < 2) {
      throw ArgumentError.value(chords, 'chords', 'must contain 2+ strokes');
    }
  }

  final List<KeyChord> chords;

  String get display => chords.map((chord) => chord.display).join(' ');

  @override
  bool operator ==(Object other) =>
      other is KeyChordSequence && listEquals(other.chords, chords);

  @override
  int get hashCode => Object.hashAll(chords);
}

/// A keybinding target with optional command arguments and a context condition.
class KeybindingBinding {
  const KeybindingBinding({
    required this.commandId,
    this.arguments,
    this.when,
    this.systemWide = false,
    int priority = 0,
    int defaultOrder = 0,
  })  : _priority = priority,
        _defaultOrder = defaultOrder;

  final int _priority;
  final int _defaultOrder;
  bool get isUserDefined => _priority > 0;
  final String commandId;
  bool get isUnbound => commandId.isEmpty;
  final Object? arguments;
  final String? when;
  final bool systemWide;

  bool _hasPrecedenceOver(KeybindingBinding other) =>
      _priority == other._priority
          ? _defaultOrder > other._defaultOrder
          : _priority > other._priority;
}

String _displayKey(LogicalKeyboardKey key) {
  final name = key.keyLabel;
  if (name.length == 1) return name.toUpperCase();
  return name;
}

/// 键位名 → LogicalKeyboardKey（覆盖本项目用到的键）。
final Map<String, LogicalKeyboardKey> _keyNames = () {
  final m = <String, LogicalKeyboardKey>{};
  const letters = [
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.keyB,
    LogicalKeyboardKey.keyC,
    LogicalKeyboardKey.keyD,
    LogicalKeyboardKey.keyE,
    LogicalKeyboardKey.keyF,
    LogicalKeyboardKey.keyG,
    LogicalKeyboardKey.keyH,
    LogicalKeyboardKey.keyI,
    LogicalKeyboardKey.keyJ,
    LogicalKeyboardKey.keyK,
    LogicalKeyboardKey.keyL,
    LogicalKeyboardKey.keyM,
    LogicalKeyboardKey.keyN,
    LogicalKeyboardKey.keyO,
    LogicalKeyboardKey.keyP,
    LogicalKeyboardKey.keyQ,
    LogicalKeyboardKey.keyR,
    LogicalKeyboardKey.keyS,
    LogicalKeyboardKey.keyT,
    LogicalKeyboardKey.keyU,
    LogicalKeyboardKey.keyV,
    LogicalKeyboardKey.keyW,
    LogicalKeyboardKey.keyX,
    LogicalKeyboardKey.keyY,
    LogicalKeyboardKey.keyZ,
  ];
  for (var i = 0; i < letters.length; i++) {
    m[String.fromCharCode(97 + i)] = letters[i]; // 'a'..'z'
  }
  const digits = [
    LogicalKeyboardKey.digit0,
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];
  for (var i = 0; i < digits.length; i++) {
    m['$i'] = digits[i];
  }
  const fn = [
    LogicalKeyboardKey.f1,
    LogicalKeyboardKey.f2,
    LogicalKeyboardKey.f3,
    LogicalKeyboardKey.f4,
    LogicalKeyboardKey.f5,
    LogicalKeyboardKey.f6,
    LogicalKeyboardKey.f7,
    LogicalKeyboardKey.f8,
    LogicalKeyboardKey.f9,
    LogicalKeyboardKey.f10,
    LogicalKeyboardKey.f11,
    LogicalKeyboardKey.f12,
  ];
  for (var i = 0; i < fn.length; i++) {
    m['f${i + 1}'] = fn[i];
  }
  m['`'] = LogicalKeyboardKey.backquote;
  m['backquote'] = LogicalKeyboardKey.backquote;
  m['space'] = LogicalKeyboardKey.space;
  m['enter'] = LogicalKeyboardKey.enter;
  m['tab'] = LogicalKeyboardKey.tab;
  m['home'] = LogicalKeyboardKey.home;
  m['pageup'] = LogicalKeyboardKey.pageUp;
  m['pagedown'] = LogicalKeyboardKey.pageDown;
  m['end'] = LogicalKeyboardKey.end;
  m['insert'] = LogicalKeyboardKey.insert;
  m['backspace'] = LogicalKeyboardKey.backspace;
  m['delete'] = LogicalKeyboardKey.delete;
  m['arrowup'] = LogicalKeyboardKey.arrowUp;
  m['arrowdown'] = LogicalKeyboardKey.arrowDown;
  m['up'] = LogicalKeyboardKey.arrowUp;
  m['down'] = LogicalKeyboardKey.arrowDown;
  m['arrowleft'] = LogicalKeyboardKey.arrowLeft;
  m['arrowright'] = LogicalKeyboardKey.arrowRight;
  m['bracketleft'] = LogicalKeyboardKey.bracketLeft;
  m['bracketright'] = LogicalKeyboardKey.bracketRight;
  m['/'] = LogicalKeyboardKey.slash;
  m['backslash'] = LogicalKeyboardKey.backslash;
  m[r'\'] = LogicalKeyboardKey.backslash;
  m['.'] = LogicalKeyboardKey.period;
  m['period'] = LogicalKeyboardKey.period;
  m[','] = LogicalKeyboardKey.comma;
  m['comma'] = LogicalKeyboardKey.comma;
  m[';'] = LogicalKeyboardKey.semicolon;
  m['semicolon'] = LogicalKeyboardKey.semicolon;
  m['-'] = LogicalKeyboardKey.minus;
  m['minus'] = LogicalKeyboardKey.minus;
  m['escape'] = LogicalKeyboardKey.escape;
  return m;
}();

// Flutter's DOM code table is available in release builds and shares names
// with the corresponding Code-OSS scan codes.
final _scanCodeNames = {
  for (final entry in kWebToPhysicalKey.entries)
    entry.key.toLowerCase(): entry.value,
};
final _scanCodeLabels = {
  for (final entry in kWebToPhysicalKey.entries) entry.value: entry.key,
};
final _scanCodeModifier =
    RegExp(r'^(ctrl|control|shift|alt|cmd|meta|win)\s*[+-]\s*');
final _logicalModifier =
    RegExp(r'^(ctrl|control|shift|alt|cmd|meta|win)\s*\+\s*');

/// Parses logical keys and bracketed physical codes such as 'ctrl+[KeyX]'.
KeyChord? parseChord(String spec) {
  var remaining = spec.trim().toLowerCase();
  final modifierPrefix =
      remaining.endsWith(']') ? _scanCodeModifier : _logicalModifier;
  var control = false;
  var shift = false;
  var alt = false;
  var meta = false;
  for (var modifier = modifierPrefix.matchAsPrefix(remaining);
      modifier != null;
      modifier = modifierPrefix.matchAsPrefix(remaining)) {
    remaining = remaining.substring(modifier.end);
    switch (modifier[1]) {
      case 'ctrl':
      case 'control':
        control = true;
      case 'shift':
        shift = true;
      case 'alt':
        alt = true;
      case 'cmd':
      case 'meta':
      case 'win':
        meta = true;
    }
  }
  final key = remaining.startsWith('[') && remaining.endsWith(']')
      ? _scanCodeNames[remaining.substring(1, remaining.length - 1)]
      : _keyNames[remaining];
  if (key == null) return null;
  return KeyChord(
      key: key, control: control, shift: shift, alt: alt, meta: meta);
}

/// Parses a whitespace-separated multi-stroke keybinding.
KeyChordSequence? parseChordSequence(String spec) {
  final parts = spec.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  final chords = parts.map(parseChord).toList(growable: false);
  if (chords.any((chord) => chord == null)) return null;
  return KeyChordSequence(chords.cast<KeyChord>());
}

const problemsClearFilterTextCommandId = 'problems.action.clearFilterText';
const closeMarkersNavigationCommandId = 'closeMarkersNavigation';
const focusPrimarySidebarCommandId = 'workbench.action.focusSideBar';
const focusOpenEditorsViewCommandId =
    'workbench.files.action.focusOpenEditorsView';
const copyFilePathCommandId = 'copyFilePath';
const copyRelativeFilePathCommandId = 'copyRelativeFilePath';
const copyActiveFilePathCommandId =
    'workbench.action.files.copyPathOfActiveFile';
const focusNextPartCommandId = 'workbench.action.focusNextPart';
const focusPreviousPartCommandId = 'workbench.action.focusPreviousPart';
const focusNextSearchResultCommandId = 'search.action.focusNextSearchResult';
const focusPreviousSearchResultCommandId =
    'search.action.focusPreviousSearchResult';
const findInExplorerFolderCommandId = 'filesExplorer.findInFolder';

typedef KeybindingConditionIssue = ({
  int entryNumber,
  String command,
  int? column,
  String message,
});

typedef _KeybindingRemoval = ({List<KeyChord> prefix, String? when});

typedef RecordedKeybindingStroke = ({
  String display,
  String settings,
  String? physical,
});

typedef KeybindingCandidates = ({
  int count,
  bool anyWhenMatches,
  List<({KeybindingBinding binding, bool whenMatches})> rules,
});

/// 键位集合：默认表 + 用户覆盖 → 可直接喂给 CallbackShortcuts 的映射。
class KeybindingSet {
  KeybindingSet._(
    this._chordToCommands,
    this._sequenceToCommand,
    this._platform,
    List<KeybindingConditionIssue> conditionIssues,
  ) : conditionIssues = List.unmodifiable(conditionIssues);

  /// Invalid user conditions, addressed by their position in the JSON array.
  final List<KeybindingConditionIssue> conditionIssues;

  KeyboardLayout? keyboardLayout;
  final TargetPlatform _platform;

  Set<String> get defaultBoundCommands =>
      _defaultBindings(_platform).map((entry) => entry.$2.commandId).toSet();

  Iterable<(List<KeyChord>, List<KeybindingBinding>)> get _bindingGroups sync* {
    for (final entry in _chordToCommands.entries) {
      yield ([entry.key], entry.value);
    }
    for (final entry in _sequenceToCommand.entries) {
      yield (entry.key.chords, entry.value);
    }
  }

  Iterable<({KeybindingBinding binding, String label})> get bindings sync* {
    for (final (chords, rules) in _bindingGroups) {
      final label = chords.map(labelForChord).join(' ');
      for (final binding in rules) {
        if (!binding.isUnbound) yield (binding: binding, label: label);
      }
    }
  }

  /// Only user-defined, single-stroke opt-ins are eligible for native
  /// registration. Unlike local dispatch, duplicate accelerators use file order.
  List<({KeyChord chord, KeybindingBinding binding})> get systemWideBindings {
    final candidates = [
      for (final entry in _chordToCommands.entries)
        for (final binding in entry.value)
          if (binding.systemWide && binding.isUserDefined && !binding.isUnbound)
            (chord: entry.key, binding: binding),
    ];
    candidates
        .sort((a, b) => a.binding._priority.compareTo(b.binding._priority));
    return candidates;
  }

  /// Snapshot matching prefixes for troubleshooting. Dispatch keeps using its
  /// normal resolution path, including the focused control's command policy.
  KeybindingCandidates diagnosticCandidates(
      List<KeyChord> pressed, bool Function(String?) matchesWhen) {
    final rules = <({KeybindingBinding binding, bool whenMatches})>[];
    var count = 0;
    var anyWhenMatches = false;
    for (final (chords, bindings) in _bindingGroups) {
      if (pressed.length > chords.length ||
          !pressed.indexed
              .every((event) => chords[event.$1]._matches(event.$2))) {
        continue;
      }
      for (final binding in bindings) {
        final matches = matchesWhen(binding.when);
        anyWhenMatches = anyWhenMatches || matches;
        count++;
        if (rules.length < 12) {
          rules.add((binding: binding, whenMatches: matches));
        }
      }
    }
    return (count: count, anyWhenMatches: anyWhenMatches, rules: rules);
  }

  String layoutLabelForEvent(KeyChord chord) =>
      labelForChord(chord._physicalChord ?? chord);

  String physicalLabelForEvent(KeyEvent event) =>
      _scanCodeLabels[event.physicalKey] ??
      '0x${event.physicalKey.usbHidUsage.toRadixString(16)}';

  /// Locate the effective rule behind a displayed row, including its original
  /// JSON array position for user bindings. This keeps physical codes distinct
  /// from the labels their keys have in the active layout.
  ({String key, int? userIndex})? editTarget(
      String command, String display, String? when, bool user) {
    List<KeyChord>? strokes;
    KeybindingBinding? selected;
    for (final (chords, rules) in _bindingGroups) {
      final candidates = rules.where((binding) =>
          binding.commandId == command &&
          binding.when == when &&
          binding.isUserDefined == user);
      if (candidates.isEmpty ||
          chords.map(labelForChord).join(' ') != display) {
        continue;
      }
      for (final rule in candidates) {
        if (selected == null || rule._hasPrecedenceOver(selected)) {
          selected = rule;
          strokes = chords;
        }
      }
    }
    if (selected == null) return null;
    return (
      key: strokes!.map(_settingsChord).join(' '),
      userIndex: user ? selected._priority - 1 : null,
    );
  }

  /// The same priority used to choose a dispatch rule, highest first.
  Iterable<({KeybindingBinding binding, String label})>
      get bindingsByPrecedence {
    return bindings.toList()
      ..sort((a, b) => b.binding._hasPrecedenceOver(a.binding)
          ? 1
          : a.binding._hasPrecedenceOver(b.binding)
              ? -1
              : 0);
  }

  static const int _maxChordBindings = 64;

  static const _pathCopyCommands = {
    copyFilePathCommandId,
    copyRelativeFilePathCommandId,
  };

  /// 默认键位表（命令 id → 键位串，逗号分隔可给一条命令多个键位）。
  static const Map<String, String> defaults = {
    'workbench.action.terminal.openNativeConsole': 'ctrl+shift+c',
    'view.search': 'ctrl+shift+f',
    findInExplorerFolderCommandId: 'shift+alt+f',
    focusOpenEditorsViewCommandId: 'ctrl+k e',
    copyFilePathCommandId: 'ctrl+alt+c',
    copyRelativeFilePathCommandId: 'ctrl+shift+alt+c',
    copyActiveFilePathCommandId: 'ctrl+k p',
    focusNextPartCommandId: 'f6',
    focusPreviousPartCommandId: 'shift+f6',
    exitZenModeCommandId: 'escape escape',
    'workbench.actions.view.problems': 'ctrl+shift+m',
    'workbench.action.closeOtherEditors': 'ctrl+alt+t',
    'workbench.action.quickOpenPreviousRecentlyUsedEditorInGroup': 'ctrl+tab',
    'workbench.action.quickOpenLeastRecentlyUsedEditorInGroup':
        'ctrl+shift+tab',
    'notifications.showList': 'ctrl+k ctrl+shift+n',
    'workbench.action.closeUnmodifiedEditors': 'ctrl+k u',
    'workbench.action.closeAllEditors': 'ctrl+k w',
    'workbench.action.closeAllGroups': 'ctrl+k ctrl+w',
    'workbench.action.toggleMaximizeEditorGroup': 'ctrl+k ctrl+m',
    'workbench.action.toggleSplitEditorInGroup': r'ctrl+k ctrl+shift+\',
    focusFirstEditorGroupCommandId: 'ctrl+1',
    focusSecondEditorGroupCommandId: 'ctrl+2',
    focusThirdEditorGroupCommandId: 'ctrl+3',
    focusFourthEditorGroupCommandId: 'ctrl+4',
    focusFifthEditorGroupCommandId: 'ctrl+5',
    focusSixthEditorGroupCommandId: 'ctrl+6',
    focusSeventhEditorGroupCommandId: 'ctrl+7',
    focusEighthEditorGroupCommandId: 'ctrl+8',
    focusLeftEditorGroupCommandId: 'ctrl+k ctrl+arrowleft',
    focusRightEditorGroupCommandId: 'ctrl+k ctrl+arrowright',
    focusAboveEditorGroupCommandId: 'ctrl+k ctrl+arrowup',
    focusBelowEditorGroupCommandId: 'ctrl+k ctrl+arrowdown',
    'workbench.action.moveActiveEditorGroupLeft': 'ctrl+k arrowleft',
    'workbench.action.moveActiveEditorGroupRight': 'ctrl+k arrowright',
    'workbench.action.moveActiveEditorGroupUp': 'ctrl+k arrowup',
    'workbench.action.moveActiveEditorGroupDown': 'ctrl+k arrowdown',
    'workbench.action.toggleEditorSticky': 'ctrl+k ctrl+shift+enter',
    'workbench.files.action.compareWithClipboard': 'ctrl+k c',
    'workbench.files.action.compareWithSaved': 'ctrl+k d',
    'editor.completion': 'ctrl+space',
    'editor.action.marker.nextInFiles': 'f8',
    'editor.action.marker.prevInFiles': 'shift+f8',
    'editor.action.dirtydiff.next': 'alt+f3',
    'editor.action.dirtydiff.previous': 'alt+shift+f3',
    'workbench.action.editor.nextChange': 'alt+f5',
    'workbench.action.editor.previousChange': 'alt+shift+f5',
    'toggleQuickDiffWidgetFocus': 'ctrl+k f2',
    'editor.action.marker.next': 'alt+f8',
    'editor.action.marker.prev': 'alt+shift+f8',
    'editor.action.pasteAs': 'ctrl+shift+v',
    // 撤销/重做/查找的键位同时硬编码在编辑器 FocusNode 拦截器里
    // （要在焦点链第一站抢占原生 UndoHistory），此处供菜单/面板展示。
    'editor.undo': 'ctrl+z',
    'editor.redo': 'ctrl+shift+z,ctrl+y',
    'editor.action.clipboardCutAction': 'ctrl+x',
    'editor.action.clipboardCopyAction': 'ctrl+c',
    'editor.action.clipboardPasteAction': 'ctrl+v',
    'editor.action.selectAll': 'ctrl+a',
    'workbench.view.explorer': 'ctrl+shift+e',
    'workbench.view.scm': 'ctrl+shift+g',
    'editor.find': 'ctrl+f',
    'editor.action.commentLine': 'ctrl+/',
    'editor.action.blockComment': 'alt+shift+a',
    'editor.action.trimTrailingWhitespace': 'ctrl+k ctrl+x',
    'togglePeekWidgetFocus': 'ctrl+k f2',
    'references-view.findReferences': 'shift+alt+f12',
    'goToNextReference': 'f4',
    'goToPreviousReference': 'shift+f4',
    // Workbench search result bindings have higher weight than Peek on F4.
    focusNextSearchResultCommandId: 'f4',
    focusPreviousSearchResultCommandId: 'shift+f4',
    // The built-in References view takes precedence over search and Peek.
    'references-view.next': 'f4',
    'references-view.prev': 'shift+f4',
    'editor.action.revealDefinition': 'f12',
    'editor.showCallHierarchy': 'alt+shift+h',
    'references-view.showCallHierarchy': 'shift+alt+h',
    'editor.action.revealDefinitionAside': 'ctrl+k f12',
    'editor.action.goToReferences': 'shift+f12',
    'workbench.action.navigateBack': 'alt+arrowleft',
    'workbench.action.navigateForward': 'alt+arrowright',
    'editor.replace': 'ctrl+h',
    'editor.addCursorAbove': 'ctrl+alt+arrowup',
    'editor.addCursorBelow': 'ctrl+alt+arrowdown',
    'editor.selectNextOccurrence': 'ctrl+d',
    'editor.action.moveSelectionToNextFindMatch': 'ctrl+k ctrl+d',
    'editor.selectAllOccurrences': 'ctrl+shift+l',
    'editor.action.smartSelect.expand': 'alt+shift+arrowright',
    'editor.action.smartSelect.shrink': 'alt+shift+arrowleft',
    'editor.columnSelectUp': 'ctrl+alt+shift+arrowup',
    'editor.columnSelectDown': 'ctrl+alt+shift+arrowdown',
    'editor.columnSelectLeft': 'ctrl+alt+shift+arrowleft',
    'editor.columnSelectRight': 'ctrl+alt+shift+arrowright',
    'editor.cursorUndo': 'ctrl+u',
    'editor.cursorRedo': 'ctrl+shift+u',
    'editor.cursorHome': 'home',
    'editor.cursorHomeSelect': 'shift+home',
    'editor.cursorEnd': 'end',
    'editor.cursorEndSelect': 'shift+end',
    'editor.cursorTop': 'ctrl+home',
    'editor.cursorTopSelect': 'ctrl+shift+home',
    'editor.cursorBottom': 'ctrl+end',
    'editor.cursorBottomSelect': 'ctrl+shift+end',
    'editor.action.toggleOvertypeInsertMode': 'insert',
    'editor.action.indentLines': 'ctrl+bracketright',
    'editor.action.outdentLines': 'ctrl+bracketleft',
    'editor.action.insertLineBefore': 'ctrl+shift+enter',
    'editor.action.insertLineAfter': 'ctrl+enter',
    'editor.action.deleteLines': 'ctrl+shift+k',
    'editor.action.copyLinesUpAction': 'alt+shift+arrowup',
    'editor.action.copyLinesDownAction': 'alt+shift+arrowdown',
    'editor.action.moveLinesUpAction': 'alt+arrowup',
    'editor.action.moveLinesDownAction': 'alt+arrowdown',
    'deleteWordLeft': 'ctrl+backspace',
    'deleteWordRight': 'ctrl+delete',
    'view.panelCompletions': 'f2',
    'editor.action.rename': 'f2',
    'editor.action.quickFix': 'ctrl+.',
    'editor.action.formatDocument': 'shift+alt+f',
    'editor.action.formatSelection': 'ctrl+k ctrl+f',
    'git.revertSelectedRanges': 'ctrl+k ctrl+r',
    'git.stageSelectedRanges': 'ctrl+k ctrl+alt+s',
    'git.unstageSelectedRanges': 'ctrl+k ctrl+n',
    'editor.action.refactor': 'ctrl+shift+r',
    'editor.action.organizeImports': 'shift+alt+o',
    'view.panelSyntax': 'f3',
    'workbench.action.terminal.toggleTerminal': 'ctrl+`',
    'workbench.action.terminal.new': 'ctrl+shift+`',
    'workbench.action.terminal.newInNewWindow': 'ctrl+shift+alt+`',
  };

  static const notificationPrimaryActionWhen =
      'accessibilityModeEnabled && (notificationFocus || notificationToastsVisible)';

  static const openReferenceToSideWhen =
      'referenceSearchVisible && peekResultFocused';

  /// Default context for commands whose chord is shared with a general action.
  static const Map<String, String> defaultWhen = {
    'workbench.action.terminal.killEditor': 'terminalFocus && terminalEditorFocus',
    'workbench.action.terminal.sizeToContentWidth': 'terminalFocus && terminalIsOpen',
    'workbench.action.terminal.split': 'terminalFocus && terminalProcessSupported',
    'workbench.action.terminal.splitActiveTab': 'terminalTabsFocus && terminalProcessSupported',
    'workbench.action.terminal.focusPreviousPane': 'terminalFocus && terminalSplitPaneActive',
    'workbench.action.terminal.focusNextPane': 'terminalFocus && terminalSplitPaneActive',
    'workbench.action.terminal.focusPrevious': 'terminalFocus && !terminalEditorFocus',
    'workbench.action.terminal.focusNext': 'terminalFocus && !terminalEditorFocus',
    'workbench.action.terminal.focusTabs': 'terminalTabsFocus || terminalFocus',
    'workbench.action.terminal.killActiveTab': 'terminalTabsFocus',
    'workbench.action.terminal.renameActiveTab':
        'terminalTabsFocus && terminalTabsSingularSelection',
    'workbench.action.terminal.openNativeConsole':
        '!terminalFocus && !isSessionsWindow',
    'editor.action.inlineSuggest.commit':
        'inlineSuggestionHasIndentationLessThanTabSize && inlineSuggestionVisible && '
        '!editor.hasSelection && !editorHoverFocused && !editorTabMovesFocus && !suggestWidgetVisible',
    'editor.action.inlineSuggest.acceptNextWord':
        'cursorBeforeGhostText && inlineSuggestionVisible && !accessibilityModeEnabled && !editorReadonly',
    'editor.action.inlineSuggest.showNext': 'inlineSuggestionVisible && !editorReadonly',
    'editor.action.inlineSuggest.showPrevious': 'inlineSuggestionVisible && !editorReadonly',
    'editor.action.inlineSuggest.hide': 'editorTextFocus && inlineSuggestionVisible',
    'editor.action.inlineSuggest.showToolbar': 'editorTextFocus && inlineToolbarAvailable',
    focusNextSearchResultCommandId: 'workspaceSearchHasResults',
    focusPreviousSearchResultCommandId: 'workspaceSearchHasResults',
    findInExplorerFolderCommandId: 'explorerFolderFocused',
    'editor.action.clipboardCutAction': 'activeEditorTextFocus',
    'editor.action.clipboardCopyAction': 'activeEditorTextFocus',
    'editor.action.clipboardPasteAction': 'activeEditorTextFocus',
    'editor.action.selectAll': 'activeEditorTextFocus',
    'editor.action.smartSelect.expand': 'editorTextFocus',
    'editor.action.smartSelect.shrink': 'editorTextFocus',
    exitZenModeCommandId: 'inZenMode',
    copyFilePathCommandId: 'openEditorsFocus',
    copyRelativeFilePathCommandId: 'openEditorsFocus',
    'editor.action.revealDefinition': 'editorTextFocus',
    'editor.action.marker.nextInFiles': 'editorTextFocus',
    'editor.action.marker.prevInFiles': 'editorTextFocus',
    'editor.action.dirtydiff.next': 'quickDiffAvailable && (editorTextFocus || isQuickDiffVisible)',
    'editor.action.dirtydiff.previous': 'quickDiffAvailable && (editorTextFocus || isQuickDiffVisible)',
    'workbench.action.editor.nextChange': 'quickDiffAvailable && editorTextFocus',
    'workbench.action.editor.previousChange': 'quickDiffAvailable && editorTextFocus',
    'toggleQuickDiffWidgetFocus': 'isQuickDiffVisible',
    'closeQuickDiff': 'isQuickDiffVisible',
    'editor.action.marker.next': 'editorTextFocus',
    'editor.action.marker.prev': 'editorTextFocus',
    'references-view.showCallHierarchy':
        'editorHasCallHierarchyProvider && !callHierarchyVisible && '
            '!typeHierarchyVisible && (references-view.preferSidebar || !editorTextFocus)',
    'editor.showCallHierarchy':
        'editorTextFocus && !references-view.preferSidebar && editorHasCallHierarchyProvider && '
            '!callHierarchyVisible && !typeHierarchyVisible',
    'editor.showIncomingCalls':
        'callHierarchyHasRoots && !callHierarchyIncoming',
    'editor.showOutgoingCalls':
        'callHierarchyHasRoots && callHierarchyIncoming',
    'editor.closeCallHierarchy':
        'callHierarchyVisible && !callHierarchyStablePeek',
    'editor.refocusCallHierarchy': 'callHierarchyHasRoots',
    'editor.showTypeHierarchy':
        'editorTextFocus && editorHasTypeHierarchyProvider && '
            '!callHierarchyVisible && !typeHierarchyVisible',
    'editor.showSupertypes':
        'typeHierarchyHasRoots && !typeHierarchySupertypes',
    'editor.showSubtypes': 'typeHierarchyHasRoots && typeHierarchySupertypes',
    'editor.closeTypeHierarchy':
        'typeHierarchyVisible && !typeHierarchyStablePeek',
    'editor.refocusTypeHierarchy': 'typeHierarchyHasRoots',
    'editor.action.revealDefinitionAside': 'editorTextFocus',
    'editor.action.peekDefinition': 'editorTextFocus',
    'editor.action.goToImplementation': 'editorTextFocus',
    'editor.action.peekImplementation': 'editorTextFocus',
    'editor.action.goToReferences': 'editorTextFocus',
    'editor.action.rename':
        'editorHasRenameProvider && editorTextFocus && !editorReadonly',
    'editor.action.formatDocument': 'editorTextFocus && !editorReadonly',
    'git.unstageSelectedRanges': 'gitIndexCompare',
    'git.revertSelectedRanges': '(editorTextFocus || gitWorkingTreeCompare) && editorHasPath && !gitIndexCompare',
    'git.stageSelectedRanges': '(editorTextFocus || gitWorkingTreeCompare) && editorHasPath',
    'editor.action.formatSelection':
        'editorHasDocumentSelectionFormattingProvider && editorTextFocus && !editorReadonly',
    'editor.action.quickFix':
        'editorHasCodeActionsProvider && editorTextFocus && !editorReadonly',
    'editor.action.refactor':
        'editorHasCodeActionsProvider && editorTextFocus && !editorReadonly',
    'editor.action.organizeImports':
        'editorHasCodeActionsProvider && editorTextFocus && !editorReadonly',
    'togglePeekWidgetFocus': 'peekWidgetVisible && editorTextFocus',
    'references-view.findReferences': 'editorHasReferenceProvider',
    'references-view.next':
        'reference-list.hasResult && references-view.canNavigate',
    'references-view.prev':
        'reference-list.hasResult && references-view.canNavigate',
    'goToNextReference': 'referenceSearchVisible && editorTextFocus',
    'goToPreviousReference': 'referenceSearchVisible && editorTextFocus',
    'openReferenceToSide': openReferenceToSideWhen,
    'closeReferenceSearch':
        'referenceSearchVisible && !config.editor.stablePeek && editorTextFocus',
    'notification.acceptPrimaryAction': notificationPrimaryActionWhen,
    'mergeEditor.acceptMerge': 'mergeEditorActive',
    'scm.acceptInput': 'scmRepository',
    'scm.viewPreviousCommit': 'scmRepository && scmInputIsInFirstPosition && !suggestWidgetVisible',
    'scm.viewNextCommit': 'scmRepository && scmInputIsInLastPosition && !suggestWidgetVisible',
    'scm.forceViewPreviousCommit': 'scmRepository',
    'scm.forceViewNextCommit': 'scmRepository',
    'list.find': 'listFocus && listSupportsFind',
    'list.closeFind': 'listFocus && treeFindOpen',
    'problems.action.focusFilter': 'problemsViewFocus',
    'problems.action.focusProblemsFromFilter': 'problemsFilterFocus',
    problemsClearFilterTextCommandId: 'problemsFilterFocus',
    closeMarkersNavigationCommandId:
        'markersNavigationVisible && editorTextFocus',
    'notification.clear': 'notificationFocus',
    'notification.expand': 'notificationRowFocus',
    'notification.collapse': 'notificationRowFocus',
    'notification.toggle': 'notificationRowFocus',
    'notifications.hideList': 'notificationCenterVisible',
    'notifications.hideToasts': 'notificationToastsVisible',
    'notifications.focusNextToast':
        'notificationFocus && notificationToastsVisible',
    'notifications.focusPreviousToast':
        'notificationFocus && notificationToastsVisible',
    'notifications.focusFirstToast':
        'notificationFocus && notificationToastsVisible',
    'notifications.focusLastToast':
        'notificationFocus && notificationToastsVisible',
    'breadcrumbs.focus': 'breadcrumbsVisible',
    'breadcrumbs.focusAndSelect': 'breadcrumbsVisible',
    'breadcrumbs.toggleToOn': 'config.breadcrumbs.enabled == false',
    'breadcrumbs.focusNext':
        'breadcrumbsVisible && breadcrumbsActive && !breadcrumbsPickerOpen',
    'breadcrumbs.focusPrevious':
        'breadcrumbsVisible && breadcrumbsActive && !breadcrumbsPickerOpen',
    'breadcrumbs.focusNextWithPicker':
        'breadcrumbsVisible && breadcrumbsActive && breadcrumbsPickerOpen && breadcrumbsPickerFocused',
    'breadcrumbs.focusPreviousWithPicker':
        'breadcrumbsVisible && breadcrumbsActive && breadcrumbsPickerOpen && breadcrumbsPickerFocused',
    'breadcrumbs.selectFocused': 'breadcrumbsVisible && breadcrumbsActive',
    'breadcrumbs.selectEditor': 'breadcrumbsVisible && breadcrumbsActive',
    'breadcrumbs.revealFocused': 'breadcrumbsVisible && breadcrumbsActive',
  };

  /// Platform-specific defaults with an explicit Merge Editor context.
  static Map<String, String> contextualDefaultsFor(TargetPlatform platform) => {
        'workbench.action.terminal.killEditor':
            pinnedDefaultKeys[_referencePlatform(platform)]![
                'workbench.action.closeActiveEditor']!,
        'workbench.action.terminal.sizeToContentWidth': 'alt+z',
        'workbench.action.terminal.split':
            platform == TargetPlatform.macOS ? r'cmd+\,ctrl+shift+5' : 'ctrl+shift+5',
        'workbench.action.terminal.splitActiveTab':
            platform == TargetPlatform.macOS ? r'cmd+\,ctrl+shift+5' : 'ctrl+shift+5',
        'workbench.action.terminal.focusPreviousPane': platform == TargetPlatform.macOS
            ? 'cmd+alt+arrowleft,cmd+alt+arrowup' : 'alt+arrowleft,alt+arrowup',
        'workbench.action.terminal.focusNextPane': platform == TargetPlatform.macOS
            ? 'cmd+alt+arrowright,cmd+alt+arrowdown' : 'alt+arrowright,alt+arrowdown',
        'workbench.action.terminal.focusPrevious':
            platform == TargetPlatform.macOS ? 'cmd+shift+bracketleft' : 'ctrl+pageup',
        'workbench.action.terminal.focusNext':
            platform == TargetPlatform.macOS ? 'cmd+shift+bracketright' : 'ctrl+pagedown',
        'workbench.action.terminal.focusTabs':
            platform == TargetPlatform.macOS ? r'cmd+shift+\' : r'ctrl+shift+\',
        'workbench.action.terminal.killActiveTab':
            platform == TargetPlatform.macOS ? 'cmd+backspace,delete' : 'delete',
        'workbench.action.terminal.renameActiveTab':
            platform == TargetPlatform.macOS ? 'enter' : 'f2',
        'editor.action.inlineSuggest.commit': 'tab',
        'editor.action.inlineSuggest.acceptNextWord':
            platform == TargetPlatform.macOS ? 'cmd+arrowright' : 'ctrl+arrowright',
        'editor.action.inlineSuggest.showNext': 'alt+bracketright',
        'editor.action.inlineSuggest.showPrevious': 'alt+bracketleft',
        'editor.action.inlineSuggest.hide': 'escape',
        'editor.action.inlineSuggest.showToolbar': 'alt+f10',
        'goToNextReference': 'f12',
        'editor.showIncomingCalls': 'alt+shift+h',
        'editor.showOutgoingCalls': 'alt+shift+h',
        'editor.closeCallHierarchy': 'escape',
        'editor.refocusCallHierarchy': 'shift+enter',
        'editor.showSupertypes': 'alt+shift+h',
        'editor.showSubtypes': 'alt+shift+h',
        'editor.closeTypeHierarchy': 'escape',
        'editor.refocusTypeHierarchy': 'shift+enter',
        'goToPreviousReference': 'shift+f12',
        'editor.action.peekDefinition':
            platform == TargetPlatform.linux ? 'ctrl+shift+f10' : 'alt+f12',
        'editor.action.goToImplementation':
            platform == TargetPlatform.macOS ? 'cmd+f12' : 'ctrl+f12',
        'editor.action.peekImplementation': platform == TargetPlatform.macOS
            ? 'cmd+shift+f12'
            : 'ctrl+shift+f12',
        'mergeEditor.acceptMerge':
            platform == TargetPlatform.macOS ? 'cmd+enter' : 'ctrl+enter',
        'openReferenceToSide': 'ctrl+enter',
        'scm.viewPreviousCommit': 'arrowup',
        'scm.viewNextCommit': 'arrowdown',
        'scm.forceViewPreviousCommit': 'alt+arrowup',
        'scm.forceViewNextCommit': 'alt+arrowdown',
        'scm.acceptInput':
            platform == TargetPlatform.macOS ? 'cmd+enter' : 'ctrl+enter',
        'list.find':
            platform == TargetPlatform.macOS ? 'cmd+alt+f,f3' : 'ctrl+alt+f,f3',
        'list.closeFind': 'escape',
        'problems.action.focusFilter':
            platform == TargetPlatform.macOS ? 'cmd+f' : 'ctrl+f',
        'problems.action.focusProblemsFromFilter':
            platform == TargetPlatform.macOS
                ? 'cmd+arrowdown'
                : 'ctrl+arrowdown',
        'notifications.hideToasts': 'escape',
        // A focused Problems filter takes precedence over an unfocused toast.
        closeMarkersNavigationCommandId: 'escape,shift+escape',
        'closeQuickDiff': 'escape,shift+escape',
        problemsClearFilterTextCommandId: 'escape',
        'notifications.hideList': 'escape',
        'closeReferenceSearch': 'escape,shift+escape',
        'notifications.focusNextToast': 'arrowdown',
        'notifications.focusPreviousToast': 'arrowup',
        'notifications.focusFirstToast': 'pageup,home',
        'notifications.focusLastToast': 'pagedown,end',
        'notification.clear':
            platform == TargetPlatform.macOS ? 'cmd+backspace' : 'delete',
        'notification.acceptPrimaryAction':
            platform == TargetPlatform.macOS ? 'cmd+shift+a' : 'ctrl+shift+a',
        'breadcrumbs.focus':
            platform == TargetPlatform.macOS ? 'cmd+shift+;' : 'ctrl+shift+;',
        'breadcrumbs.focusAndSelect':
            platform == TargetPlatform.macOS ? 'cmd+shift+.' : 'ctrl+shift+.',
        'breadcrumbs.toggleToOn':
            platform == TargetPlatform.macOS ? 'cmd+shift+.' : 'ctrl+shift+.',
        'breadcrumbs.focusNext': platform == TargetPlatform.macOS
            ? 'arrowright,alt+arrowright'
            : 'arrowright,ctrl+arrowright',
        'breadcrumbs.focusPrevious': platform == TargetPlatform.macOS
            ? 'arrowleft,alt+arrowleft'
            : 'arrowleft,ctrl+arrowleft',
        'breadcrumbs.focusNextWithPicker': platform == TargetPlatform.macOS
            ? 'alt+arrowright'
            : 'ctrl+arrowright',
        'breadcrumbs.focusPreviousWithPicker': platform == TargetPlatform.macOS
            ? 'alt+arrowleft'
            : 'ctrl+arrowleft',
        'breadcrumbs.selectFocused': 'enter,arrowdown',
        'breadcrumbs.selectEditor': 'escape',
        'breadcrumbs.revealFocused': platform == TargetPlatform.macOS
            ? 'space,cmd+enter'
            : 'space,ctrl+enter',
        'notification.expand': 'arrowright',
        'notification.collapse': 'arrowleft',
        'notification.toggle': 'space,enter',
      };

  /// Platform defaults from the pinned Code-OSS editor/workbench keybindings.
  /// The word-left/right bindings use Alt on macOS, so history navigation must
  /// move to the platform-specific minus chords there.
  static Map<String, String> defaultsFor(TargetPlatform platform) {
    final result = Map<String, String>.of(defaults);
    if (platform == TargetPlatform.linux) {
      result['editor.action.formatDocument'] = 'ctrl+shift+i';
    }
    switch (platform) {
      case TargetPlatform.macOS:
        result['workbench.action.terminal.openNativeConsole'] = 'cmd+shift+c';
        result[saveAllEditorsCommandId] = 'cmd+alt+s';
        result['editor.action.clipboardCutAction'] = 'cmd+x';
        result['editor.action.clipboardCopyAction'] = 'cmd+c';
        result['editor.action.clipboardPasteAction'] = 'cmd+v';
        result['editor.action.selectAll'] = 'cmd+a';
        result['workbench.view.explorer'] = 'cmd+shift+e';
        result['workbench.view.scm'] = 'ctrl+shift+g';
        result['workbench.action.closeOtherEditors'] = 'cmd+alt+t';
        result['notifications.showList'] = 'cmd+k cmd+shift+n';
        result['workbench.action.closeUnmodifiedEditors'] = 'cmd+k u';
        result['workbench.action.closeAllEditors'] = 'cmd+k w';
        result['workbench.action.closeAllGroups'] = 'cmd+k cmd+w';
        result['workbench.action.toggleMaximizeEditorGroup'] = 'cmd+k cmd+m';
        result['togglePeekWidgetFocus'] = 'cmd+k f2';
        result['toggleQuickDiffWidgetFocus'] = 'cmd+k f2';
        result['editor.action.revealDefinitionAside'] = 'cmd+k f12';
        result['workbench.action.toggleSplitEditorInGroup'] =
            r'cmd+k cmd+shift+\';
        result['workbench.action.moveActiveEditorGroupLeft'] =
            'cmd+k arrowleft';
        result['workbench.action.moveActiveEditorGroupRight'] =
            'cmd+k arrowright';
        result[focusFirstEditorGroupCommandId] = 'cmd+1';
        for (final id in numberedEditorGroupCommands.keys) {
          result[id] = result[id]!.replaceFirst('ctrl+', 'cmd+');
        }
        for (final id in directionalEditorGroupFocusTitles.keys) {
          result[id] = result[id]!.replaceAll('ctrl+', 'cmd+');
        }
        result['workbench.action.moveActiveEditorGroupUp'] = 'cmd+k arrowup';
        result['workbench.action.moveActiveEditorGroupDown'] =
            'cmd+k arrowdown';
        result['workbench.action.toggleEditorSticky'] = 'cmd+k cmd+shift+enter';
        result['workbench.files.action.compareWithClipboard'] = 'cmd+k c';
        result['workbench.files.action.compareWithSaved'] = 'cmd+k d';
        result['editor.action.pasteAs'] = 'cmd+shift+v';
        result['editor.action.quickFix'] = 'cmd+.';
        result['editor.action.formatSelection'] = 'cmd+k cmd+f';
        result['git.revertSelectedRanges'] = 'cmd+k cmd+r';
        result['git.stageSelectedRanges'] = 'cmd+k cmd+alt+s';
        result['git.unstageSelectedRanges'] = 'cmd+k cmd+n';
        result[focusOpenEditorsViewCommandId] = 'cmd+k e';
        result[copyFilePathCommandId] = 'cmd+alt+c';
        result[copyRelativeFilePathCommandId] = 'cmd+shift+alt+c';
        result[copyActiveFilePathCommandId] = 'cmd+k p';
        result['editor.action.commentLine'] = 'cmd+/';
        result['workbench.actions.view.problems'] = 'cmd+shift+m';
        result['editor.action.joinLines'] = 'ctrl+j';
        result['workbench.action.navigateBack'] = 'ctrl+-';
        result['workbench.action.navigateForward'] = 'ctrl+shift+-';
        result['editor.selectNextOccurrence'] = 'cmd+d';
        result['editor.action.moveSelectionToNextFindMatch'] = 'cmd+k cmd+d';
        result['editor.selectAllOccurrences'] = 'cmd+shift+l';
        result['editor.action.smartSelect.expand'] =
            'cmd+ctrl+shift+arrowright,ctrl+shift+arrowright';
        result['editor.action.smartSelect.shrink'] =
            'cmd+ctrl+shift+arrowleft,ctrl+shift+arrowleft';
        result['editor.wordPartLeft'] = 'ctrl+alt+arrowleft';
        result['editor.wordPartLeftSelect'] = 'ctrl+alt+shift+arrowleft';
        result['editor.wordPartRight'] = 'ctrl+alt+arrowright';
        result['editor.wordPartRightSelect'] = 'ctrl+alt+shift+arrowright';
        result['editor.cursorHome'] = 'home,cmd+arrowleft,ctrl+a';
        result['editor.cursorHomeSelect'] =
            'shift+home,shift+cmd+arrowleft,ctrl+shift+a';
        result['editor.cursorEnd'] = 'end,cmd+arrowright,ctrl+e';
        result['editor.cursorEndSelect'] =
            'shift+end,shift+cmd+arrowright,ctrl+shift+e';
        result['editor.cursorTop'] = 'cmd+arrowup';
        result['editor.cursorTopSelect'] = 'shift+cmd+arrowup';
        result['editor.cursorBottom'] = 'cmd+arrowdown';
        result['editor.cursorBottomSelect'] = 'shift+cmd+arrowdown';
        result['editor.action.toggleOvertypeInsertMode'] = 'cmd+alt+o';
        result['editor.action.indentLines'] = 'cmd+bracketright';
        result['editor.action.outdentLines'] = 'cmd+bracketleft';
        result['editor.action.insertLineBefore'] = 'cmd+shift+enter';
        result['editor.action.insertLineAfter'] = 'cmd+enter';
        result['editor.action.deleteLines'] = 'cmd+shift+k';
        result['deleteWordLeft'] = 'alt+backspace';
        result['deleteWordRight'] = 'alt+delete';
        result['deleteAllLeft'] = 'cmd+backspace';
        result['deleteAllRight'] = 'ctrl+k cmd+delete';
        result['editor.action.trimTrailingWhitespace'] = 'cmd+k cmd+x';
        result.remove('editor.columnSelectUp');
        result.remove('editor.columnSelectDown');
        result.remove('editor.columnSelectLeft');
        result.remove('editor.columnSelectRight');
        break;
      case TargetPlatform.linux:
        result['editor.action.blockComment'] = 'ctrl+shift+a';
        result['workbench.action.navigateBack'] = 'ctrl+alt+-';
        result['workbench.action.navigateForward'] = 'ctrl+shift+-';
        result['editor.columnSelectUp'] = 'alt+shift+arrowup';
        result['editor.columnSelectDown'] = 'alt+shift+arrowdown';
        result['editor.columnSelectLeft'] = 'alt+shift+arrowleft';
        result['editor.columnSelectRight'] = 'alt+shift+arrowright';
        result['editor.action.copyLinesUpAction'] = 'ctrl+alt+shift+arrowup';
        result['editor.action.copyLinesDownAction'] =
            'ctrl+alt+shift+arrowdown';
        break;
      case TargetPlatform.windows:
        result[saveAllEditorsCommandId] = 'ctrl+k s';
        result[copyFilePathCommandId] = 'shift+alt+c';
        result[copyRelativeFilePathCommandId] = 'ctrl+k ctrl+shift+c';
        break;
      default:
        break;
    }
    result.addAll(pinnedDefaultKeys[_referencePlatform(platform)]!);
    return result;
  }

  /// 从默认表出发应用用户覆盖（`-command` 移除；同键位串后写者胜）。
  /// [userJson] 为 keybindings.json 的原始文本；损坏或非法条目逐条忽略。
  factory KeybindingSet.load({
    String? userJson,
    TargetPlatform? platform,
  }) {
    final map = <KeyChord, List<KeybindingBinding>>{};
    final sequences = <KeyChordSequence, List<KeybindingBinding>>{};
    final targetPlatform = platform ?? defaultTargetPlatform;
    for (final (order, (key, rule))
        in _defaultBindings(targetPlatform).indexed) {
      final binding = KeybindingBinding(
        commandId: rule.commandId,
        arguments: rule.arguments,
        when: rule.when,
        defaultOrder: order,
      );
      final sequence = parseChordSequence(key);
      if (sequence != null) {
        _appendChordBinding(sequences, sequence, binding);
      } else if (parseChord(key) case final chord?) {
        _appendChordBinding(map, chord, binding);
      }
    }
    final conditionIssues = <KeybindingConditionIssue>[];
    _applyUserJson(map, sequences, userJson, conditionIssues, targetPlatform);
    return KeybindingSet._(map, sequences, targetPlatform, conditionIssues);
  }

  static String _referencePlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.macOS => 'macOS',
        TargetPlatform.linux => 'linux',
        _ => 'windows',
      };

  /// Per-key arguments and shell-specific conditions cannot be expressed
  /// by the command-to-accelerators map used for simpler defaults.
  static Iterable<(String, KeybindingBinding)> terminalDefaultsFor(
    TargetPlatform platform,
  ) sync* {
    final mac = platform == TargetPlatform.macOS;
    const focus = 'terminalFocus';
    const selected = 'terminalFocus && terminalTextSelected';
    const search = 'terminalFocusInAny || terminalFindFocus';
    final modifier = mac ? 'cmd' : 'ctrl';
    yield ('$modifier+shift+o', const KeybindingBinding(
        commandId: terminalDetectedLink, when: focus));
    yield ('$modifier+shift+g', const KeybindingBinding(
        commandId: terminalDetectedLink,
        when: 'accessibleViewIsShown && accessibleViewCurrentProviderId == terminal'));
    yield ('$modifier+g', const KeybindingBinding(
        commandId: terminalRecentDirectory, when: focus));
    yield ('ctrl+alt+r', const KeybindingBinding(
        commandId: terminalRecentCommand,
        when: 'terminalFocus && !accessibilityModeEnabled'));
    yield ('$modifier+r', const KeybindingBinding(
        commandId: terminalRecentCommand,
        when: 'accessibilityModeEnabled && (terminalFocus || '
            'accessibleViewIsShown && accessibleViewCurrentProviderId == terminal)'));
    for (final (key, scroll, select) in [
      ('arrowup', terminalPreviousCommand, terminalSelectPreviousCommand),
      ('arrowdown', terminalNextCommand, terminalSelectNextCommand),
    ]) {
      yield ('$modifier+$key', KeybindingBinding(commandId: scroll,
          when: 'terminalFocus && !accessibilityModeEnabled'));
      yield ('$modifier+shift+$key', KeybindingBinding(commandId: select, when: focus));
    }
    yield (mac ? 'cmd+f' : 'ctrl+f',
        const KeybindingBinding(commandId: terminalFindFocus, when: search));
    for (final key in ['escape','shift+escape']) {
      yield (key, const KeybindingBinding(commandId: terminalFindHide,
          when: 'terminalFocusInAny && terminalFindVisible'));
    }
    for (final (key, id) in [('c', terminalFindCase), ('r', terminalFindRegex), ('w', terminalFindWord)]) {
      yield (mac ? 'cmd+alt+$key' : 'alt+$key',
          KeybindingBinding(commandId: id, when: 'terminalFindVisible'));
    }
    for (final (key, id) in [
      ('f3', terminalFindNext), ('shift+f3', terminalFindPrevious),
      if (mac) ('cmd+g', terminalFindNext),
      if (mac) ('cmd+shift+g', terminalFindPrevious),
    ]) {
      yield (key, KeybindingBinding(commandId: id, when: search));
    }
    yield ('enter', const KeybindingBinding(commandId: terminalFindPrevious,
        when: 'terminalFindInputFocus'));
    yield ('shift+enter', const KeybindingBinding(commandId: terminalFindNext,
        when: 'terminalFindInputFocus'));

    yield ('escape', const KeybindingBinding(
        commandId: terminalClearSelectionCommand,
        when: 'terminalFocusInAny && terminalTextSelected && !terminalFindVisible'));
    if (mac) {
      yield ('cmd+a', const KeybindingBinding(
          commandId: terminalSelectAllCommand, when: 'terminalFocusInAny'));
    }
    yield (mac ? 'ctrl+shift+m' : 'ctrl+m',
        const KeybindingBinding(commandId: terminalTabModeCommand, when: focus));
    yield (mac ? 'cmd+c' : 'ctrl+shift+c',
        const KeybindingBinding(commandId: terminalCopyCommand, when: selected));
    if (platform == TargetPlatform.windows) {
      yield ('ctrl+c',
          const KeybindingBinding(commandId: copyClearCommand, when: selected));
    }
    if (platform == TargetPlatform.linux) {
      yield ('shift+insert',
          const KeybindingBinding(commandId: terminalPrimaryCommand, when: focus));
    }
    for (final key in [
      if (mac) 'cmd+v',
      if (!mac) 'ctrl+shift+v',
      if (platform == TargetPlatform.windows) 'ctrl+v',
    ]) {
      yield (key, const KeybindingBinding(commandId: terminalPasteCommand, when: focus));
    }
    for (final (key, text) in [
      ('alt+arrowup', '\x1b[1;5A'),
      ('alt+arrowdown', '\x1b[1;5B'),
      ('alt+arrowright', mac ? '\x1bf' : '\x1b[1;5C'),
      ('alt+arrowleft', mac ? '\x1bb' : '\x1b[1;5D'),
      ('ctrl+alt+g', '\x07'),
      (mac ? 'alt+backspace' : 'ctrl+backspace', '\x17'),
      (mac ? 'alt+delete' : 'ctrl+delete', '\x1bd'),
      if (mac) ...[
        ('cmd+backspace', '\x15'),
        ('cmd+arrowleft', '\x01'),
        ('cmd+arrowright', '\x05'),
      ],
      ('ctrl+shift+2', '\x00'),
      ('ctrl+shift+6', '\x1e'),
    ]) {
      yield (key, KeybindingBinding(commandId: sendSequenceCommand,
          when: focus, arguments: {'text': text}));
    }
    if (platform == TargetPlatform.windows) {
      yield ('ctrl+backspace', const KeybindingBinding(
        commandId: sendSequenceCommand,
        when: "terminalFocus && terminalShellType == 'cmd'",
        arguments: {'text': '\b'},
      ));
    }
  }

  static Iterable<(String, KeybindingBinding)> _defaultBindings(
    TargetPlatform platform,
  ) sync* {
    final platformDefaults = defaultsFor(platform);
    for (final entry in platformDefaults.entries) {
      final binding = KeybindingBinding(
        commandId: entry.key,
        when: platform == TargetPlatform.windows &&
                _pathCopyCommands.contains(entry.key)
            ? 'openEditorsFocus || activeEditorTextFocus'
            : pinnedDefaultWhen[entry.key] ?? defaultWhen[entry.key],
      );
      for (final key in entry.value.split(',')) {
        yield (key.trim(), binding);
      }
    }

    // Place terminal rules after general editor bindings, before the more
    // specific split-pane navigation rules. User removals apply to all three.
    yield* terminalDefaultsFor(platform);
    for (final entry in contextualDefaultsFor(platform).entries) {
      final binding = KeybindingBinding(
        commandId: entry.key,
        when: defaultWhen[entry.key],
      );
      for (final key in entry.value.split(',')) {
        yield (key.trim(), binding);
      }
    }
    if (platform != TargetPlatform.windows) {
      final prefix = platform == TargetPlatform.macOS ? 'cmd+k' : 'ctrl+k';
      for (final id in _pathCopyCommands) {
        yield (
          '$prefix ${platformDefaults[id]}',
          KeybindingBinding(commandId: id, when: 'activeEditorTextFocus'),
        );
      }
    }
  }

  /// The JSONC view starts with real Alula defaults, then provides a searchable
  /// pinned inventory. Reference rules stay comments so the array can be copied
  /// into the user file without enabling commands from other phases.
  static Future<String> defaultJson({
    TargetPlatform? platform,
    bool Function(String command)? hasCommand,
  }) async {
    final target = platform ?? defaultTargetPlatform;
    final referencePlatform = _referencePlatform(target);
    final source = await rootBundle.loadString(
      'assets/default_keybindings/$referencePlatform.json',
      cache: false,
    );
    final catalog = jsonDecode(source) as Map<String, Object?>;
    final rows = (catalog['bindings'] as List).cast<Map<String, Object?>>();
    final overrides = (catalog['unboundPlatformOverrides'] as List).toSet();

    final out = StringBuffer()
      ..writeln(
          '// Code-OSS $defaultKeybindingsRevision ($referencePlatform, US)')
      ..writeln('// Alula 默认规则')
      ..writeln('[')
      ..writeln(_defaultBindings(target).map((row) {
        final (key, binding) = row;
        return '  ${jsonEncode({
              'key': key,
              'command': binding.commandId,
              if (binding.arguments case final args?) 'args': args,
              if (binding.when case final condition?) 'when': condition,
            })}';
      }).join(',\n'))
      ..writeln(']')
      ..writeln()
      ..writeln('// 固定版贡献（command、key、when、权重和来源）');
    for (final row in rows) {
      final command = row['command'] as String;
      final state = row['dispatched'] == true
          ? '已接入'
          : hasCommand?.call(command) == false
              ? '命令待接入'
              : '参考';
      out.writeln('// [$state] ${jsonEncode(row)}');
    }
    out
      ..writeln()
      ..writeln('// 固定版无默认键位');
    for (final command in (catalog['unbound'] as List).cast<String>()) {
      final suffix = overrides.contains(command) ? '（平台显式覆盖）' : '';
      out.writeln('// - $command$suffix');
    }
    return out.toString();
  }

  static void _appendChordBinding<K>(
    Map<K, List<KeybindingBinding>> bindings,
    K chord,
    KeybindingBinding binding,
  ) {
    final entries = bindings.putIfAbsent(chord, () => <KeybindingBinding>[]);
    entries.add(binding);
    if (entries.length > _maxChordBindings) {
      // Preserve defaults and the latest unconditional user fallback.
      final fallback = entries.lastIndexWhere(
        (entry) => entry.isUserDefined && entry.when == null,
      );
      final oldestUser = entries.indexed
          .firstWhere(
            (entry) => entry.$1 != fallback && entry.$2.isUserDefined,
            orElse: () => (0, entries.first),
          )
          .$1;
      entries.removeAt(oldestUser);
    }
  }

  static void _applyRemovals<K>(
    Map<K, List<KeybindingBinding>> bindings,
    Map<String, List<_KeybindingRemoval>> removals,
    List<KeyChord> Function(K) strokes,
    TargetPlatform platform,
  ) {
    if (removals.isEmpty) return;
    for (final entry in bindings.entries) {
      final chord = strokes(entry.key);
      entry.value.removeWhere((binding) {
        final rules = removals[binding.commandId];
        return rules != null &&
            rules.any((rule) =>
                rule.prefix.length <= chord.length &&
                rule.prefix.indexed
                    .every((stroke) => stroke.$2 == chord[stroke.$1]) &&
                ContextKeyService.isIncludedIn(
                    binding.when, rule.when, platform));
      });
    }
    bindings.removeWhere((_, candidates) => candidates.isEmpty);
  }

  static void _applyUserJson(
    Map<KeyChord, List<KeybindingBinding>> map,
    Map<KeyChordSequence, List<KeybindingBinding>> sequences,
    String? userJson,
    List<KeybindingConditionIssue> conditionIssues,
    TargetPlatform platform,
  ) {
    if (userJson == null) return;
    final decoded = _readUserRules(userJson);
    final removals = <String, List<_KeybindingRemoval>>{};
    final additions = <(Object, KeybindingBinding)>[];
    for (final (index, entry) in decoded.indexed) {
      if (entry is! Map) continue;
      final keySpec = entry['key'];
      final command = entry['command'];
      if (command is! String) continue;
      final remove = command.startsWith('-');
      final sequence = keySpec is String ? parseChordSequence(keySpec) : null;
      final chord =
          sequence == null && keySpec is String ? parseChord(keySpec) : null;
      if (chord == null &&
          sequence == null &&
          !(remove && (keySpec == null || keySpec == ''))) {
        continue;
      }
      final condition = entry['when'];
      final error = switch (condition) {
        null => null,
        String expression => ContextKeyService.validationError(expression),
        _ => const FormatException('Expected a string'),
      };
      if (error != null) {
        conditionIssues.add((
          entryNumber: index + 1,
          command: command,
          column: error.offset == null ? null : error.offset! + 1,
          message: error.message,
        ));
        continue;
      }
      final requestedId = remove ? command.substring(1) : command;
      final commandId = keybindingCommandAliases[requestedId] ?? requestedId;
      final when =
          condition is String && condition.trim().isNotEmpty ? condition : null;
      if (remove) {
        removals.putIfAbsent(commandId, () => []).add((
          prefix: sequence?.chords ?? [if (chord != null) chord],
          when: when,
        ));
      } else {
        additions.add((
          chord ?? sequence!,
          KeybindingBinding(
            commandId: commandId,
            arguments: entry['args'],
            when: when,
            systemWide: entry['systemWide'] == true,
            priority: index + 1,
          ),
        ));
      }
    }
    _applyRemovals(map, removals, (chord) => [chord], platform);
    _applyRemovals(
        sequences, removals, (sequence) => sequence.chords, platform);
    for (final (key, binding) in additions) {
      switch (key) {
        case KeyChord():
          _appendChordBinding(map, key, binding);
        case KeyChordSequence():
          _appendChordBinding(sequences, key, binding);
      }
    }
  }

  static List<Object?> _readUserRules(String source) {
    try {
      final value = decodeJsonc(source);
      return value is List ? value.cast<Object?>() : const [];
    } on FormatException {
      // The fixed reference recovers individual entries even when the closing
      // array bracket or properties in a later entry are missing.
      final root = SettingsJsonTree(source).root;
      if (root == null || root.kind != '[') return const [];
      return [
        for (final item in root.items) _recoverJsoncValue(item, isRule: true),
      ];
    }
  }

  static const _incompleteJsoncValue = Object();

  static Object? _recoverJsoncValue(SettingsJsonNode node,
      {bool isRule = false}) {
    if (node.kind == '{') {
      final object = <String, Object?>{};
      for (final property in node.properties) {
        final key = property.key.scalar;
        if (key is! String) continue;
        final node = property.value;
        final value =
            node == null ? _incompleteJsoncValue : _recoverJsoncValue(node);
        if (!identical(value, _incompleteJsoncValue) ||
            (isRule && key == 'when')) {
          object[key] = value;
        }
      }
      return object;
    }
    if (node.kind == '[') {
      return [
        for (final item in node.items.map(_recoverJsoncValue))
          if (!identical(item, _incompleteJsoncValue)) item,
      ];
    }
    return node.text == 'null' ? null : node.scalar ?? _incompleteJsoncValue;
  }

  final Map<KeyChord, List<KeybindingBinding>> _chordToCommands;
  final Map<KeyChordSequence, List<KeybindingBinding>> _sequenceToCommand;

  static KeybindingBinding? _bindingFor(
    Iterable<KeybindingBinding> bindings, {
    bool Function(String? condition)? matchesWhen,
  }) {
    KeybindingBinding? selected;
    for (final binding in bindings) {
      if (matchesWhen == null || matchesWhen(binding.when)) {
        selected = binding;
      }
    }
    return selected;
  }

  /// 键位 → 命令 id（供无上下文的 CallbackShortcuts 合成）。
  /// Context-bound collisions keep the unconditional binding as fallback.
  Map<SingleActivator, String> resolve() => {
        for (final e in _chordToCommands.entries)
          if ((_bindingFor(e.value,
                      matchesWhen: (condition) => condition == null) ??
                  e.value.last)
              case final binding when !binding.isUnbound)
            e.key.toActivator(): binding.commandId,
      };

  /// Resolve each chord to its last binding matching the active context.
  Map<SingleActivator, KeybindingBinding> resolveBindings({
    bool Function(String? condition)? matchesWhen,
    Set<String> excludeCommands = const {},
  }) {
    final result = <SingleActivator, KeybindingBinding>{};
    for (final e in _chordToCommands.entries) {
      final candidates = excludeCommands.isEmpty
          ? e.value
          : e.value.where(
              (binding) => !excludeCommands.contains(binding.commandId),
            );
      final binding = _bindingFor(candidates, matchesWhen: matchesWhen);
      if (binding != null && !binding.isUnbound) {
        result[e.key.toActivator()] = binding;
      }
    }
    // A physical and a logical rule can match the same event. Visit user
    // rules in file precedence order, before defaults.
    final user = result.entries
        .where((entry) => entry.value._priority > 0)
        .toList()
      ..sort((a, b) => b.value._priority.compareTo(a.value._priority));
    return {
      for (final entry in user) entry.key: entry.value,
      ...result,
    };
  }

  /// 键位 → 命令 id（无上下文时优先保留通用默认键位）。
  String? commandForChord(KeyChord chord) => bindingForChord(chord)?.commandId;

  KeybindingBinding? bindingForChord(
    KeyChord chord, {
    bool Function(String? condition)? matchesWhen,
  }) {
    KeybindingBinding? select(KeyChord? key) {
      final bindings = _chordToCommands[key];
      if (bindings == null || bindings.isEmpty) return null;
      if (matchesWhen != null) {
        return _bindingFor(bindings, matchesWhen: matchesWhen);
      }
      return _bindingFor(bindings,
              matchesWhen: (condition) => condition == null) ??
          bindings.last;
    }

    final logical = select(chord);
    final physical = select(chord._physicalChord);
    return physical != null &&
            (logical == null || physical._priority > logical._priority)
        ? physical
        : logical;
  }

  KeybindingBinding? bindingForSequence(
    Iterable<KeyChord> chords, {
    bool Function(String? condition)? matchesWhen,
  }) =>
      _findSequence(
        KeyChordSequence(chords).chords,
        matchesWhen: matchesWhen,
        exact: true,
      )?.binding;

  bool hasSequencePrefix(
    KeyChord chord, {
    bool Function(String? condition)? matchesWhen,
    bool Function(String commandId)? isCommandEnabled,
  }) =>
      resolveSequence(
        [chord],
        matchesWhen: matchesWhen,
        allows: (binding) => isCommandEnabled?.call(binding.commandId) ?? true,
      ) !=
      null;

  /// Resolves the entire prefix against the current context. A single-stroke
  /// rule with greater precedence owns the first key immediately.
  ({KeybindingBinding binding, bool waitsForNext})? resolveSequence(
    List<KeyChord> pressed, {
    bool Function(String? condition)? matchesWhen,
    bool Function(KeybindingBinding)? allows,
  }) {
    if (pressed.isEmpty) return null;
    final winner = _findSequence(
      pressed,
      matchesWhen: matchesWhen,
      allows: allows,
    );
    if (winner == null) return null;
    if (pressed.length == 1) {
      final single = bindingForChord(pressed.first, matchesWhen: matchesWhen);
      if (single != null && single._hasPrecedenceOver(winner.binding)) {
        return null;
      }
    }
    return (
      binding: winner.binding,
      waitsForNext: pressed.length < winner.sequence.chords.length,
    );
  }

  ({KeyChordSequence sequence, KeybindingBinding binding})? _findSequence(
    List<KeyChord> pressed, {
    bool Function(String? condition)? matchesWhen,
    bool Function(KeybindingBinding)? allows,
    bool exact = false,
  }) {
    ({KeyChordSequence sequence, KeybindingBinding binding})? winner;
    for (final MapEntry(key: sequence, value: rules)
        in _sequenceToCommand.entries) {
      if (sequence.chords.length < pressed.length ||
          exact && sequence.chords.length != pressed.length ||
          !pressed.indexed.every(
            (stroke) => sequence.chords[stroke.$1]._matches(stroke.$2),
          )) {
        continue;
      }
      final candidate = _bindingFor(
        allows == null
            ? rules
            : rules.where((binding) => binding.isUnbound || allows(binding)),
        matchesWhen: matchesWhen,
      );
      if (candidate != null &&
          (winner == null || candidate._hasPrecedenceOver(winner.binding))) {
        winner = (sequence: sequence, binding: candidate);
      }
    }
    return winner;
  }

  String labelForChord(KeyChord chord) => chord._displayFor(keyboardLayout);

  /// Records the base key in the current layout. Keep the scan code available
  /// for inspection and as a fallback for keys without a settings name.
  RecordedKeybindingStroke? recordStroke(KeyEvent event) {
    if (event is! KeyDownEvent ||
        const [
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.controlRight,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.shiftRight,
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.altRight,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.metaRight,
          LogicalKeyboardKey.altGraph,
          LogicalKeyboardKey.process,
        ].contains(event.logicalKey)) {
      return null;
    }
    final physical = _scanCodeLabels[event.physicalKey];
    final logical =
        keyboardLayout?.getLogicalKeyForPhysicalKey(event.physicalKey) ??
            event.logicalKey;
    final name = _settingsKeyName(logical);
    final chord = KeyChord.fromEvent(event, logicalKey: logical);
    if (name == null && physical == null) return null;
    final captured = name == null ? chord._physicalChord! : chord;
    return (
      display: labelForChord(captured),
      settings: _settingsChord(captured),
      physical: physical,
    );
  }

  String? _settingsKeyName(KeyboardKey key) {
    if (key is PhysicalKeyboardKey) {
      final code = _scanCodeLabels[key];
      return code == null ? null : '[$code]';
    }
    return _keyNames.entries
        .where((entry) => entry.value == key)
        .firstOrNull
        ?.key;
  }

  String _settingsChord(KeyChord chord) {
    final meta = switch (_platform) {
      TargetPlatform.windows => 'win',
      TargetPlatform.macOS => 'cmd',
      _ => 'meta',
    };
    return [
      if (chord.control) 'ctrl',
      if (chord.shift) 'shift',
      if (chord.alt) 'alt',
      if (chord.meta) meta,
      _settingsKeyName(chord.key)!,
    ].join('+');
  }

  /// Returns the highest-priority display binding for a command. With a
  /// context, omit keys owned by rules for other commands in that context.
  String? shortcutFor(
    String commandId, {
    bool forNativeMenu = false,
    bool Function(String? condition)? matchesWhen,
  }) {
    final resolvedId = keybindingCommandAliases[commandId] ?? commandId;
    KeyChord? chord;
    KeyChordSequence? sequence;
    var priority = -1;
    for (final entry in _chordToCommands.entries) {
      final candidate = _bindingFor(
        entry.value.where((binding) => binding.commandId == resolvedId),
        matchesWhen: matchesWhen,
      );
      if (candidate == null || candidate._priority <= priority) continue;
      if (matchesWhen != null &&
          !_ownsDisplayChord(entry.key, candidate, matchesWhen)) {
        continue;
      }
      chord = entry.key;
      priority = candidate._priority;
    }
    for (final entry in _sequenceToCommand.entries) {
      final candidate = _bindingFor(
        entry.value.where((binding) => binding.commandId == resolvedId),
        matchesWhen: matchesWhen,
      );
      if (candidate != null &&
          candidate._priority > priority &&
          (matchesWhen == null ||
              _ownsDisplaySequence(entry.key, candidate, matchesWhen))) {
        sequence = entry.key;
        priority = candidate._priority;
      }
    }
    if (sequence != null) {
      if (forNativeMenu) return null;
      return sequence.chords
          .map((stroke) => stroke._displayFor(keyboardLayout))
          .join(' ');
    }
    if (forNativeMenu && chord?.key is PhysicalKeyboardKey) return null;
    return chord?._displayFor(keyboardLayout);
  }

  bool _ownsDisplaySequence(
    KeyChordSequence sequence,
    KeybindingBinding candidate,
    bool Function(String?) matchesWhen,
  ) {
    final pressed = <KeyChord>[];
    for (final stroke in sequence.chords) {
      pressed.add(stroke);
      final result = resolveSequence(pressed, matchesWhen: matchesWhen);
      if (result == null) return false;
      if (!result.waitsForNext) {
        return pressed.length == sequence.chords.length &&
            result.binding.commandId == candidate.commandId;
      }
    }
    return false;
  }

  bool _ownsDisplayChord(
    KeyChord chord,
    KeybindingBinding candidate,
    bool Function(String?) matchesWhen,
  ) {
    final winner = bindingForChord(chord, matchesWhen: matchesWhen);
    if (winner?.commandId != candidate.commandId ||
        resolveSequence([chord], matchesWhen: matchesWhen) != null) {
      return false;
    }
    final layout = keyboardLayout;
    if (layout == null) return true;
    if (chord.key case final PhysicalKeyboardKey key) {
      final logical = layout.getLogicalKeyForPhysicalKey(key);
      if (logical == null) return true;
      final competing = bindingForChord(
        KeyChord(
          key: logical,
          control: chord.control,
          shift: chord.shift,
          alt: chord.alt,
          meta: chord.meta,
        ),
        matchesWhen: matchesWhen,
      );
      return competing == null ||
          competing.commandId == candidate.commandId ||
          winner!._priority > competing._priority;
    }
    return !_chordToCommands.keys.any((other) {
      final physical = other.key;
      if (physical is! PhysicalKeyboardKey ||
          other.control != chord.control ||
          other.shift != chord.shift ||
          other.alt != chord.alt ||
          other.meta != chord.meta ||
          layout.getLogicalKeyForPhysicalKey(physical) != chord.key) {
        return false;
      }
      final competing = bindingForChord(other, matchesWhen: matchesWhen);
      return competing != null &&
          competing.commandId != candidate.commandId &&
          competing._priority > winner!._priority;
    });
  }
}

/// 读取活动用户键位文件的原始文本，支持注入独立路径。
class KeybindingsStore {
  KeybindingsStore({String? path, UserDataProfile? profile})
      : _overridePath = path,
        _profile = profile;

  final String? _overridePath;
  UserDataProfile? _profile;

  void updateProfile(UserDataProfile profile) => _profile = profile;

  UserDataProfile get _defaultProfile =>
      _profile ?? UserDataProfile.currentDefault();

  String get profileDirectory =>
      _overridePath == null ? _defaultProfile.location : p.dirname(_overridePath);

  String get userSettingsPath => _overridePath == null
      ? _defaultProfile.settingsPath
      : p.join(profileDirectory, 'settings.json');

  String resolvePath() => _overridePath ?? _defaultProfile.keybindingsPath;

  // Open, read, and close off the UI isolate so an in-flight reload does not
  // hold the file open while the window is shutting down.
  Future<String?> readText() {
    final path = resolvePath();
    return Isolate.run(() => _loadKeybindingsText(path));
  }

  String? tryLoadText() => _loadKeybindingsText(resolvePath());

  static String? _loadKeybindingsText(String path) {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      return file.readAsStringSync();
    } catch (_) {
      return null;
    }
  }
}
