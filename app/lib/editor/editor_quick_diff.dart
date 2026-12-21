import 'package:material_ui/material_ui.dart';

enum QuickDiffKind { added, modified, deleted }

typedef QuickDiffLine = ({QuickDiffKind kind, bool secondary});

/// One-based document coordinates, independent of each view's input window.
class EditorQuickDiff {
  const EditorQuickDiff(this.lines, this.style, {this.onTap});
  final ValueChanged<int>? onTap;
  final Map<int, QuickDiffLine> lines;
  final QuickDiffStyle style;
}

typedef QuickDiffStyle = ({
  int width,
  bool hover,
  bool addedPattern,
  bool modifiedPattern,
  Color Function(QuickDiffLine) color,
});

class QuickDiffScope extends InheritedWidget {
  const QuickDiffScope({super.key, required this.value, required super.child});
  final EditorQuickDiff? value;

  static EditorQuickDiff? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<QuickDiffScope>()?.value;

  @override
  bool updateShouldNotify(QuickDiffScope oldWidget) => value != oldWidget.value;
}

void paintQuickDiff(Canvas canvas, QuickDiffLine line, QuickDiffStyle style,
    double right, double top, double bottom) {
  final paint = Paint()..color = style.color(line);
  if (line.kind == QuickDiffKind.deleted) {
    final triangle = Path()
      ..moveTo(right - 5, bottom - 4)
      ..lineTo(right - 1, bottom)
      ..lineTo(right - 5, bottom + 4)
      ..close();
    canvas.drawPath(triangle, paint);
    return;
  }
  final width = style.width.toDouble();
  final left = right - width - 1;
  final rect = Rect.fromLTRB(left, top, left + width, bottom);
  final pattern = line.kind == QuickDiffKind.added
      ? style.addedPattern
      : style.modifiedPattern;
  if (!pattern) {
    canvas.drawRect(rect, paint);
    return;
  }
  canvas.save();
  canvas.clipRect(rect);
  paint.strokeWidth = width / 2;
  for (var y = top; y <= bottom + width; y += width) {
    canvas.drawLine(Offset(left, y), Offset(left + width, y - width), paint);
  }
  canvas.restore();
}
