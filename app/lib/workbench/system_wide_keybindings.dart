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
final _webCodes = {
  for (final entry in kWebToPhysicalKey.entries) entry.value: entry.key,
};
final _modifierKeys = {
  LogicalKeyboardKey.alt,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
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

int? windowsSystemWideAccelerator(KeyChord chord, KeybindingSet keybindings) {
  final key = switch (chord.key) {
    final LogicalKeyboardKey logical => logical,
    final PhysicalKeyboardKey physical =>
      keybindings.keyboardLayout?.getLogicalKeyForPhysicalKey(physical) ??
          kWebToLogicalKey[_webCodes[physical]],
    _ => null,
  };
  if (key == null || _modifierKeys.contains(key)) return null;
  final virtualKey = _windowsVirtualKeys[key];
  if (virtualKey == null) return null;
  final modifiers = (chord.alt ? 1 : 0) |
      (chord.control ? 2 : 0) |
      (chord.shift ? 4 : 0) |
      (chord.meta ? 8 : 0);
  return (modifiers << 8) | virtualKey;
}

/// The Windows runner owns the registrations. This client retains the current
/// command mapping and never requests focus when a native shortcut fires.
class WindowsSystemWideKeybindings {
  WindowsSystemWideKeybindings(
      {required this.onInvoke, required this.onWarning}) {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static const _channel = MethodChannel('alula/system_wide_keybindings');
  final void Function(KeybindingBinding) onInvoke;
  final void Function(String) onWarning;
  Map<int, ({String label, KeybindingBinding binding})> _selected = {};
  final _warnedConditions = <int>{};
  Set<int> _failed = {};
  Set<int>? _applied;
  int _revision = 0;
  bool _disposed = false;
  bool _channelFailed = false;

  void update(KeybindingSet keybindings) {
    final next = selectSystemWideKeybindings(keybindings,
        (chord) => windowsSystemWideAccelerator(chord, keybindings));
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
    if (!setEquals(_applied, desired)) unawaited(_sync(desired));
  }

  Future<void> _sync(Set<int> desired) async {
    final revision = ++_revision;
    // A newer update must be sent even when it returns to an earlier set.
    _applied = null;
    try {
      final failures = await _channel.invokeListMethod<int>(
        'sync',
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
      onWarning('当前窗口无法注册 Windows 系统级快捷键');
    }
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (!_disposed && call.method == 'trigger') {
      final binding = _selected[call.arguments]?.binding;
      if (binding != null) onInvoke(binding);
    }
  }

  void dispose() {
    _disposed = true;
    _selected = {};
    _channel.setMethodCallHandler(null);
    unawaited(_sync({}));
  }
}
