import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:super_native_extensions/raw_keyboard_layout.dart';

export 'package:super_native_extensions/raw_keyboard_layout.dart'
    show KeyboardLayoutManager;

/// Owns the window listener, while the desktop plugin owns the system mapping.
class DesktopKeyboardLayout {
  DesktopKeyboardLayout(this.onChanged, {KeyboardLayoutManager? manager}) {
    if (manager == null) {
      unawaited(_initialize());
    } else {
      _listen(manager);
    }
  }

  final ValueChanged<KeyboardLayout> onChanged;
  KeyboardLayoutManager? _manager;
  bool _disposed = false;

  KeyboardLayout? get currentLayout => _manager?.currentLayout;

  Future<void> _initialize() async {
    try {
      _listen(await KeyboardLayoutManager.instance());
    } on Object catch (error) {
      if (!_disposed) debugPrint('Keyboard layout unavailable: $error');
    }
  }

  void _listen(KeyboardLayoutManager manager) {
    if (_disposed || !manager.supported) return;
    _manager = manager;
    manager.onLayoutChanged.addListener(_layoutChanged);
    _layoutChanged();
  }

  void _layoutChanged() => onChanged(_manager!.currentLayout);

  void dispose() {
    _disposed = true;
    _manager?.onLayoutChanged.removeListener(_layoutChanged);
    _manager = null;
  }
}
