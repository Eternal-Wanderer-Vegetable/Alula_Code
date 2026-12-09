import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FocusNode;

import 'keybindings.dart';

/// The pressed portion of a key sequence in one window.
class ChordSequenceProgress extends ValueNotifier<String?> {
  ChordSequenceProgress() : super(null);

  final _pressed = <KeyChord>[];
  FocusNode? _origin;
  Timer? _deadline;

  bool get isPending => _pressed.isNotEmpty;
  List<KeyChord> get pressedChords => List.unmodifiable(_pressed);
  KeyChord? get singlePressedChord =>
      _pressed.length == 1 ? _pressed.first : null;

  void focusChanged(FocusNode? primaryFocus) {
    if (isPending && !identical(primaryFocus, _origin)) clear();
  }

  ({bool handled, KeybindingBinding? binding}) dispatch(
    KeyChord key,
    KeybindingSet keybindings, {
    required bool Function(String?) matchesWhen,
    required bool Function(KeybindingBinding) allows,
    required FocusNode? primaryFocus,
  }) {
    focusChanged(primaryFocus);
    if (_modifierKeys.contains(key.key)) return (handled: false, binding: null);

    final pressed = [..._pressed, key];
    final result = keybindings.resolveSequence(
      pressed,
      matchesWhen: matchesWhen,
      allows: allows,
    );
    if (result == null || (result.binding.isUnbound && !result.waitsForNext)) {
      if (!isPending) return (handled: false, binding: null);
      final labels = pressed.map(keybindings.labelForChord).join(' ');
      clear();
      if (key.key != LogicalKeyboardKey.escape) {
        value = '按键组合 $labels 未绑定命令';
        _scheduleClear(const Duration(seconds: 10));
      }
      return (handled: true, binding: null);
    }
    if (result.waitsForNext) {
      _origin = primaryFocus;
      _pressed.add(key);
      final labels = pressed.map(keybindings.labelForChord).join(' ');
      value =
          _pressed.length == 1 ? '已按下 $labels，等待第二键…' : '已按下 $labels，等待下一键…';
      _scheduleClear(const Duration(seconds: 5));
      return (handled: true, binding: null);
    }
    clear();
    return (handled: true, binding: result.binding);
  }

  void _scheduleClear(Duration duration) {
    _deadline?.cancel();
    _deadline = Timer(duration, clear);
  }

  void clear() {
    _deadline?.cancel();
    _deadline = null;
    _origin = null;
    _pressed.clear();
    value = null;
  }

  @override
  void dispose() {
    _deadline?.cancel();
    _pressed.clear();
    _origin = null;
    super.dispose();
  }

  static const _modifierKeys = [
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
  ];
}
