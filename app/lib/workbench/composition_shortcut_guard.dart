import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Lets the focused text input finish composition before dispatching shortcuts.
bool isPlatformTextInputKey(KeyEvent event) {
  if (event.logicalKey == LogicalKeyboardKey.process) return true;
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null || !context.mounted) return false;
  final editable = context.findAncestorStateOfType<EditableTextState>();
  if (editable == null || editable.widget.readOnly) return false;

  final value = editable.widget.controller.value;
  return (value.isComposingRangeValid && !value.composing.isCollapsed) ||
      _isAltGraphInput(event);
}

bool _isAltGraphInput(KeyEvent event) {
  final keyboard = HardwareKeyboard.instance;
  final held = keyboard.logicalKeysPressed;
  if (held.contains(LogicalKeyboardKey.altGraph)) return true;

  // Windows represents AltGr as a left Control press followed by right Alt.
  // A printable character distinguishes text input from an ordinary shortcut.
  final character = event.character;
  return defaultTargetPlatform == TargetPlatform.windows &&
      !keyboard.isMetaPressed &&
      held.contains(LogicalKeyboardKey.controlLeft) &&
      held.contains(LogicalKeyboardKey.altRight) &&
      !held.contains(LogicalKeyboardKey.altLeft) &&
      !held.contains(LogicalKeyboardKey.controlRight) &&
      character != null &&
      character.isNotEmpty &&
      !LogicalKeyboardKey.isControlCharacter(character);
}
