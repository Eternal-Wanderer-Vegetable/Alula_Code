part of 'terminal_viewport.dart';

// The range is absolute and half-open. A clipped edge must not acquire a
// rounded cap until the corresponding end of the command is visible.
Widget? _commandGuide(TerminalScreen screen, double? y, TerminalMetrics metrics,
    TerminalAppearance? appearance) {
  if (y == null || y < 0 || y >= screen.height * metrics.height) return null;
  final row = screen.viewport + (y / metrics.height).floor();
  for (final item in screen.decorations.reversed) {
    if (item['guide'] case [final int start, final int end]) {
      if (item['index'] == null ||
          start < 0 ||
          end - start > 200 ||
          row < start ||
          row >= end) {
        continue;
      }
      final first = start - screen.viewport, last = end - screen.viewport;
      final top = first.clamp(0, screen.height);
      final bottom = last.clamp(0, screen.height);
      const cap = Radius.circular(1);
      return Positioned(
        top: top * metrics.height,
        height: (bottom - top) * metrics.height,
        left: 3,
        width: 3,
        child: IgnorePointer(
          child: DecoratedBox(
            key: const ValueKey('terminal-command-guide'),
            decoration: BoxDecoration(
              color: Color(
                  appearance?.colors['terminalCommandGuide.foreground'] ??
                      0xff37373d),
              borderRadius: BorderRadius.vertical(
                  top: first >= 0 ? cap : Radius.zero,
                  bottom: last <= screen.height ? cap : Radius.zero),
            ),
          ),
        ),
      );
    }
  }
  return null;
}
