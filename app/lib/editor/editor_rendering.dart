import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../bridge/alula_core.dart';
import 'editor_quick_diff.dart';

/// Returns one attached editor viewport even while a rebuild is replacing the
/// bounded text window and both old and new ScrollPositions are briefly live.
ScrollPosition? editorPrimaryScrollPosition(ScrollController? controller) {
  if (controller == null) return null;
  final positions = controller.positions;
  return positions.isEmpty ? null : positions.first;
}

/// Reads the selected editor viewport's vertical offset without assuming that
/// a ScrollController is attached to exactly one Scrollable during a frame.
double editorScrollOffset(ScrollController? controller) =>
    editorPrimaryScrollPosition(controller)?.pixels ?? 0.0;

enum EditorWhitespaceMode { none, trailing, all }

@immutable
class EditorDocumentLinePosition {
  const EditorDocumentLinePosition({
    required this.firstLineNumber,
    required this.lineCount,
  });

  final int firstLineNumber;
  final int lineCount;
}

/// Finds the logical line containing a Rust-owned absolute UTF-16 offset.
/// The binary search asks Rust for line starts and never reads document text.
EditorDocumentLinePosition resolveEditorDocumentLinePosition(
  AlulaDoc document,
  int offsetUtf16,
) {
  if (offsetUtf16 < 0) {
    throw RangeError.value(offsetUtf16, 'offsetUtf16', 'must be non-negative');
  }
  final metadata = document.lineOffset(0);
  if (offsetUtf16 > metadata.totalUtf16Length) {
    throw RangeError.value(
      offsetUtf16,
      'offsetUtf16',
      'must not exceed ${metadata.totalUtf16Length}',
    );
  }
  var lower = 0;
  var upper = metadata.lineCount;
  while (lower < upper) {
    final middle = lower + (upper - lower) ~/ 2;
    if (document.lineOffset(middle).offsetUtf16 <= offsetUtf16) {
      lower = middle + 1;
    } else {
      upper = middle;
    }
  }
  return EditorDocumentLinePosition(
    firstLineNumber: (lower - 1).clamp(0, metadata.lineCount - 1).toInt(),
    lineCount: metadata.lineCount,
  );
}

@immutable
class EditorLogicalLine {
  const EditorLogicalLine({
    required this.startUtf16,
    required this.endUtf16,
    required this.contentEndUtf16,
  });

  final int startUtf16;
  final int endUtf16;
  final int contentEndUtf16;
}

/// Splits a bounded editor window into logical lines while retaining UTF-16
/// offsets. CRLF is treated as one line break and a final newline adds an
/// empty final line, matching the text input layout.
List<EditorLogicalLine> editorLogicalLines(String text) {
  final lines = <EditorLogicalLine>[];
  var start = 0;
  for (var offset = 0; offset < text.length; offset++) {
    if (text.codeUnitAt(offset) != 0x0A) continue;
    final contentEnd = offset > start && text.codeUnitAt(offset - 1) == 0x0D
        ? offset - 1
        : offset;
    lines.add(EditorLogicalLine(
      startUtf16: start,
      endUtf16: offset,
      contentEndUtf16: contentEnd,
    ));
    start = offset + 1;
  }
  lines.add(EditorLogicalLine(
    startUtf16: start,
    endUtf16: text.length,
    contentEndUtf16: text.length,
  ));
  return List.unmodifiable(lines);
}

List<int> editorIndentGuideOffsets(
  String text,
  EditorLogicalLine line, {
  int tabSize = 4,
}) {
  if (tabSize < 1) throw ArgumentError.value(tabSize, 'tabSize');
  final offsets = <int>[];
  var column = 0;
  var nextGuideColumn = tabSize;
  for (var offset = line.startUtf16; offset < line.contentEndUtf16; offset++) {
    final codeUnit = text.codeUnitAt(offset);
    if (codeUnit == 0x20) {
      column++;
    } else if (codeUnit == 0x09) {
      column += tabSize - column % tabSize;
    } else {
      break;
    }
    while (column >= nextGuideColumn) {
      offsets.add(offset + 1);
      nextGuideColumn += tabSize;
    }
  }
  return List.unmodifiable(offsets);
}

