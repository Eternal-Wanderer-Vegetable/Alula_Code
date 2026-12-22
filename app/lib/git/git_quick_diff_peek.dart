import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'git_quick_diff.dart';

const gitQuickDiffCommands = {
  'editor.action.dirtydiff.next': '显示下一处修改',
  'editor.action.dirtydiff.previous': '显示上一处修改',
  'workbench.action.editor.nextChange': '转到下一处修改',
  'workbench.action.editor.previousChange': '转到上一处修改',
  'closeQuickDiff': '关闭修改预览',
  'toggleQuickDiffWidgetFocus': '切换修改预览焦点',
  'quickDiff.base.switch': '切换差异来源',
};

class GitQuickDiffPeek extends StatefulWidget {
  const GitQuickDiffPeek(
      {super.key,
      required this.block,
      required this.anchor,
      required this.index,
      required this.count,
      required this.switchable,
      required this.canWrite,
      required this.onCommand,
      required this.onKey});
  final GitQuickDiffBlock block;
  final int anchor;
  final int index;
  final int count;
  final bool switchable;
  final bool canWrite;
  final ValueChanged<String> onCommand;
  final KeyEventResult Function(KeyEvent) onKey;

  int get heightInLines =>
      (block.before.length + block.after.length + 8).clamp(8, 16);
  @override
  State<GitQuickDiffPeek> createState() => GitQuickDiffPeekState();
}

class GitQuickDiffPeekState extends State<GitQuickDiffPeek> {
  final focus = FocusNode(debugLabel: 'git-quick-diff-peek');

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.block;
    // Keep the action bound to the block displayed by this button.
    final dispatch = widget.onCommand;
    final scheme = Theme.of(context).colorScheme;
    Widget button(String command, IconData icon, {bool write = false}) =>
        IconButton(
            key: ValueKey(command),
            tooltip: switch (command) {
              'git.stageChange' => '暂存此更改',
              'git.revertChange' => '还原此更改',
              _ => gitQuickDiffCommands[command],
            },
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            onPressed:
                write && !widget.canWrite ? null : () => dispatch(command),
            icon: Icon(icon));
    final body = Column(children: [
      SizedBox(
          height: 30,
          child: Row(children: [
            const SizedBox(width: 6),
            Expanded(
                child: Text(b.secondary ? '暂存区 · HEAD ↔ 当前' : '工作树 · 索引 ↔ 当前',
                    style: const TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis)),
            if (widget.switchable)
              button('quickDiff.base.switch', Icons.swap_horiz),
            Text('${widget.index + 1}/${widget.count}',
                style: const TextStyle(fontSize: 11)),
            if (!b.secondary) ...[
              button('git.stageChange', Icons.add, write: true),
              button('git.revertChange', Icons.undo, write: true),
            ],
            button('editor.action.dirtydiff.previous', Icons.arrow_upward),
            button('editor.action.dirtydiff.next', Icons.arrow_downward),
            button('closeQuickDiff', Icons.close),
          ])),
      Expanded(
          child: ListView.builder(
              key: ObjectKey(b),
              primary: false,
              itemCount: b.before.length + b.after.length,
              itemBuilder: (_, i) {
                final old = i < b.before.length;
                final text = old ? b.before[i] : b.after[i - b.before.length];
                final color = old ? scheme.error : Colors.green;
                return ColoredBox(
                    color: color.withValues(alpha: .13),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                  width: 20,
                                  child: Text(old ? '−' : '+',
                                      style: WorkbenchFonts.editorText(
                                          color: color))),
                              Expanded(
                                  child: SelectableText(text,
                                      style: WorkbenchFonts.editorText())),
                            ])));
              })),
    ]);
    return Focus(
        focusNode: focus,
        onKeyEvent: (_, event) => widget.onKey(event),
        child: Material(
            color: scheme.surfaceContainer,
            child: ListenableBuilder(
                listenable: focus,
                builder: (context, child) => DecoratedBox(
                    decoration: BoxDecoration(
                        border: Border.all(
                            color: focus.hasFocus
                                ? scheme.primary
                                : scheme.outline)),
                    child: child),
                child:
                    Padding(padding: const EdgeInsets.all(2), child: body))));
  }
}
