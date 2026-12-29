import 'dart:async';

import 'package:alula_app/workbench/desktop_window.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart' as native;

/// Keep the widget fixtures' simulated window events and failure responses
/// independent of the host desktop. Device tests live in integration_test and
/// exercise the real engine binding instead.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugSetDesktopWindow(_FixtureWindow());
  await testMain();
}

class _ResizeTarget extends native.Window {
  _ResizeTarget() : super.borrowed(0);

  @override
  String title = '';

  @override
  void startResizing(native.ResizeEdge edge) {
    unawaited(_FixtureWindow._channel.invokeMethod<void>(
      'startResizing',
      {'resizeEdge': edge.name},
    ));
  }
}

class _FixtureWindow extends DesktopWindow {
  static const _channel = MethodChannel('window_manager');

  @override
  late final native.Window resizeTarget = _ResizeTarget();

  @override
  void addListener(WindowListener listener) {
    if (listeners.isEmpty) {
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'onEvent') throw MissingPluginException();
        debugDispatchEvent((call.arguments as Map)['eventName'] as String);
      });
    }
    super.addListener(listener);
  }

  @override
  void removeListener(WindowListener listener) {
    super.removeListener(listener);
    if (listeners.isEmpty) _channel.setMethodCallHandler(null);
  }

  Future<bool> _read(String method) async =>
      await _channel.invokeMethod<bool>(method) ?? false;

  @override
  Future<bool> isAlwaysOnTop() => _read('isAlwaysOnTop');
  @override
  Future<bool> isFocused() => _read('isFocused');
  @override
  Future<bool> isVisible() => _read('isVisible');
  @override
  Future<bool> isFullScreen() => _read('isFullScreen');
  @override
  Future<bool> isMaximized() => _read('isMaximized');
  @override
  Future<bool> isMinimized() => _read('isMinimized');
  @override
  Future<void> setFullScreen(bool value) =>
      _channel.invokeMethod('setFullScreen', {'isFullScreen': value});
  @override
  Future<void> setAlwaysOnTop(bool value) =>
      _channel.invokeMethod('setAlwaysOnTop', {'isAlwaysOnTop': value});
  @override
  Future<void> setPreventClose(bool value) =>
      _channel.invokeMethod('setPreventClose', {'isPreventClose': value});
  @override
  Future<void> setTitle(String value) =>
      _channel.invokeMethod('setTitle', {'title': value});
  @override
  Future<void> close() => _channel.invokeMethod('close');
  @override
  Future<void> destroy() => _channel.invokeMethod('destroy');
  @override
  Future<void> focus() => _channel.invokeMethod('focus');
  @override
  Future<void> startDragging() => _channel.invokeMethod('startDragging');
  @override
  Future<void> minimize() => _channel.invokeMethod('minimize');
  @override
  Future<void> maximize() => _channel.invokeMethod('maximize');
  @override
  Future<void> unmaximize() => _channel.invokeMethod('unmaximize');
  @override
  Future<void> hide() => _channel.invokeMethod('hide');
  @override
  Future<void> show({bool inactive = false}) =>
      _channel.invokeMethod('show', {'inactive': inactive});
  @override
  Future<Offset> getCursorScreenPoint() async {
    final point =
        await _channel.invokeMapMethod<String, num>('getCursorScreenPoint');
    if (point == null) throw MissingPluginException();
    return Offset(point['dx']!.toDouble(), point['dy']!.toDouble());
  }

  @override
  Future<Rect> getBounds() async {
    final bounds = await _channel.invokeMapMethod<String, num>('getBounds');
    if (bounds == null) throw MissingPluginException();
    return Rect.fromLTWH(
      bounds['x']!.toDouble(),
      bounds['y']!.toDouble(),
      bounds['width']!.toDouble(),
      bounds['height']!.toDouble(),
    );
  }
}
