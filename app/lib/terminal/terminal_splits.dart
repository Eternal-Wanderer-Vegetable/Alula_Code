part of 'terminal_panel.dart';

const splitTerminalCommand = 'workbench.action.terminal.split';
const splitTerminalTabsCommand = 'workbench.action.terminal.splitActiveTab';
const unsplitTerminalCommand = 'workbench.action.terminal.unsplit';
const equalizeTerminalCommand = 'workbench.action.terminal.equalizePanes';
const killTerminalGroupCommand = 'workbench.action.terminal.killGroup';

/// Keep the literal path separate from settings scope and Explorer validation.
typedef SplitDirectory = ({String path, String? resourceUri});

class _TerminalGroup {
  _TerminalGroup(this.active) {
    panes.add(active);
    distribute();
  }

  final panes = <PanelTerminal>[];
  PanelTerminal active;
  late WbSplit layout;
  double inside = 0;

  void distribute([Axis? axis]) {
    if (panes.length < 2) return;
    layout = WbSplit(
      axis: axis ?? Axis.horizontal,
      children: [
        for (final pane in panes)
          WbLeaf(region: 'terminal-${pane.id}', minExtent: 80)
      ],
    );
    inside = 0;
  }

  void detach(PanelTerminal item) {
    final index = panes.indexOf(item);
    panes.removeAt(index);
    if (active == item) active = panes[index.clamp(0, panes.length - 1)];
    distribute();
  }
}

class _TerminalPanes extends StatelessWidget {
  const _TerminalPanes(
      {required this.model,
      required this.group,
      required this.showDimensions,
      required this.colors,
      required this.vertical,
      required this.kill});
  final TerminalPanelModel model;
  final _TerminalGroup group;
  final bool vertical, showDimensions;
  final Map<String, int?> colors;
  final VoidCallback kill;

  @override
  Widget build(BuildContext context) {
    final axis = vertical ? Axis.vertical : Axis.horizontal;
    return LayoutBuilder(builder: (context, box) {
      final panes = group.panes;
      if (panes.length == 1) return _pane(panes.single);
      if (group.layout.axis != axis) group.distribute(axis);
      final extent = vertical ? box.maxHeight : box.maxWidth;
      final available = extent - workbenchDividerThickness * (panes.length - 1);
      final minimum = 80.0 * panes.length;
      group.inside = available < minimum ? minimum : available;
      final sizes = group.layout.extentsFor(group.inside);
      final row = Flex(
        direction: axis,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, item) in panes.indexed) ...[
            SizedBox(
                key: ValueKey(item.id),
                width: vertical ? null : sizes[index],
                height: vertical ? sizes[index] : null,
                child: _pane(item)),
            if (index < panes.length - 1) _sash(item, index),
          ],
        ],
      );
      if (available >= minimum) return row;
      // An overfull group stays reachable without shrinking below 80px.
      final selected = group.active;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || model._disposed || model.active != selected) {
          return;
        }
        final target = selected.focus.context;
        if (target != null) Scrollable.ensureVisible(target, alignment: .5);
      });
      return SingleChildScrollView(
          primary: false, scrollDirection: axis, child: row);
    });
  }

  Widget _sash(PanelTerminal before, int index) {
    void move(DragUpdateDetails details) {
      if (group.panes.elementAtOrNull(index) != before) return;
      model._dragPane(group, index, details.primaryDelta!);
    }

    return MouseRegion(
      cursor: vertical
          ? SystemMouseCursors.resizeRow
          : SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        key: ValueKey('terminal-sash-${before.id}'),
        behavior: HitTestBehavior.opaque,
        onDoubleTap: model.equalizePanes,
        onHorizontalDragUpdate: vertical ? null : move,
        onVerticalDragUpdate: vertical ? move : null,
        child: vertical
            ? const Divider(height: workbenchDividerThickness, thickness: 1)
            : const VerticalDivider(
                width: workbenchDividerThickness, thickness: 1),
      ),
    );
  }

  Widget _pane(PanelTerminal item) => MetaData(
      key: ValueKey('terminal-drop-pane-${item.id}'),
      metaData: (kind: _DropKind.pane, item: item),
      behavior: HitTestBehavior.opaque,
      child: _sessionViewport(
        item: item,
        colors: colors,
        showDimensions: showDimensions,
        kill: kill,
        panel: model,
      ));
}

/// An editor view borrows a session from the window, just like a panel pane.
class TerminalEditorViewport extends StatelessWidget {
  const TerminalEditorViewport({
    super.key,
    required this.item,
    required this.colors,
    required this.showDimensions,
    required this.kill,
  });
  final PanelTerminal item;
  final Map<String, int?> colors;
  final bool showDimensions;
  final VoidCallback kill;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
      key: ValueKey('terminal-editor-viewport-${item.id}'),
      child: _sessionViewport(
        item: item,
        colors: colors,
        showDimensions: showDimensions,
        kill: kill,
      ));
}

Widget _sessionViewport({
  required PanelTerminal item,
  required Map<String, int?> colors,
  required bool showDimensions,
  required VoidCallback kill,
  TerminalPanelModel? panel,
}) =>
    Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (panel != null && panel.active != item ||
            !item.waiting ||
            event is! KeyDownEvent ||
            const [
              LogicalKeyboardKey.shiftLeft,
              LogicalKeyboardKey.shiftRight,
              LogicalKeyboardKey.altLeft,
              LogicalKeyboardKey.altRight,
              LogicalKeyboardKey.controlLeft,
              LogicalKeyboardKey.controlRight,
              LogicalKeyboardKey.metaLeft,
              LogicalKeyboardKey.metaRight
            ].contains(event.logicalKey)) {
          return KeyEventResult.ignored;
        }
        kill();
        return KeyEventResult.handled;
      },
      child: Stack(fit: StackFit.expand, children: [
        _DimensionedViewport(
            key: ObjectKey(item),
            item: item,
            showDimensions: showDimensions,
            colors: colors),
        if (item.waiting)
          Align(
              alignment: Alignment.bottomLeft,
              child: ColoredBox(
                  color: const Color(0xff252526),
                  child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text('${item.label} · ${item.waitMessage}',
                          key: ValueKey(panel == null
                              ? 'terminal-editor-wait-${item.id}'
                              : item == panel.active
                                  ? 'terminal-wait'
                                  : 'terminal-wait-${item.id}'),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis)))),
      ]),
    );
