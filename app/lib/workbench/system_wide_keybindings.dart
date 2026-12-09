import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'keybindings.dart';

/// Select first-in-file winners before handing them to a desktop backend.
Map<T, ({String label, KeybindingBinding binding})>
    selectSystemWideKeybindings<T>(
  KeybindingSet keybindings,
  T? Function(KeyChord) acceleratorFor,
) {
  final selected = <T, ({String label, KeybindingBinding binding})>{};
  for (final (:chord, :binding) in keybindings.systemWideBindings) {
    final accelerator = acceleratorFor(chord);
    if (accelerator != null) {
      selected.putIfAbsent(accelerator,
          () => (label: keybindings.labelForChord(chord), binding: binding));
    }
  }
  return selected;
}

final _windowsVirtualKeys = {
  for (final entry in kWindowsToLogicalKey.entries.toList().reversed)
    entry.value: entry.key,
};
final _linuxKeysyms = {
  for (final entry in kGtkToLogicalKey.entries.toList().reversed)
    entry.value: entry.key,
  // Prefer the ordinary X11 symbol to ISO and vendor aliases.
  for (final entry in kGtkToLogicalKey.entries.toList().reversed)
    if (entry.key >= 0xff00 && entry.key <= 0xffff) entry.value: entry.key,
};
final _macLogicalKeyCodes = {
  for (final entry in kMacOsToLogicalKey.entries) entry.value: entry.key,
};
final _macPhysicalKeyCodes = {
  for (final entry in kMacOsToPhysicalKey.entries) entry.value: entry.key,
};
final _macAnsiPunctuationCodes = {
  LogicalKeyboardKey.equal: 0x18,
  LogicalKeyboardKey.minus: 0x1b,
  LogicalKeyboardKey.bracketRight: 0x1e,
  LogicalKeyboardKey.bracketLeft: 0x21,
  LogicalKeyboardKey.quote: 0x27,
  LogicalKeyboardKey.semicolon: 0x29,
  LogicalKeyboardKey.backslash: 0x2a,
  LogicalKeyboardKey.comma: 0x2b,
  LogicalKeyboardKey.slash: 0x2c,
  LogicalKeyboardKey.period: 0x2f,
  LogicalKeyboardKey.space: 0x31,
  LogicalKeyboardKey.backquote: 0x32,
};
final _webCodes = {
  for (final entry in kWebToPhysicalKey.entries) entry.value: entry.key,
};
final _modifierKeys = {
  LogicalKeyboardKey.alt,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.altGraph,
  LogicalKeyboardKey.control,
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.meta,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
  LogicalKeyboardKey.shift,
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
};

LogicalKeyboardKey? _shortcutKey(KeyChord chord, KeybindingSet keybindings) {
  final key = switch (chord.key) {
    final LogicalKeyboardKey logical => logical,
    final PhysicalKeyboardKey physical =>
      keybindings.keyboardLayout?.getLogicalKeyForPhysicalKey(physical) ??
          kWebToLogicalKey[_webCodes[physical]],
    _ => null,
  };
  return _modifierKeys.contains(key) ? null : key;
}

int _modifierBits(KeyChord chord) =>
    (chord.alt ? 1 : 0) |
    (chord.control ? 2 : 0) |
    (chord.shift ? 4 : 0) |
    (chord.meta ? 8 : 0);

int? windowsSystemWideAccelerator(KeyChord chord, KeybindingSet keybindings) {
  final virtualKey = _windowsVirtualKeys[_shortcutKey(chord, keybindings)];
  return virtualKey == null ? null : (_modifierBits(chord) << 8) | virtualKey;
}

int? linuxSystemWideAccelerator(KeyChord chord, KeybindingSet keybindings) {
  final key = _shortcutKey(chord, keybindings);
  if (key == null) return null;
  final keysym = switch (key.keyId) {
    >= 0x20 && <= 0xff => key.keyId,
    > 0xff && <= 0x10ffff => 0x01000000 | key.keyId,
    _ => _linuxKeysyms[key],
  };
  return keysym == null ? null : (keysym << 4) | _modifierBits(chord);
}

int? macOSSystemWideAccelerator(KeyChord chord, KeybindingSet keybindings) {
  final key = chord.key;
  final int? code;
  if (key is PhysicalKeyboardKey) {
    code = _macPhysicalKeyCodes[key];
    final logical = kMacOsToLogicalKey[code];
    if (_modifierKeys.contains(logical) ||
        logical == LogicalKeyboardKey.fn ||
        logical == LogicalKeyboardKey.capsLock) {
      return null;
    }
  } else if (key is LogicalKeyboardKey) {
    if (_modifierKeys.contains(key) ||
        key == LogicalKeyboardKey.fn ||
        key == LogicalKeyboardKey.capsLock) {
      return null;
    }
    code = _macLogicalKeyCodes[key] ?? _macPrintableCode(key, keybindings);
  } else {
    return null;
  }
  return code == null ? null : (_modifierBits(chord) << 8) | code;
}

