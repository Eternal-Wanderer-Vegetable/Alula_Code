import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'diff_view_model.dart';

/// Read-only comparison in an editor group. The workbench owns the focus node.
class MergeConflictDiffView extends StatefulWidget {
  const MergeConflictDiffView({
    super.key,
    required this.title,
    required this.diff,
    required this.selectedLine,
    required this.isStale,
    required this.region,
    required this.onClose,
    required this.focusNode,
  });

  final String title, region;
  final DiffViewModelResult diff;
  final int selectedLine;
  final bool isStale;
  final VoidCallback onClose;
  final FocusNode focusNode;

  @override
  State<MergeConflictDiffView> createState() => _MergeConflictDiffViewState();
}

class _MergeConflictDiffViewState extends State<MergeConflictDiffView> {
  final _rows = ScrollController(keepScrollOffset: false);
  final _left = ScrollController(keepScrollOffset: false);
  final _right = ScrollController(keepScrollOffset: false);
  late int _selected;
  late double _extent;

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(MergeConflictDiffView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.diff != oldWidget.diff ||
        widget.selectedLine != oldWidget.selectedLine) {
      _reveal();
    }
  }

  void _reveal() {
    // Deleted lines occupy rows on the left only. Map the incoming line to
    // its aligned row before centering it in the actual group viewport.
    _selected = widget.diff.rows
        .indexWhere((row) => row.modifiedLineNumber == widget.selectedLine + 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_rows.hasClients || _selected < 0) return;
      _jump(_rows,
          (_selected + 0.5) * _extent - _rows.position.viewportDimension / 2);
    });
  }

  void _jump(ScrollController controller, double target) {
    final position = controller.position;
    controller.jumpTo(target
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble());
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.keyW &&
            (keyboard.isControlPressed || keyboard.isMetaPressed)) {
      if (event is KeyDownEvent) widget.onClose();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final step = key == LogicalKeyboardKey.arrowLeft ? -64.0 : 64.0;
      for (final side in [_left, _right]) {
        if (side.hasClients) _jump(side, side.offset + step);
      }
      return KeyEventResult.handled;
    }
    if (!_rows.hasClients) return KeyEventResult.ignored;
    final position = _rows.position;
    final target = switch (key) {
      LogicalKeyboardKey.arrowUp => position.pixels - _extent,
      LogicalKeyboardKey.arrowDown => position.pixels + _extent,
      LogicalKeyboardKey.pageUp => position.pixels - position.viewportDimension,
      LogicalKeyboardKey.pageDown =>
        position.pixels + position.viewportDimension,
      LogicalKeyboardKey.home => position.minScrollExtent,
      LogicalKeyboardKey.end => position.maxScrollExtent,
      _ => null,
    };
    if (target == null) return KeyEventResult.ignored;
    _jump(_rows, target);
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _rows.dispose();
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    _extent = MediaQuery.textScalerOf(context)
            .scale(WorkbenchFonts.editorLineHeight()) +
        5;
    return Focus(
      autofocus: true,
      focusNode: widget.focusNode,
      onKeyEvent: _key,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => widget.focusNode.requestFocus(),
        child: ColoredBox(
          color: colors.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const SizedBox(width: 10),
                Expanded(
                    child: Tooltip(
                  message: widget.title,
                  child: Text(widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: colors.onSurface,
                          fontSize: WorkbenchFontSizes.base)),
                )),
                if (widget.isStale)
                  Container(
                    margin: const EdgeInsets.only(left: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    color: colors.errorContainer,
                    child: Text('快照已过期',
                        key: const ValueKey('merge-conflict.diff.stale'),
                        style: TextStyle(
                            color: colors.onErrorContainer,
                            fontSize: WorkbenchFontSizes.viewTitle)),
                  ),
                IconButton(
                  key: const ValueKey('merge-conflict.diff.close'),
                  tooltip: '关闭比较',
                  onPressed: widget.onClose,
                  constraints:
                      const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.close, size: 17),
                ),
              ]),
              ColoredBox(
                color: colors.surfaceContainerHigh,
                child: Row(children: [
                  _heading('Current Changes'),
                  _heading('Incoming Changes'),
                ]),
              ),
              Expanded(
                child: ListView.builder(
                  key: const ValueKey('merge-conflict.diff.rows'),
                  controller: _rows,
                  itemExtent: _extent,
                  padding: EdgeInsets.zero,
                  itemCount: widget.diff.rows.length,
                  itemBuilder: (context, index) {
                    final row = widget.diff.rows[index];
                    final selected = index == _selected;
                    return Container(
                      key: selected
                          ? const ValueKey('merge-conflict.diff.selected')
                          : null,
                      foregroundDecoration: selected
                          ? BoxDecoration(
                              border:
                                  Border.all(color: colors.primary, width: 1.5),
                            )
                          : null,
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _cell(row, colors,
                                original: true, selected: selected),
                            const VerticalDivider(width: 1, thickness: 1),
                            _cell(row, colors,
                                original: false, selected: selected),
                          ]),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(String text) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: WorkbenchFontSizes.viewTitle,
                  fontWeight: FontWeight.w600)),
        ),
      );

  Widget _cell(DiffViewRow row, ColorScheme colors,
      {required bool original, required bool selected}) {
    final line = original ? row.originalLineNumber : row.modifiedLineNumber;
    final raw = (original ? row.originalText : row.modifiedText) ?? '';
    final text = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    final tone = original ? colors.error : Colors.green;
    final changed = line != null && row.kind != DiffViewRowKind.unchanged;
    return Expanded(
      child: ColoredBox(
        color: changed ? tone.withValues(alpha: 0.14) : Colors.transparent,
        child: Row(children: [
          SizedBox(
            width: 40,
            child: Text(line?.toString() ?? '',
                maxLines: 1,
                textAlign: TextAlign.end,
                style: WorkbenchFonts.editorText(
                        color:
                            selected ? colors.primary : colors.onSurfaceVariant)
                    .copyWith(fontSize: 12)),
          ),
          const SizedBox(width: 8),
          if (text.isNotEmpty)
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                controller: selected ? (original ? _left : _right) : null,
                child: Text.rich(
                  _richText(row, text, original, tone),
                  style: WorkbenchFonts.editorText(color: colors.onSurface),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
        ]),
      ),
    );
  }

  TextSpan _richText(DiffViewRow row, String text, bool original, Color tone) {
    if (row.wordChanges.isEmpty) return TextSpan(text: text);
    final spans = <TextSpan>[];
    final highlight = TextStyle(backgroundColor: tone.withValues(alpha: 0.27));
    var cursor = 0;
    for (final change in row.wordChanges) {
      final start =
          (original ? change.originalStartUtf16 : change.modifiedStartUtf16)
              .clamp(cursor, text.length);
      final end = (original ? change.originalEndUtf16 : change.modifiedEndUtf16)
          .clamp(start, text.length);
      if (start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, start)));
      }
      if (end > start) {
        spans.add(TextSpan(text: text.substring(start, end), style: highlight));
      }
      cursor = end;
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return TextSpan(children: spans);
  }
}
