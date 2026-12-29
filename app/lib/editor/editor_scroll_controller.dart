import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Per-editor vertical scroll controller with optional temporary end padding.
class EditorScrollController extends ScrollController {
  EditorScrollController({super.initialScrollOffset});

  /// Workbench inputs can scroll the final document line to the top. Keep
  /// this separate from temporary space reserved by an inline peek.
  ({double lineHeight, int lines})? endScroll;

  @override
  EditorScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) =>
      EditorScrollPosition(
        controller: this,
        physics: physics,
        context: context,
        oldPosition: oldPosition,
        initialPixels: initialScrollOffset,
        keepScrollOffset: keepScrollOffset,
        debugLabel: debugLabel,
      );
}

class EditorScrollPosition extends ScrollPositionWithSingleContext {
  EditorScrollPosition({
    this.controller,
    required super.physics,
    required super.context,
    super.oldPosition,
    super.initialPixels,
    super.keepScrollOffset,
    super.debugLabel,
  });

  final EditorScrollController? controller;
  bool get scrollBeyondLastLine => controller?.endScroll != null;

  double? _textMaxScrollExtent;
  double _trailingExtent = 0;

  double get unpaddedMaxScrollExtent => _textMaxScrollExtent ?? maxScrollExtent;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (controller?.endScroll case final end?) {
      final padding = math.max(0.0, viewportDimension - end.lineHeight);
      // RenderEditable clamps the extent to zero when all rows fit. In that
      // case only the rows preceding the last one may scroll off screen.
      maxScrollExtent += maxScrollExtent > 0
          ? padding
          : math.min(padding, (end.lines - 1) * end.lineHeight);
    }
    _textMaxScrollExtent = maxScrollExtent;
    return super.applyContentDimensions(
      minScrollExtent,
      maxScrollExtent + _trailingExtent,
    );
  }

  /// The caller invalidates the editor layout when the reservation changes.
  /// Scrollable updates its drag recognizers during that layout.
  bool reserveTrailingExtent(double extent) {
    if (extent == _trailingExtent) return false;
    _trailingExtent = extent;
    if (_textMaxScrollExtent case final textMax?) {
      final maximum = textMax + extent;
      if (hasPixels && pixels > maximum) jumpTo(maximum);
    }
    return true;
  }
}