int? _macPrintableCode(LogicalKeyboardKey key, KeybindingSet keybindings) {
  final layout = keybindings.keyboardLayout;
  if (layout != null) {
    for (final entry in kMacOsToPhysicalKey.entries) {
      if (layout.getLogicalKeyForPhysicalKey(entry.value) == key) {
        return entry.key;
      }
    }
    return null;
  }
  final code = switch (key.keyId) {
    >= 0x61 && <= 0x7a => 'Key${key.keyLabel.toUpperCase()}',
    >= 0x30 && <= 0x39 => 'Digit${key.keyLabel}',
    _ => null,
  };
  return _macPhysicalKeyCodes[kWebToPhysicalKey[code]] ??
      _macAnsiPunctuationCodes[key];
}

/// The desktop runner owns the registrations. This client retains the current
/// command mapping and never requests focus when a native shortcut fires.
class DesktopSystemWideKeybindings {
  DesktopSystemWideKeybindings({
    required this.acceleratorFor,
    required this.onInvoke,
    required this.onWarning,
  }) {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static const _channel = MethodChannel('alula/system_wide_keybindings');
  final int? Function(KeyChord, KeybindingSet) acceleratorFor;
  final void Function(KeybindingBinding) onInvoke;
  final void Function(String) onWarning;
  Map<int, ({String label, KeybindingBinding binding})> _selected = {};
  final _warnedConditions = <int>{};
  Set<int> _failed = {};
  Set<int>? _applied;
  Set<int>? _pending;
  int _revision = 0;
  bool _disposed = false;
  bool _channelFailed = false;

  void update(KeybindingSet keybindings, {bool layoutChanged = false}) {
    final next = selectSystemWideKeybindings(
        keybindings, (chord) => acceleratorFor(chord, keybindings));
    _selected = next;
    final ignored = [
      for (final entry in next.entries)
        if (entry.value.binding.when != null &&
            _warnedConditions.add(entry.key))
          entry.value.label,
    ];
    if (ignored.isNotEmpty) {
      onWarning('系统级快捷键忽略 When 条件（${ignored.join('、')}）');
    }
    final desired = next.keys.toSet();
    if (!setEquals(_pending, desired) &&
        (layoutChanged || !setEquals(_applied, desired))) {
      unawaited(_sync(desired, layoutChanged: layoutChanged));
    }
  }

  Future<void> _sync(Set<int> desired, {bool layoutChanged = false}) async {
    final revision = ++_revision;
    // A newer update must be sent even when it returns to an earlier set.
    _applied = null;
    _pending = desired;
    try {
      final failures = await _channel.invokeListMethod<int>(
        layoutChanged ? 'refreshLayout' : 'sync',
        desired.toList(),
      );
      if (_disposed || revision != _revision) return;
      _channelFailed = false;
      final failed = failures?.where(desired.contains).toSet() ?? <int>{};
      if (!setEquals(_failed, failed) && failed.isNotEmpty) {
        final labels = failed.map((key) => _selected[key]!.label).join('、');
        onWarning('无法注册系统级快捷键（$labels），按键可能已被系统或其他应用占用');
      }
      _failed = failed;
      if (failed.isEmpty) _applied = desired;
    } on PlatformException catch (error) {
      if (_disposed ||
          revision != _revision ||
          _channelFailed ||
          desired.isEmpty) {
        return;
      }
      _channelFailed = true;
      onWarning('无法同步系统级快捷键（${error.message ?? error.code}）');
    } on MissingPluginException {
      if (_disposed ||
          revision != _revision ||
          _channelFailed ||
          desired.isEmpty) {
        return;
      }
      _channelFailed = true;
      onWarning('当前窗口无法注册系统级快捷键');
    } finally {
      if (revision == _revision) _pending = null;
    }
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (_disposed) return;
    if (call.method == 'trigger') {
      final binding = _selected[call.arguments]?.binding;
      if (binding != null) onInvoke(binding);
    } else if (call.method == 'invalidated' && call.arguments is String) {
      _applied = null;
      onWarning(call.arguments as String);
    }
  }

  void dispose() {
    _disposed = true;
    _selected = {};
    _channel.setMethodCallHandler(null);
    unawaited(_sync({}));
  }
}
