import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'git_cli.dart';

typedef GitLane = ({String id, Color color});

/// Each lane ends at the next expected parent. The same parent may occur
/// several times until its row joins the incoming lines.
class GitGraphRow {
  const GitGraphRow(this.commit, this.input, this.output, this.column,
      this.color, this.current);
  final GitGraphCommit commit;
  final List<GitLane> input;
  final List<GitLane> output;
  final int column;
  final Color color;
  final bool current;
  double get width =>
      11.0 * (1 + math.max(column + 1, math.max(input.length, output.length)));
}

class GitGraphLayout {
  GitGraphLayout(this.colors, this.branch, this.head);
  final Map<String, int?> colors;
  final String? branch;
  final String head;
  List<GitLane> _lanes = const [];
  int _next = 0;

  Color get active =>
      Color(colors['scmGraph.historyItemRefColor'] ?? 0xff54a3ff);

  Color _newColor() {
    const defaults = [
      0xffffb000,
      0xffdc267f,
      0xff994f00,
      0xff40b0a6,
      0xffb66dff
    ];
    final slot = _next++ % defaults.length;
    return Color(colors['scmGraph.foreground${slot + 1}'] ?? defaults[slot]);
  }

  GitGraphRow add(GitGraphCommit commit) {
    final input = _lanes;
    final index = input.indexWhere((lane) => lane.id == commit.id);
    final column = index < 0 ? input.length : index;
    final current = head == commit.id;
    final color = current && branch != null && commit.refs.contains(branch)
        ? active
        : index >= 0
            ? input[index].color
            : commit.parents.isEmpty
                ? active
                : _newColor();
    final output = <GitLane>[];
    for (final (i, lane) in input.indexed) {
      if (lane.id != commit.id) {
        output.add(lane);
      } else if (i == index && commit.parents.isNotEmpty) {
        output.add((id: commit.parents.first, color: color));
      }
    }
    if (index < 0 && commit.parents.isNotEmpty) {
      output.add((id: commit.parents.first, color: color));
    }
    for (final id in commit.parents.skip(1)) {
      output.add((id: id, color: _newColor()));
    }
    _lanes = List.unmodifiable(output);
    return GitGraphRow(commit, input, _lanes, column, color, current);
  }
}

/// Geometry follows the 22px SCM row grid, with 11px between lane centers.
class GitGraphPainter extends CustomPainter {
  GitGraphPainter(this.row, this.background);
  final GitGraphRow row;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1;
    double x(int i) => 11.0 * (i + 1);
    final center = Offset(x(row.column), 11);
    final id = row.commit.id;
    var target = 0;
    for (final (i, lane) in row.input.indexed) {
      stroke.color = lane.color;
      final from = Offset(x(i), 0);
      if (lane.id == id) {
        if (i == row.column) {
          canvas.drawLine(from, center, stroke);
          if (row.commit.parents.isNotEmpty) target++;
        } else {
          canvas.drawPath(
              Path()
                ..moveTo(from.dx, 0)
                ..arcToPoint(Offset(from.dx - 11, 11),
                    radius: const Radius.circular(11))
                ..lineTo(center.dx, 11),
              stroke);
        }
      } else {
        final to = x(target++);
        if (from.dx == to) {
          canvas.drawLine(from, Offset(to, 22), stroke);
        } else {
          canvas.drawPath(
              Path()
                ..moveTo(from.dx, 0)
                ..lineTo(from.dx, 6)
                ..arcToPoint(Offset(from.dx - 5, 11),
                    radius: const Radius.circular(5))
                ..lineTo(to + 5, 11)
                ..arcToPoint(Offset(to, 16),
                    radius: const Radius.circular(5), clockwise: false)
                ..lineTo(to, 22),
              stroke);
        }
      }
    }
    final parents = row.commit.parents.length;
    for (var i = row.output.length - parents + 1; i < row.output.length; i++) {
      stroke.color = row.output[i].color;
      canvas.drawPath(
          Path()
            ..moveTo(center.dx, 11)
            ..lineTo(x(i) - 11, 11)
            ..arcToPoint(Offset(x(i), 22), radius: const Radius.circular(11)),
          stroke);
    }
    if (parents > 0) {
      canvas.drawLine(center, Offset(center.dx, 22), stroke..color = row.color);
    }
    final dot = Paint();
    void circle(double radius, Color color) =>
        canvas.drawCircle(center, radius, dot..color = color);
    final radius = row.current
        ? 6.0
        : parents > 1
            ? 5.0
            : 4.0;
    circle(radius + 2, background);
    circle(radius, row.color);
    if (row.current) {
      circle(4, background);
    } else if (parents > 1) {
      circle(4, background);
      circle(2, row.color);
    }
  }

  @override
  bool shouldRepaint(GitGraphPainter oldDelegate) =>
      oldDelegate.row != row || oldDelegate.background != background;
}
