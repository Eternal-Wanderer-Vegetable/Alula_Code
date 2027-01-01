import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// This controls only the terminal's GPU-resident glyph images. The enclosing
/// window continues to use the compositor chosen by the Flutter engine.
/// A missing adapter, lost texture or stale async result never owns the PTY.
class TerminalRenderer {
  TerminalRenderer({this.probe = _probe, this.rasterize = _rasterize});
  static const channel = MethodChannel('alula/terminal_renderer');
  static const maxImages = 512;
  static const maxBytes = 4 * 1024 * 1024;
  static Future<String?> _probe() => channel.invokeMethod<String>('adapter');
  static ui.Image _rasterize(
      TextPainter glyph, double dpr, int width, int height, double scale) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(dpr)
      ..translate(0, (height / dpr - glyph.height) / 2)
      ..scale(scale, 1);
    glyph.paint(canvas, Offset.zero);
    final picture = recorder.endRecording();
    try {
      // The engine schedules rasterization asynchronously and keeps the
      // image GPU resident when the engine has a graphics context.
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }

  final Future<String?> Function() probe;
  final ui.Image Function(TextPainter, double, int, int, double) rasterize;
  final _images = <(TextPainter, double, int, int), ui.Image>{};
  final _paint = Paint()..filterQuality = FilterQuality.none;
  int _bytes = 0, _epoch = 0;
  bool _disposed = false, _failed = false;
  String _mode = 'off', _reason = 'disabled';
  String? _adapter;
  int _uploads = 0, _hits = 0, _releases = 0;

  bool get accelerated => _adapter != null;
  int get epoch => _epoch;
  Map<String, Object?> get diagnostics => {
        'requested': _mode,
        'path': accelerated ? 'glyph-textures' : 'direct',
        'reason': _reason,
        'adapter': _adapter,
        'count': _images.length,
        'rgbaBytes': _bytes,
        'created': _uploads,
        'reused': _hits,
        'released': _releases,
        'generation': _epoch,
        'disposed': _disposed
      };

  void _release(ui.Image image) {
    _bytes -= image.width * image.height * 4;
    image.dispose();
    _releases++;
  }

  void _reset(String reason) {
    _epoch++;
    _adapter = null;
    _reason = reason;
    for (final image in _images.values) {
      _release(image);
    }
    _images.clear();
  }

  Future<bool> configure(String mode, {bool visible = true}) async {
    if (_disposed) return false;
    _mode = mode;
    _reset(visible ? 'disabled' : 'hidden');
    if (!visible || mode == 'off') return false;
    if (_failed && mode == 'auto') {
      _reason = 'previous-failure';
      return false;
    }
    _reason = 'probing';
    final request = _epoch;
    String? adapter;
    try {
      adapter = await probe().timeout(const Duration(seconds: 2));
    } on Object {
      // Hosts without the channel and engines without an adapter use the
      // standard painter. Never infer hardware support from the OS alone.
      adapter = null;
    }
    if (_disposed || request != _epoch) return false;
    if (adapter == null || adapter.isEmpty) {
      _reason = 'unavailable';
      _failed = true;
      return false;
    }
    _failed = false;
    _adapter = adapter;
    _reason = 'hardware';
    _epoch++;
    return true;
  }

  void contextLost() {
    if (_disposed) return;
    _failed = true;
    _reset('context-lost');
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _reset('disposed');
  }

  bool draw(
      Canvas canvas, TextPainter glyph, double dpr, Size cell, double scale) {
    if (!accelerated) return false;
    final width = (cell.width * dpr).round(),
        height = (cell.height * dpr).round();
    final key = (glyph, dpr, width, height);
    var image = _images.remove(key);
    try {
      if (image == null) {
        final bytes = width * height * 4;
        if (width <= 0 ||
            height <= 0 ||
            width > 4096 ||
            height > 4096 ||
            bytes > maxBytes) {
          return false;
        }
        while (_images.length >= maxImages || _bytes + bytes > maxBytes) {
          _release(_images.remove(_images.keys.first)!);
        }
        image = rasterize(glyph, dpr, width, height, scale);
        _uploads++;
        _bytes += bytes;
      } else {
        _hits++;
      }
      _images[key] = image;
      canvas.save();
      try {
        canvas.scale(1 / dpr);
        canvas.drawImage(image, Offset.zero, _paint);
      } finally {
        canvas.restore();
      }
      return true;
    } on Object {
      contextLost();
      return false;
    }
  }
}
