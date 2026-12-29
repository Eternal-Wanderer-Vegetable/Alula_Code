import 'dart:ffi' show Pointer, Void;
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart' as native;

export 'package:window_manager/window_manager.dart' show TitleBarStyle;

final _engineWindow = DesktopWindow();
DesktopWindow? _testWindow;

DesktopWindow get windowManager => _testWindow ?? _engineWindow;

@visibleForTesting
void debugSetDesktopWindow(DesktopWindow? window) => _testWindow = window;

class WindowOptions {
  const WindowOptions({
    required this.title,
    this.size,
    this.minimumSize,
    this.titleBarStyle,
    this.windowButtonVisibility = true,
  });

  final String title;
  final Size? size;
  final Size? minimumSize;
  final native.TitleBarStyle? titleBarStyle;
  final bool windowButtonVisibility;
}

mixin WindowListener {
  void onWindowEvent(String eventName) {}
  void onWindowClose() {}
  void onWindowFocus() {}
  void onWindowBlur() {}
  void onWindowMaximize() {}
  void onWindowUnmaximize() {}
  void onWindowRestore() {}
  void onWindowMove() {}
  void onWindowMoved() {}
  void onWindowResize() {}
  void onWindowResized() {}
  void onWindowEnterFullScreen() {}
  void onWindowLeaveFullScreen() {}
}

/// Each Flutter engine owns one top-level window. Never use the foreground
/// window to resolve a command, even before the first frame has been shown.
class DesktopWindow {
  static const _host = MethodChannel('alula/window_host');
  native.Window? _window;
  native.Window? get resizeTarget => _window;
  late native.ListenerId _subscription;
  Future<void>? _binding;
  bool _preventClose = false;
  bool _maximized = false;

  native.Window get _target =>
      _window ?? (throw MissingPluginException('No bound desktop window'));

  Future<void> ensureInitialized() =>
      _binding ??= _bind().whenComplete(() => _binding = null);

  Future<void> _bind() async {
    if (_window != null) return;
    final handle = await _host.invokeMethod<int>('getHandle');
    if (handle == null || handle == 0) {
      throw PlatformException(code: 'missing_window_handle');
    }
    final window = native.Window.createWithNativeWindow(
      Pointer<Void>.fromAddress(handle),
    );
    if (window == null) throw PlatformException(code: 'window_bind_failed');
    try {
      _maximized = window.isMaximized;
      _subscription = window.addListener(_onNativeEvent);
      if (_subscription == 0) {
        throw PlatformException(code: 'window_listener_failed');
      }
      _window = window;
    } catch (_) {
      window.dispose();
      rethrow;
    }
  }

  Future<void> waitUntilReadyToShow(
    WindowOptions options,
    Future<void> Function() ready,
  ) async {
    final window = _target;
    if (options.titleBarStyle case final style?) {
      window.titleBarStyle = style;
      window.isWindowControlButtonsVisible = options.windowButtonVisibility;
    }
    if (options.minimumSize case final minimum?) {
      window.minimumSize = minimum.toNative();
    }
    if (options.size case final size?) window.setSize(size.toNative(), false);
    window.title = options.title;
    await ready();
  }

  // Keep a stable snapshot during dispatch. Changes are rare compared with
  // move and resize notifications.
  List<WindowListener> _listeners = const [];
  List<WindowListener> get listeners => _listeners;

  void addListener(WindowListener listener) {
    if (!_listeners.contains(listener)) {
      _listeners = List.unmodifiable([..._listeners, listener]);
    }
  }

  void removeListener(WindowListener listener) {
    _listeners = List.unmodifiable(_listeners.where((l) => l != listener));
  }

  @visibleForTesting
  void debugDispatchEvent(String name) => _emit(name);

  void _emit(String name) {
    for (final listener in _listeners) {
      if (!_listeners.contains(listener)) continue;
      listener.onWindowEvent(name);
      switch (name) {
        case 'close':
          listener.onWindowClose();
        case 'focus':
          listener.onWindowFocus();
        case 'blur':
          listener.onWindowBlur();
        case 'maximize':
          listener.onWindowMaximize();
        case 'unmaximize':
          listener.onWindowUnmaximize();
        case 'restore':
          listener.onWindowRestore();
        case 'move':
          listener.onWindowMove();
        case 'moved':
          listener.onWindowMoved();
        case 'resize':
          listener.onWindowResize();
        case 'resized':
          listener.onWindowResized();
        case 'enter-full-screen':
          listener.onWindowEnterFullScreen();
        case 'leave-full-screen':
          listener.onWindowLeaveFullScreen();
      }
    }
  }

