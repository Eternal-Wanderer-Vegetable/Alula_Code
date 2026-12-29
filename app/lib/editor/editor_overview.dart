import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import 'editor_rendering.dart';

/// Shares the editor's right inset with the find/replace overlay. The minimap
/// has an eight logical pixel gutter and one scaled device pixel per column.
class EditorOverviewLayout {
  const EditorOverviewLayout(this.minimapWidth, this.scrollbarWidth);

  final double minimapWidth;
  final double scrollbarWidth;
  double get width => minimapWidth + scrollbarWidth;

  factory EditorOverviewLayout.compute({
    required double remainingWidth,
    required double characterWidth,
    required double columnWidth,
    required double scrollbarWidth,
    required int maxColumns,
    required bool minimapEnabled,
  }) {
    // Reserve a few editable columns even in a heavily split workbench.
    final available = math.max(0.0, remainingWidth - 4 * characterWidth - 8);
    final bar = math.min(available, scrollbarWidth);
    if (!minimapEnabled) return EditorOverviewLayout(0, bar);
    final text = ((remainingWidth - bar - 2) * columnWidth /
            (characterWidth + columnWidth))
        .floorToDouble();
    final map = math.min(
      available - bar,
      math.min(8.0 + text, (maxColumns * columnWidth).floorToDouble()),
    );
    return EditorOverviewLayout(map < 8 + columnWidth ? 0 : map, bar);
  }
}

/// Reveal the auto scrollbar on pointer entry or viewport resize as well as
/// scrolling. RawScrollbar keeps ownership of hit testing, paging and drags.
class EditorScrollbar extends StatefulWidget {
  const EditorScrollbar({
    super.key,
    required this.controller,
    required this.viewport,
    required this.thumbColor,
    required this.width,
    required this.alwaysVisible,
    required this.child,
  });

  final ScrollController controller;
  final Size viewport;
  final Color? thumbColor;
  final double width;
  final bool alwaysVisible;
  final Widget child;

  @override
  State<EditorScrollbar> createState() => _EditorScrollbarState();
}

class _EditorScrollbarState extends State<EditorScrollbar> {
  Timer? _hide;
  bool _hovered = false;

  bool _fromEditor(ScrollNotification notice) =>
      notice.metrics.axis == Axis.vertical &&
      widget.controller.positions.any((position) =>
          identical(position.context.notificationContext, notice.context));

  void _reveal() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 500), () {
      setState(() => _hide = null);
    });
  }

  @override
  void didUpdateWidget(EditorScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller || widget.alwaysVisible) {
      _hide?.cancel();
      _hide = null;
    } else if (oldWidget.viewport != widget.viewport) {
      _reveal();
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.alwaysVisible || _hovered || _hide != null;
    final color = widget.thumbColor ?? const Color(0x66646464);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notice) {
          if (!widget.alwaysVisible && !_hovered && _fromEditor(notice)) {
            if (_hide == null) {
              setState(_reveal);
            } else {
              _reveal();
            }
          }
          return false;
        },
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: show ? 1.0 : 0.0),
          duration: Duration(milliseconds: show ? 100 : 800),
          child: widget.child,
          builder: (context, opacity, child) => RawScrollbar(
            controller: widget.controller,
            scrollbarOrientation: ScrollbarOrientation.right,
            thumbColor: color.withValues(alpha: color.a * opacity),
            thickness: widget.width,
            radius: const Radius.circular(3),
            thumbVisibility: show || opacity > 0,
            notificationPredicate: _fromEditor,
            timeToFade: Duration.zero,
            fadeDuration: Duration.zero,
            child: child!,
          ),
        ),
      ),
    );
  }
}

/// The workbench's overview ruler shares the vertical scrollbar track. Map
/// small documents by logical lines, including the empty last line. A bounded
/// slice must not be interpreted as the entire document.
class EditorTrackPainter extends CustomPainter {
  EditorTrackPainter({
    required this.fullText,
    required this.totalUtf16Length,
    required this.documentVersion,
    required this.lineHeight,
    required this.scrollBeyondLastLine,
    required this.decorations,
    required this.caret,
    required this.cursorColor,
    required this.borderColor,
    required this.pixelRatio,
  });

  final String? fullText;
  final int totalUtf16Length;
  final int documentVersion;
  final double lineHeight;
  final bool scrollBeyondLastLine;
  final List<EditorRangeDecoration> decorations;
  final int caret;
  final Color? cursorColor;
  final Color? borderColor;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint();
    if (borderColor case final border?) {
      canvas.drawRect(Rect.fromLTWH(0, 0, 1 / pixelRatio, size.height),
          paint..color = border);
    }
    final text = fullText;
    // Only a complete, bounded input can be mapped by logical lines. Store
    // starts only; decorations and selection offsets are already UTF-16.
    final lines = text == null ? null : [
      0,
      for (final newline in '\n'.allMatches(text)) newline.end,
    ];
    final height = lines == null
        ? size.height
        : math.max(size.height, lines.length * lineHeight +
            (scrollBeyondLastLine ? math.max(0.0, size.height - lineHeight) : 0.0));
    final row = lineHeight * size.height / height;
    double y(int offset, {bool after = false}) {
      if (lines == null) {
        return offset * size.height / math.max(1, totalUtf16Length);
      }
      var low = 0;
      var high = lines.length;
      while (low + 1 < high) {
        final mid = (low + high) ~/ 2;
        if (lines[mid] <= offset) {
          low = mid;
        } else {
          high = mid;
        }
      }
      return (low + (after ? 1 : 0)) * row;
    }

    final lane = size.width / 3;
    for (final mark in decorations) {
      final color = mark.overviewRulerColor;
      if (color == null || mark.documentVersion != documentVersion ||
          mark.startUtf16 >= mark.endUtf16 || mark.endUtf16 > totalUtf16Length) {
        continue;
      }
      final top = y(mark.startUtf16).clamp(0.0, math.max(0.0, size.height - 3)).toDouble();
      final bottom = y(mark.endUtf16 - 1, after: true);
      canvas.drawRect(Rect.fromLTRB(lane, top, lane * 2,
          math.min(size.height, math.max(top + 3, bottom))), paint..color = color);
    }
    if (cursorColor case final cursor?) {
      final h = math.min(size.height, (2 * pixelRatio).floor() / pixelRatio);
      final top = (y(caret) - h / 2).clamp(0.0, size.height - h);
      canvas.drawRect(Rect.fromLTWH(0, top, size.width, h), paint..color = cursor);
    }
  }

  @override
  bool shouldRepaint(EditorTrackPainter old) =>
      fullText != old.fullText ||
      documentVersion != old.documentVersion ||
      totalUtf16Length != old.totalUtf16Length ||
      lineHeight != old.lineHeight ||
      scrollBeyondLastLine != old.scrollBeyondLastLine ||
      !listEquals(decorations, old.decorations) ||
      caret != old.caret ||
      cursorColor != old.cursorColor ||
      borderColor != old.borderColor ||
      pixelRatio != old.pixelRatio;
}
