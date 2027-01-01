import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'terminal_grid_painter.dart';
import 'terminal_view_controller.dart';

/// One short-lived platform client per focus/session. The PTY owns all
/// committed text. Only the current IME transaction can be edited locally.
class TerminalIme with TextInputClient, DeltaTextInputClient {
  TerminalIme(int view, this._active, this._send, this._refresh) {
    if (Platform.isWindows) {
      _guardOwner = _token;
      unawaited(_host.invokeMethod<void>('setTerminalIme', true));
    }
    _connection = TextInput.attach(
        this,
        TextInputConfiguration(
            viewId: view,
            inputType: TextInputType.text,
            enableDeltaModel: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled))
      ..setEditingState(_empty)
      ..show();
  }

  // One platform input connection per engine. A late detach from an old
  // viewport must not disable the Windows guard for a new terminal.
  static const _host = OptionalMethodChannel('alula/window_host');
  static Object? _guardOwner;
  final _token = Object();
  void _releaseGuard() {
    if (_guardOwner != _token) return;
    _guardOwner = null;
    unawaited(_host.invokeMethod<void>('setTerminalIme', false));
  }

  final bool Function() _active;
  final bool Function(String) _send;
  final VoidCallback _refresh;
  late final TextInputConnection _connection;
  static const _empty =
      TextEditingValue(selection: TextSelection.collapsed(offset: 0));
  TextEditingValue _value = _empty;
  int _sent = 0;
  (String, double)? _style;
  bool get attached => _connection.attached;
  bool get composing => _value.composing.isValid;
  @override
  TextEditingValue get currentTextEditingValue => _value;
  @override
  AutofillScope? get currentAutofillScope => null;

  void close() {
    if (attached) _connection.close();
    _releaseGuard();
    _value = _empty;
    _sent = 0;
  }

  @override
  void connectionClosed() {
    _releaseGuard();
    _value = _empty;
    _sent = 0;
    _refresh();
  }

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> deltas) {
    for (final delta in deltas) {
      if (!attached || !_active()) return;
      // Rapid WM_CHARs may be queued before the engine sees our empty
      // editing state. Its oldText then already belongs to the PTY.
      if (!composing) _sent = delta.oldText.length;
      updateEditingValue(delta.apply(TextEditingValue(text: delta.oldText)));
    }
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    if (!attached || !_active()) return;
    final wasComposing = composing;
    final range = value.composing;
    final end = range.isValid ? range.start : value.text.length;
    // Never retain unbounded preedit or replay an earlier committed prefix.
    if (value.text.length > 100000 ||
        end < _sent ||
        (range.isValid &&
            (!value.isComposingRangeValid || range.end != value.text.length)) ||
        (_sent > 0 &&
            wasComposing &&
            !value.text.startsWith(_value.text.substring(0, _sent)))) {
      close();
      _refresh();
      return;
    }
    if (end > _sent && !_send(value.text.substring(_sent, end))) {
      close();
      _refresh();
      return;
    }
    // Windows starts composition with a valid, collapsed range. A commit
    // can also advance its start without ending composition (e.g. Korean).
    if (range.isValid) {
      _sent = end;
      _value = value;
    } else {
      _sent = 0;
      _value = _empty;
      _connection.setEditingState(_empty);
    }
    if (wasComposing || composing) _refresh();
  }

  void position(
      RenderBox box, TerminalMetrics metrics, TerminalPosition cursor) {
    if (!attached || !_active() || !box.hasSize || box.size.isEmpty) return;
    final style = (metrics.fontFamily, metrics.fontSize);
    if (_style != style) {
      _style = style;
      _connection.updateStyle(TextInputStyle(
          fontFamily: style.$1,
          fontSize: style.$2,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.left));
    }
    final rect = _cell(box.size, metrics, cursor);
    _connection
      ..setEditableSizeAndTransform(box.size, box.getTransformTo(null))
      ..setComposingRect(rect)
      ..setCaretRect(rect);
  }

  // Return is sent once by the physical-key handler. In particular, a
  // platform "done" after candidate confirmation must not execute a command.
  @override
  void performAction(TextInputAction action) {}
  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}
  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}
  @override
  void showAutocorrectionPromptRect(int start, int end) {}
}

Rect _cell(Size size, TerminalMetrics metrics, TerminalPosition cursor) {
  final width = math.min(metrics.width, size.width);
  final height = math.min(metrics.height, size.height);
  return Rect.fromLTWH(
      (cursor.x * metrics.width).clamp(0.0, size.width - width),
      (cursor.y * metrics.height).clamp(0.0, size.height - height),
      width,
      height);
}

/// Draw above the grid without mutating its rows, history or selection.
class TerminalPreedit extends CustomPainter {
  TerminalPreedit(this.value, this.metrics, this.cursor);
  final TextEditingValue value;
  final TerminalMetrics metrics;
  final TerminalPosition cursor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || value.composing.isCollapsed) return;
    final cell = _cell(size, metrics, cursor);
    final text = value.composing.textInside(value.text);
    final painter = TextPainter(
        text: TextSpan(
            text: text,
            style: TextStyle(
                fontFamily: metrics.fontFamily,
                fontSize: metrics.fontSize,
                fontFamilyFallback: metrics.font?.style.fontFamilyFallback,
                color: const Color(0xffffffff),
                decoration: TextDecoration.underline)),
        textDirection: TextDirection.ltr,
        maxLines: 1)
      ..layout();
    canvas.save();
    try {
      final index = (value.selection.extentOffset - value.composing.start)
          .clamp(0, text.length);
      final caret =
          painter.getOffsetForCaret(TextPosition(offset: index), Rect.zero).dx;
      final x = cell.left;
      final width = math.min(painter.width + 2, size.width - x);
      final rect = Rect.fromLTWH(x, cell.top, width, cell.height);
      canvas.clipRect(rect);
      canvas.drawRect(rect, Paint()..color = const Color(0xff202020));
      final start = x - math.max(0.0, caret + 2 - width);
      painter.paint(canvas, Offset(start, cell.center.dy - painter.height / 2));
      canvas.drawRect(Rect.fromLTWH(start + caret, rect.top, 1, rect.height),
          Paint()..color = const Color(0xffffffff));
    } finally {
      canvas.restore();
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(TerminalPreedit old) =>
      old.value != value || old.metrics != metrics || old.cursor != cursor;
}
