import 'dart:io';

import 'package:flutter/foundation.dart';

typedef KeyboardSettingsCommand = (String executable, List<String> arguments);

List<KeyboardSettingsCommand> keyboardSettingsCommands({
  TargetPlatform? platform,
  String? desktop,
}) {
  final current = (desktop ?? Platform.environment['XDG_CURRENT_DESKTOP'] ?? '')
      .toLowerCase()
      .split(':');
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.windows => const [
        ('explorer.exe', ['ms-settings:regionlanguage']),
      ],
    TargetPlatform.macOS => const [
        (
          '/usr/bin/open',
          [
            'x-apple.systempreferences:com.apple.Keyboard-Settings.extension',
          ]
        ),
      ],
    TargetPlatform.linux when current.contains('gnome') => const [
        ('gnome-control-center', ['keyboard']),
      ],
    TargetPlatform.linux
        when current.contains('kde') || current.contains('plasma') =>
      const [
        ('kcmshell6', ['kcm_keyboard']),
        ('kcmshell5', ['kcm_keyboard']),
      ],
    TargetPlatform.linux when current.contains('xfce') => const [
        ('xfce4-keyboard-settings', []),
      ],
    _ => const [],
  };
}

Future<bool> openKeyboardSettings(
    List<KeyboardSettingsCommand> commands) async {
  for (final (executable, arguments) in commands) {
    try {
      await Process.start(executable, arguments,
          mode: ProcessStartMode.detached);
      return true;
    } on ProcessException {
      // Continue to an installed version of the same desktop settings panel.
    }
  }
  return false;
}