List<int> editorWhitespaceOffsets(
  String text,
  EditorLogicalLine line,
  EditorWhitespaceMode mode,
) {
  if (mode == EditorWhitespaceMode.none) return const [];
  var trailingStart = line.contentEndUtf16;
  while (trailingStart > line.startUtf16) {
    final codeUnit = text.codeUnitAt(trailingStart - 1);
    if (codeUnit != 0x20 && codeUnit != 0x09) break;
    trailingStart--;
  }
  final offsets = <int>[];
  for (var offset = line.startUtf16; offset < line.contentEndUtf16; offset++) {
    final codeUnit = text.codeUnitAt(offset);
    if (codeUnit != 0x20 && codeUnit != 0x09) continue;
    if (mode == EditorWhitespaceMode.all || offset >= trailingStart) {
      offsets.add(offset);
    }
  }
  return List.unmodifiable(offsets);
}

@immutable
class EditorRangeDecoration {
  const EditorRangeDecoration({
    required this.documentVersion,
    required this.startUtf16,
    required this.endUtf16,
    this.backgroundColor,
    this.borderColor,
    this.underlineColor,
    this.wholeLine = false,
    this.afterText,
    this.afterTextColor,
    this.overviewRulerColor,
    this.borderWidth = 1,
    this.borderRadius = 0,
    this.underlineWidth = 1,
  })  : assert(startUtf16 >= 0),
        assert(documentVersion >= 0),
        assert(endUtf16 >= startUtf16),
        assert(borderWidth > 0),
        assert(borderRadius >= 0),
        assert(underlineWidth > 0);

  final int documentVersion;

  /// Absolute, half-open UTF-16 range in the Rust-owned document.
  final int startUtf16;
  final int endUtf16;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? underlineColor;

  /// Extend the background and border across the editor, including soft wraps.
  final bool wholeLine;

  /// Paint-only suffix at the range end. It never enters the editable span.
  final String? afterText;
  final Color? afterTextColor;
  final Color? overviewRulerColor;
  final double borderWidth;
  final double borderRadius;
  final double underlineWidth;
}

@immutable
class EditorResolvedRangeDecoration {
  const EditorResolvedRangeDecoration({
    required this.decoration,
    required this.range,
  });

  final EditorRangeDecoration decoration;
  final TextSelection range;
}

/// Clips document-absolute decorations to the current bounded input window.
List<EditorResolvedRangeDecoration> resolveEditorRangeDecorations({
  required List<EditorRangeDecoration> decorations,
  required int windowVersion,
  required int windowStartUtf16,
  required int windowLengthUtf16,
}) {
  if (windowStartUtf16 < 0) {
    throw RangeError.value(windowStartUtf16, 'windowStartUtf16');
  }
  if (windowLengthUtf16 < 0) {
    throw RangeError.value(windowLengthUtf16, 'windowLengthUtf16');
  }
  final windowEnd = windowStartUtf16 + windowLengthUtf16;
  final visible = <EditorResolvedRangeDecoration>[];
  for (final decoration in decorations) {
    if (decoration.documentVersion != windowVersion) continue;
    final start = decoration.startUtf16 > windowStartUtf16
        ? decoration.startUtf16
        : windowStartUtf16;
    final end =
        decoration.endUtf16 < windowEnd ? decoration.endUtf16 : windowEnd;
    if (start >= end) continue;
    visible.add(
      EditorResolvedRangeDecoration(
        decoration: decoration,
        range: TextSelection(
          baseOffset: start - windowStartUtf16,
          extentOffset: end - windowStartUtf16,
        ),
      ),
    );
  }
  return List.unmodifiable(visible);
}

typedef EditorCurrentLineStyle = ({
  String mode,
  bool onlyWhenFocused,
  Color? number,
  Color? background,
  Color? inactiveBackground,
  Color? border,
  double borderWidth,
});

/// The selections are local to the bounded input, just like the text painters.
/// Gutter and content share the same row calculation, including wrapped rows.
class EditorCurrentLine {
  const EditorCurrentLine({
    required this.style,
    required this.focused,
    required this.selection,
    required this.additional,
    required this.wordWrap,
    required this.terminalGapHeight,
  });

  final EditorCurrentLineStyle style;
  final bool focused;
  final TextSelection selection;
  final List<TextSelection> additional;
  final bool wordWrap;
  final double terminalGapHeight;

  bool get hasContent =>
      (style.mode == 'line' || style.mode == 'all') &&
      selection.isCollapsed &&
      additional.every((item) => item.isCollapsed);

