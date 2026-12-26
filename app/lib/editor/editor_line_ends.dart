import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'editor_rendering.dart';
import 'rust_text_input_window.dart';

/// Read-only labels outside the editable span. They have no UTF-16 range
/// and never participate in selection or clipboard operations. A hover
/// wrapper can listen to mouse movement without intercepting editor taps.
typedef LineEndWrapper = Widget Function(int line, Widget label);

class EditorLineEndScope extends InheritedWidget {
  const EditorLineEndScope(
      {super.key,
      required this.window,
      required this.version,
      required this.color,
      required this.label,
      this.wrap,
      required super.child});

  final RustTextInputWindow window;
  final int? version;
  final Color color;
  final String? Function(int line) label;
  final LineEndWrapper? wrap;

  static EditorLineEndScope? of(
      BuildContext context, RustTextInputWindow window) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<EditorLineEndScope>();
    return scope?.version == window.version && identical(scope?.window, window)
        ? scope
        : null;
  }

  @override
  bool updateShouldNotify(EditorLineEndScope oldWidget) =>
      version != oldWidget.version ||
      color != oldWidget.color ||
      window != oldWidget.window ||
      label != oldWidget.label ||
      wrap != oldWidget.wrap;

  EditorLineEnds? layout({
    required TextEditingValue value,
    required List<TextSelection> additional,
    required int firstLine,
    required Set<int> hidden,
    required TextSpan span,
    required double width,
    required EdgeInsets padding,
    required TextStyle style,
    required TextDirection direction,
    required TextScaler scaler,
    required StrutStyle? strut,
    required ScrollController? scroll,
  }) {
    if (window.hasComposition ||
        value.text != window.text ||
        !value.selection.isValid) {
      return null;
    }
    final offsets = <int>{
      value.selection.extentOffset,
      for (final s in additional)
        if (s.isValid) s.extentOffset
    };
    final lines = editorLogicalLines(value.text);
    final labels = <int, String>{};
    for (final offset in offsets) {
      if (offset > value.text.length) continue;
      int lo = 0, hi = lines.length;
      while (lo + 1 < hi) {
        final mid = (lo + hi) ~/ 2;
        if (lines[mid].startUtf16 <= offset) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      // A partial last line has no visible end in this input window.
      if (hidden.contains(lo) ||
          labels.containsKey(lo) ||
          (lo == lines.length - 1 &&
              window.endUtf16 < window.totalUtf16Length)) {
        continue;
      }
      final text = label(firstLine + lo + 1);
      if (text != null && text.isNotEmpty) labels[lo] = text;
    }
    if (labels.isEmpty) return null;
    final metrics = TextPainter(
        text: span,
        textDirection: direction,
        textScaler: scaler,
        textWidthBasis: TextWidthBasis.parent,
        strutStyle: strut)
      ..layout(maxWidth: math.max(1, width - padding.horizontal));
    final labelStyle = style.copyWith(color: color);
    final measure =
        TextPainter(textDirection: direction, textScaler: scaler, maxLines: 1);
    final marks = <EditorLineEnd>[];
    double requiredWidth = 0;
    final height = metrics.preferredLineHeight;
    for (final entry in labels.entries) {
      final end = lines[entry.key].contentEndUtf16;
      final caret = metrics.getOffsetForCaret(
          TextPosition(offset: end), Rect.fromLTWH(0, 0, 1.5, height));
      final left = padding.left + caret.dx + 50;
      measure
        ..text = TextSpan(text: entry.value, style: labelStyle)
        ..layout();
      requiredWidth =
          math.max(requiredWidth, left + measure.width + padding.right + 2);
      marks.add((
        line: firstLine + entry.key + 1,
        text: entry.value,
        left: left,
        top: padding.top + caret.dy,
        height: height
      ));
    }
    measure.dispose();
    metrics.dispose();
    return EditorLineEnds(
        marks: marks,
        wrap: wrap,
        style: labelStyle,
        scroll: scroll,
        requiredWidth: requiredWidth);
  }
}

typedef EditorLineEnd = ({
  int line,
  String text,
  double left,
  double top,
  double height
});

class EditorLineEnds extends StatelessWidget {
  const EditorLineEnds(
      {super.key,
      required this.marks,
      this.wrap,
      required this.style,
      required this.scroll,
      required this.requiredWidth});
  final List<EditorLineEnd> marks;
  final LineEndWrapper? wrap;
  final TextStyle style;
  final ScrollController? scroll;
  final double requiredWidth;

  Widget _label(EditorLineEnd mark) {
    final text = IgnorePointer(
        child: Text(mark.text,
            key: ValueKey('editor-line-end-${mark.line}'),
            style: style,
            maxLines: 1,
            softWrap: false));
    return wrap?.call(mark.line, text) ?? text;
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
      child: LayoutBuilder(
          builder: (context, size) => AnimatedBuilder(
              animation: scroll ?? kAlwaysDismissedAnimation,
              builder: (context, _) {
                final y = editorScrollOffset(scroll);
                return Stack(clipBehavior: Clip.hardEdge, children: [
                  for (final mark in marks)
                    if (mark.top + mark.height > y &&
                        mark.top < y + size.maxHeight)
                      Positioned(
                          left: mark.left,
                          top: mark.top - y,
                          child: _label(mark)),
                ]);
              })));
}