  void _onNativeEvent(native.WindowEvent event) {
    final window = _window;
    if (window == null) return;
    switch (event) {
      case native.WindowCloseRequestedEvent(:final request):
        // Veto before calling the workbench. After async confirmation the
        // workbench disables interception and submits a fresh close request.
        if (_preventClose && request.isCancelable && request.cancel()) {
          _emit('close');
        }
      case native.WindowClosedEvent():
        _window = null;
        _preventClose = false;
        window.removeListener(_subscription);
        window.dispose();
      case native.WindowFocusedEvent():
        _emit('focus');
      case native.WindowBlurredEvent():
        _emit('blur');
      case native.WindowEnteredFullScreenEvent():
        _emit('enter-full-screen');
      case native.WindowExitedFullScreenEvent():
        _emit('leave-full-screen');
      case native.WindowMaximizedEvent():
        _maximized = true;
        _emit('maximize');
      case native.WindowRestoredEvent():
        final wasMaximized = _maximized;
        _maximized = window.isMaximized;
        _emit(wasMaximized && !_maximized ? 'unmaximize' : 'restore');
      case native.WindowMovedEvent():
        _emit('move');
        _emit('moved');
      case native.WindowResizedEvent():
        _emit('resize');
        _emit('resized');
      default:
        break;
    }
  }

  Future<void> setPreventClose(bool value) async {
    if (Platform.isWindows) {
      if (value) {
        _host.setMethodCallHandler((call) async {
          if (call.method != 'closeRequested') throw MissingPluginException();
          if (_preventClose) _emit('close');
        });
      }
      await _host.invokeMethod<void>('setPreventClose', value);
      if (!value) _host.setMethodCallHandler(null);
    }
    _preventClose = value;
  }

  Future<void> close() async {
    if (!_target.close()) throw PlatformException(code: 'window_close_failed');
  }

  /// Only close this engine's host. The other desktop engines share a process.
  Future<void> destroy() async {
    final previous = _preventClose;
    if (previous) await setPreventClose(false);
    try {
      await close();
    } catch (_) {
      if (previous) await setPreventClose(true);
      rethrow;
    }
  }

  Future<void> show({bool inactive = false}) async {
    final window = _target;
    final hidden = !window.isVisible;
    if (window.isMinimized) window.restore();
    if (inactive) {
      window.showInactive();
    } else {
      window.show();
    }
    if (hidden && window.isVisible) _emit('show');
  }

  Future<void> hide() async => _target.hide();
  Future<void> focus() async => _target.focus();
  Future<void> startDragging() async => _target.startDragging();
  Future<void> maximize() async => _target.maximize();
  Future<void> unmaximize() async => _target.unmaximize();
  Future<void> minimize() async => _target.minimize();
  Future<void> restore() async => _target.restore();
  Future<bool> isVisible() async => _target.isVisible;
  Future<bool> isFocused() async => _target.isFocused;
  Future<bool> isMaximized() async => _target.isMaximized;
  Future<bool> isMinimized() async => _target.isMinimized;
  Future<bool> isFullScreen() async => _target.isFullScreen;
  Future<void> setFullScreen(bool value) async => _target.isFullScreen = value;
  Future<bool> isAlwaysOnTop() async => _target.isAlwaysOnTop;
  Future<void> setAlwaysOnTop(bool value) async =>
      _target.isAlwaysOnTop = value;
  Future<String> getTitle() async => _target.title ?? '';
  Future<void> setTitle(String value) async => _target.title = value;
  Future<Rect> getBounds() async => _target.bounds.toRect();
  // Both nativeapi calls use desktop logical coordinates from the primary
  // display's top left, including on macOS with vertically stacked displays.
  Future<Offset> getCursorScreenPoint() async =>
      DisplayManager.instance.getCursorPosition().toOffset();
  Future<void> setBounds(Rect rect) async => _target.bounds = rect.toNative();
  Future<void> setSize(Size size, {bool animate = false}) async =>
      _target.setSize(size.toNative(), animate);

  Future<void> setPosition(Offset offset, {bool animate = false}) async {
    final window = _target;
    if (animate &&
        window.animateBounds((offset & window.size.toSize()).toNative())) {
      return;
    }
    window.position = offset.toNative();
  }
}

/// Use the same host as the caption controls, including on an inactive window.
class DragToResizeArea extends StatelessWidget {
  const DragToResizeArea({
    super.key,
    required this.resizeEdgeSize,
    required this.child,
  });

  final double resizeEdgeSize;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final window = windowManager.resizeTarget;
    if (window == null) return child;
    return native.DragToResizeArea(
      window: window,
      resizeEdgeSize: resizeEdgeSize,
      child: child,
    );
  }
}