  void paint(Canvas canvas, Size size, TextPainter painter, String text,
      double originY, {required bool gutter}) {
    if (style.onlyWhenFocused && !focused) return;
    if (gutter
        ? style.mode != 'gutter' && style.mode != 'all'
        : !hasContent) {
      return;
    }
    final fill = focused ? style.background : style.inactiveBackground;
    final height = painter.preferredLineHeight;
    final prototype = Rect.fromLTWH(0, 0, 1, height);
    double y(TextPosition position) =>
        originY + painter.getOffsetForCaret(position, prototype).dy +
        (position.offset == text.length && text.endsWith('\n')
            ? terminalGapHeight
            : 0);
    final rows = <double>{};
    final filled = <double>{};
    for (final item in [selection, ...additional]) {
      if (!item.isValid || item.extentOffset > text.length) continue;
      final top = y(item.extent);
      if (!rows.add(top)) continue;
      if (fill != null) {
        var first = top;
        var last = top;
        if (wordWrap) {
          final offset = item.extentOffset;
          final start = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
          final end = text.indexOf('\n', offset);
          first = y(TextPosition(offset: start));
          last = y(TextPosition(offset: end < 0 ? text.length : end));
        }
        if (filled.add(first)) {
          canvas.drawRect(Rect.fromLTRB(0, first, size.width, last + height),
              Paint()..color = fill);
        }
      }
    }
    if (style.border case final color?) {
      final border = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = style.borderWidth
        ..isAntiAlias = false;
      // In 'all' mode the content supplies the shared vertical edge.
      final width = size.width + (gutter && hasContent ? style.borderWidth : 0);
      for (final top in rows) {
        final rect = Rect.fromLTWH(0, top, width, height)
            .deflate(style.borderWidth / 2);
        if (!rect.isEmpty) canvas.drawRect(rect, border);
      }
    }
  }
}

class EditorRangeDecorationPainter extends CustomPainter {
  EditorRangeDecorationPainter({
    required this.text,
    required this.windowVersion,
    required this.windowStartUtf16,
    required this.decorations,
    required this.style,
    required this.textDirection,
    required this.textScaler,
    required this.padding,
    required this.scrollController,
    required this.paintBackgrounds,
    this.textSpan,
    this.strutStyle,
    this.fillBackgroundLines = false,
    this.currentLine,
  }) : super(repaint: scrollController);

  final String text;
  final int windowVersion;
  final int windowStartUtf16;
  final List<EditorRangeDecoration> decorations;
  final TextStyle style;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final EdgeInsets padding;
  final ScrollController? scrollController;
  final bool paintBackgrounds;
  final bool fillBackgroundLines;
  final EditorCurrentLine? currentLine;
  final TextSpan? textSpan;
  final StrutStyle? strutStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final ranges = resolveEditorRangeDecorations(
      decorations: decorations,
      windowVersion: windowVersion,
      windowStartUtf16: windowStartUtf16,
      windowLengthUtf16: text.length,
    );
    if (ranges.isEmpty && currentLine == null) return;
    final painter = TextPainter(
      text: textSpan ?? TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      textWidthBasis: TextWidthBasis.parent,
      strutStyle: strutStyle,
    )..layout(
        maxWidth: (size.width - padding.horizontal)
            .clamp(1, double.infinity)
            .toDouble(),
      );
    final scrollY = editorScrollOffset(scrollController);
    final origin = Offset(padding.left, padding.top - scrollY);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    currentLine?.paint(canvas, size, painter, text, origin.dy, gutter: false);
    for (final resolved in ranges) {
      final decoration = resolved.decoration;
      if (paintBackgrounds && decoration.backgroundColor == null) continue;
      if (!paintBackgrounds &&
          decoration.borderColor == null &&
          decoration.underlineColor == null &&
          decoration.afterText == null) {
        continue;
      }
      final suffix = decoration.afterText;
      final showSuffix = !paintBackgrounds &&
          suffix != null &&
          suffix.isNotEmpty &&
          decoration.endUtf16 <= windowStartUtf16 + text.length;
      if (decoration.wholeLine || showSuffix) {
        // A half-open range may include the final CRLF. Neither the border
        // nor the suffix belongs on the following line in that case.
        final start = resolved.range.start;
        var end = resolved.range.end;
        if (end > start && text.codeUnitAt(end - 1) == 10) end--;
        if (end > start && text.codeUnitAt(end - 1) == 13) end--;
        final height = painter.preferredLineHeight;
        final prototype = Rect.fromLTWH(0, 0, 1, height);
        final last = painter.getOffsetForCaret(
              TextPosition(offset: end, affinity: TextAffinity.upstream),
              prototype,
            ) +
            origin;
        if (decoration.wholeLine) {
          final first = painter.getOffsetForCaret(
            TextPosition(offset: start),
            prototype,
          );
          final rect = Rect.fromLTRB(
            0, origin.dy + first.dy, size.width, last.dy + height,
          );
          // Draw once per range, even if the glyph boxes split into bidi runs.
          if (paintBackgrounds) {
            canvas.drawRect(rect, Paint()..color = decoration.backgroundColor!);
            continue;
          }
          if (decoration.borderColor case final color?) {
            final border = rect.deflate(decoration.borderWidth / 2);
            if (!border.isEmpty) {
              canvas.drawRRect(
                RRect.fromRectAndRadius(
                  border,
                  Radius.circular(decoration.borderRadius),
                ),
                Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = decoration.borderWidth
                  ..color = color,
              );
            }
          }
        }
        if (showSuffix &&
            last.dy + height > 0 &&
            last.dy < size.height &&
            last.dx < size.width) {
          final label = TextPainter(
            text: TextSpan(
              text: suffix,
              style: style.copyWith(color: decoration.afterTextColor),
            ),
            textDirection: textDirection,
            textScaler: textScaler,
            maxLines: 1,
            ellipsis: '…',
          )..layout(maxWidth: size.width - last.dx);
          label.paint(canvas, last);
          label.dispose();
        }
        if (decoration.underlineColor == null &&
            (decoration.wholeLine || decoration.borderColor == null)) {
          continue;
        }
      }
      final boxes = painter.getBoxesForSelection(resolved.range);
      final backgroundColor = decoration.backgroundColor;
      if (paintBackgrounds &&
          fillBackgroundLines &&
          backgroundColor != null &&
          boxes.isNotEmpty) {
        canvas.drawRect(
          Rect.fromLTRB(
            0,
            boxes.first.top + origin.dy,
            size.width,
            boxes.last.bottom + origin.dy,
          ),
          Paint()..color = backgroundColor,
        );
        continue;
      }
      for (final box in boxes) {
        final rect = box.toRect().shift(origin);
        if (paintBackgrounds) {
          final color = decoration.backgroundColor;
          if (color == null) continue;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect,
              Radius.circular(decoration.borderRadius),
            ),
            Paint()..color = color,
          );
          continue;
        }
        final borderColor = decoration.borderColor;
        if (borderColor != null && !decoration.wholeLine) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect,
              Radius.circular(decoration.borderRadius),
            ),
            Paint()
              ..color = borderColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = decoration.borderWidth,
          );
        }
        final underlineColor = decoration.underlineColor;
        if (underlineColor != null) {
          final y = rect.bottom - decoration.underlineWidth / 2;
          canvas.drawLine(
            Offset(rect.left, y),
            Offset(rect.right, y),
            Paint()
              ..color = underlineColor
              ..strokeWidth = decoration.underlineWidth,
          );
        }
      }
    }
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant EditorRangeDecorationPainter oldDelegate) =>
      oldDelegate.currentLine != currentLine ||
      oldDelegate.text != text ||
      oldDelegate.windowVersion != windowVersion ||
      oldDelegate.windowStartUtf16 != windowStartUtf16 ||
      oldDelegate.decorations != decorations ||
      oldDelegate.style != style ||
      oldDelegate.textSpan != textSpan ||
      oldDelegate.strutStyle != strutStyle ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.padding != padding ||
      oldDelegate.scrollController != scrollController ||
      oldDelegate.paintBackgrounds != paintBackgrounds ||
      oldDelegate.fillBackgroundLines != fillBackgroundLines;
}

/// A fixed viewport lane for document-wide markers. Use absolute offsets so
/// the marks remain visible even outside the bounded text input window.
class EditorOverviewRulerPainter extends CustomPainter {
  EditorOverviewRulerPainter({
    required this.decorations,
    required this.documentVersion,
    required this.totalUtf16Length,
  });

  final List<EditorRangeDecoration> decorations;
  final int documentVersion;
  final int totalUtf16Length;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || totalUtf16Length <= 0) return;
    final scale = size.height / totalUtf16Length;
    final minHeight = size.height.clamp(0.0, 3.0).toDouble();
    final paint = Paint();
    for (final decoration in decorations) {
      final color = decoration.overviewRulerColor;
      if (color == null ||
          decoration.documentVersion != documentVersion ||
          decoration.endUtf16 > totalUtf16Length ||
          decoration.startUtf16 == decoration.endUtf16) {
        continue;
      }
      final top = (decoration.startUtf16 * scale)
          .clamp(0.0, size.height - minHeight)
          .toDouble();
      final bottom = (decoration.endUtf16 * scale)
          .clamp(top + minHeight, size.height)
          .toDouble();
      canvas.drawRect(
        Rect.fromLTRB(0, top, size.width, bottom),
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant EditorOverviewRulerPainter oldDelegate) =>
      oldDelegate.decorations != decorations ||
      oldDelegate.documentVersion != documentVersion ||
      oldDelegate.totalUtf16Length != totalUtf16Length;
}

double editorGutterWidth({
  required int lineCount,
  required TextStyle style,
  required TextScaler textScaler,
  required TextDirection textDirection,
}) {
  final numberPainter = TextPainter(
    text: TextSpan(text: '$lineCount', style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout();
  final width = numberPainter.width + 16;
  numberPainter.dispose();
  return width.clamp(30, 112).toDouble();
}

/// Measures the bounded input window as one unwrapped line block.
///
/// TextField still owns multiline editing; this width is applied by the outer
/// horizontal viewport instead of setting maxLines to one (which would filter
/// line breaks from EditableText input).
double editorUnwrappedTextWidth({
  required String text,
  TextSpan? textSpan,
  required TextStyle style,
  required TextScaler textScaler,
  required TextDirection textDirection,
  EdgeInsets padding = EdgeInsets.zero,
}) {
  final painter = TextPainter(
    text: textSpan ?? TextSpan(text: text, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout();
  // Keep room for EditableText's caret, selection handles, and decoration
  // insets so the final grapheme does not wrap at the measured edge.
  final width = painter.width + padding.horizontal + 24;
  painter.dispose();
  return width;
}

class EditorGutterPainter extends CustomPainter {
  EditorGutterPainter({
    this.quickDiff,
    required this.text,
    required this.firstLineNumber,
    required this.style,
    required this.textDirection,
    required this.textScaler,
    required this.padding,
    required this.textWidth,
    required this.scrollController,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.dividerColor,
    this.textSpan,
    this.strutStyle,
    this.hiddenLineIndices = const {},
    this.foldableLineIndices = const {},
    this.collapsedLineIndices = const {},
    this.showLineNumbers = true,
    this.terminalGapHeight = 0,
    this.currentLine,
  }) : super(repaint: scrollController);

  final String text;
  final int firstLineNumber;
  final TextStyle style;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final EdgeInsets padding;
  final double textWidth;
  final ScrollController? scrollController;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color dividerColor;
  final TextSpan? textSpan;
  final StrutStyle? strutStyle;
  final Set<int> hiddenLineIndices;
  final Set<int> foldableLineIndices;
  final Set<int> collapsedLineIndices;
  final EditorQuickDiff? quickDiff;
  final bool showLineNumbers;
  final double terminalGapHeight;
  final EditorCurrentLine? currentLine;

  @override
  void paint(Canvas canvas, Size size) {
    // CustomPaint can share the canvas with surrounding workbench regions.
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(backgroundColor, BlendMode.src);
    final textPainter = TextPainter(
      text: textSpan ?? TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      textWidthBasis: TextWidthBasis.parent,
      strutStyle: strutStyle,
    )..layout(
        maxWidth: (textWidth - padding.horizontal)
            .clamp(1, double.infinity)
            .toDouble(),
      );
    final scrollY = editorScrollOffset(scrollController);
    final lineHeight = textPainter.preferredLineHeight;
    final numberStyle = style.copyWith(color: foregroundColor);
    final activeOffset = currentLine?.selection.extentOffset ?? -1;
    currentLine?.paint(canvas, size, textPainter, text, padding.top - scrollY,
        gutter: true);
    final lines = editorLogicalLines(text);
    // Code-OSS leaves 10 px for decorations and 16 px for folding. Keep the
    // text origin fixed and let long numbers use part of that gap, leaving
    // room for our fold glyph on the left and quick diff on the right.
    final numberPainter = TextPainter(
      text: TextSpan(
        text: '${firstLineNumber + lines.length}',
        style: numberStyle,
      ),
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    final numberLeft = foldableLineIndices.isEmpty ? 2.0 : 12.0;
    final numberRight = (numberLeft + numberPainter.width)
        .clamp(size.width - 26, size.width - 8)
        .toDouble();
    final availableWidth = numberRight - numberLeft;
    final numberScale = numberPainter.width > availableWidth
        ? availableWidth / numberPainter.width
        : 1.0;
    for (var index = 0; index < lines.length; index++) {
      if (hiddenLineIndices.contains(index)) continue;
      final line = lines[index];
      final caret = textPainter.getOffsetForCaret(
        TextPosition(offset: line.startUtf16),
        Rect.fromLTWH(0, 0, 1.5, lineHeight),
      );
      // The empty row after the last newline has no glyphs to move.
      final gap = line.startUtf16 == text.length ? terminalGapHeight : 0;
      final lineTop = padding.top + caret.dy - scrollY + gap;
      final marker = quickDiff?.lines[firstLineNumber + index + 1];
      if (marker != null && lineTop <= size.height) {
        final end = textPainter.getOffsetForCaret(
          TextPosition(offset: line.contentEndUtf16),
          Rect.fromLTWH(0, 0, 1.5, lineHeight),
        );
        final bottom = lineTop + (end.dy - caret.dy) + lineHeight;
        if (bottom >= 0) {
          paintQuickDiff(canvas, marker, quickDiff!.style, size.width, lineTop, bottom);
        }
      }
      if (showLineNumbers &&
          availableWidth > 0 &&
          lineTop + lineHeight >= 0 &&
          lineTop <= size.height) {
        numberPainter.text = TextSpan(
          text: '${firstLineNumber + index + 1}',
          style: activeOffset >= line.startUtf16 && activeOffset <= line.endUtf16
              ? numberStyle.copyWith(color: currentLine?.style.number)
              : numberStyle,
        );
        numberPainter.layout();
        final numberTop = lineTop + (lineHeight - numberPainter.height) / 2;
        if (numberScale < 1) {
          // Keep the same digit width across rows even in a narrow gutter.
          canvas.save();
          canvas.translate(numberRight, numberTop);
          canvas.scale(numberScale, 1);
          numberPainter.paint(canvas, Offset(-numberPainter.width, 0));
          canvas.restore();
        } else {
          numberPainter.paint(
            canvas,
            Offset(numberRight - numberPainter.width, numberTop),
          );
        }
      }
      if (foldableLineIndices.contains(index) &&
          lineTop + lineHeight >= 0 &&
          lineTop <= size.height) {
        final centerY = lineTop + lineHeight / 2;
        final disclosure = Path();
        if (collapsedLineIndices.contains(index)) {
          disclosure
            ..moveTo(4, centerY - 3)
            ..lineTo(8, centerY)
            ..lineTo(4, centerY + 3);
        } else {
          disclosure
            ..moveTo(3, centerY - 2)
            ..lineTo(9, centerY - 2)
            ..lineTo(6, centerY + 2);
        }
        disclosure.close();
        canvas.drawPath(disclosure, Paint()..color = foregroundColor);
      }
    }
    canvas.drawLine(
      Offset(size.width - 0.5, 0),
      Offset(size.width - 0.5, size.height),
      Paint()
        ..color = dividerColor
        ..strokeWidth = 1,
    );
    canvas.restore();
    numberPainter.dispose();
    textPainter.dispose();
  }

  @override
  bool shouldRepaint(covariant EditorGutterPainter oldDelegate) =>
      oldDelegate.currentLine != currentLine ||
      oldDelegate.quickDiff != quickDiff ||
      oldDelegate.text != text ||
      oldDelegate.firstLineNumber != firstLineNumber ||
      oldDelegate.style != style ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.padding != padding ||
      oldDelegate.textWidth != textWidth ||
      oldDelegate.scrollController != scrollController ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.foregroundColor != foregroundColor ||
      oldDelegate.dividerColor != dividerColor ||
      oldDelegate.textSpan != textSpan ||
      oldDelegate.strutStyle != strutStyle ||
      !setEquals(oldDelegate.hiddenLineIndices, hiddenLineIndices) ||
      !setEquals(oldDelegate.foldableLineIndices, foldableLineIndices) ||
      !setEquals(oldDelegate.collapsedLineIndices, collapsedLineIndices) ||
      oldDelegate.showLineNumbers != showLineNumbers ||
      oldDelegate.terminalGapHeight != terminalGapHeight;
}

class EditorTextDecorationPainter extends CustomPainter {
  EditorTextDecorationPainter({
    required this.text,
    required this.style,
    required this.textDirection,
    required this.textScaler,
    required this.padding,
    required this.scrollController,
    required this.showIndentGuides,
    required this.tabSize,
    required this.whitespaceMode,
    required this.guideColor,
    required this.whitespaceColor,
    this.textSpan,
    this.strutStyle,
    this.hiddenLineIndices = const {},
  }) : super(repaint: scrollController);

  final String text;
  final TextStyle style;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final EdgeInsets padding;
  final ScrollController? scrollController;
  final bool showIndentGuides;
  final int tabSize;
  final EditorWhitespaceMode whitespaceMode;
  final Color guideColor;
  final Color whitespaceColor;
  final TextSpan? textSpan;
  final StrutStyle? strutStyle;
  final Set<int> hiddenLineIndices;

  @override
  void paint(Canvas canvas, Size size) {
    if (!showIndentGuides && whitespaceMode == EditorWhitespaceMode.none) {
      return;
    }
    final painter = TextPainter(
      text: textSpan ?? TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      textWidthBasis: TextWidthBasis.parent,
      strutStyle: strutStyle,
    )..layout(
        maxWidth: (size.width - padding.horizontal)
            .clamp(1, double.infinity)
            .toDouble(),
      );
    final scrollY = editorScrollOffset(scrollController);
    final origin = Offset(padding.left, padding.top - scrollY);
    final lineHeight = painter.preferredLineHeight;
    final lines = editorLogicalLines(text);
    final guidePaint = Paint()
      ..color = guideColor
      ..strokeWidth = 1;
    final whitespacePaint = Paint()
      ..color = whitespaceColor
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var index = 0; index < lines.length; index++) {
      if (hiddenLineIndices.contains(index)) continue;
      final line = lines[index];
      final lineStart = painter.getOffsetForCaret(
        TextPosition(offset: line.startUtf16),
        Rect.fromLTWH(0, 0, 1.5, lineHeight),
      );
      final lineEnd = painter.getOffsetForCaret(
        TextPosition(offset: line.endUtf16),
        Rect.fromLTWH(0, 0, 1.5, lineHeight),
      );
      final top = lineStart.dy;
      final bottom = lineEnd.dy + lineHeight;
      if (showIndentGuides) {
        for (final offset in editorIndentGuideOffsets(
          text,
          line,
          tabSize: tabSize,
        )) {
          final guide = painter.getOffsetForCaret(
            TextPosition(offset: offset),
            Rect.fromLTWH(0, 0, 1.5, lineHeight),
          );
          canvas.drawLine(
            origin + Offset(guide.dx, top),
            origin + Offset(guide.dx, bottom),
            guidePaint,
          );
        }
      }
      for (final offset
          in editorWhitespaceOffsets(text, line, whitespaceMode)) {
        final start = painter.getOffsetForCaret(
          TextPosition(offset: offset),
          Rect.fromLTWH(0, 0, 1.5, lineHeight),
        );
        final end = painter.getOffsetForCaret(
          TextPosition(offset: offset + 1),
          Rect.fromLTWH(0, 0, 1.5, lineHeight),
        );
        final marker = origin +
            Offset((start.dx + end.dx) / 2, start.dy + lineHeight * 0.58);
        canvas.drawCircle(marker, 1.15, whitespacePaint);
      }
    }
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant EditorTextDecorationPainter oldDelegate) =>
      oldDelegate.text != text ||
      oldDelegate.style != style ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.padding != padding ||
      oldDelegate.scrollController != scrollController ||
      oldDelegate.showIndentGuides != showIndentGuides ||
      oldDelegate.tabSize != tabSize ||
      oldDelegate.whitespaceMode != whitespaceMode ||
      oldDelegate.guideColor != guideColor ||
      oldDelegate.whitespaceColor != whitespaceColor ||
      oldDelegate.textSpan != textSpan ||
      oldDelegate.strutStyle != strutStyle ||
      !setEquals(oldDelegate.hiddenLineIndices, hiddenLineIndices);
}
