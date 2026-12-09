import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl4x/collation.dart';

import 'commands.dart';
import 'keybindings.dart';

const keybindingsTableCommandId = 'workbench.action.openGlobalKeybindings';
const keybindingsTableName = '键盘快捷方式';
const keybindingsTableUri = 'alula-keybindings:/shortcuts';

typedef KeybindingTableRow = ({
  String command,
  String label,
  String? keybinding,
  String? when,
  bool user,
});

final _keybindingTableCollation = Collation();

List<KeybindingTableRow> keybindingTableRows(
  KeybindingSet keys,
  Iterable<Command> commands,
) {
  final descriptions = {for (final command in commands) command.id: command};
  final rows = <KeybindingTableRow>{};
  final bound = <String>{};
  for (final (:binding, :label) in keys.bindings) {
    rows.add((
      command: binding.commandId,
      label: descriptions[binding.commandId]?.label ?? '',
      keybinding: label,
      when: binding.when,
      user: binding.isUserDefined,
    ));
    bound.add(binding.commandId);
  }
  final defaultBound = keys.defaultBoundCommands;
  for (final command in descriptions.values) {
    if (bound.contains(command.id) ||
        command.id.startsWith('_') ||
        command.id.startsWith('vscode.') ||
        (!command.showInPalette && command.runWithArguments != null)) {
      continue;
    }
    rows.add((
      command: command.id,
      label: command.label,
      keybinding: null,
      when: null,
      user: defaultBound.contains(command.id),
    ));
  }
  final sorted = rows.indexed.toList();
  sorted.sort((a, b) {
    final (leftOrder, left) = a;
    final (rightOrder, right) = b;
    final boundOrder =
        (left.keybinding == null ? 1 : 0) - (right.keybinding == null ? 1 : 0);
    if (boundOrder != 0) return boundOrder;
    final labelOrder =
        (left.label.isEmpty ? 1 : 0) - (right.label.isEmpty ? 1 : 0);
    if (labelOrder != 0) return labelOrder;
    final label = _keybindingTableCollation.compare(left.label, right.label);
    if (label != 0) return label;
    final id = _keybindingTableCollation.compare(left.command, right.command);
    if (id != 0) return id;
    if (left.user != right.user) return left.user ? -1 : 1;
    return leftOrder - rightOrder;
  });
  return [for (final (_, row) in sorted) row];
}

class KeybindingsTablePosition {
  KeybindingTableRow? selection;
  double scrollOffset = 0;
}

class KeybindingsTable extends StatefulWidget {
  const KeybindingsTable({
    super.key,
    required this.keybindings,
    required this.commands,
    required this.revision,
    required this.position,
    required this.onOpenJson,
    this.focusNode,
  });

  final KeybindingSet keybindings;
  final CommandRegistry commands;
  final int revision;
  final KeybindingsTablePosition position;
  final VoidCallback onOpenJson;
  final FocusNode? focusNode;

  @override
  State<KeybindingsTable> createState() => _KeybindingsTableState();
}

class _KeybindingsTableState extends State<KeybindingsTable> {
  static const _rowHeight = 50.0;
  final _ownedFocus = FocusNode(debugLabel: 'keyboard shortcuts table');
  late final ScrollController _scroll;
  late List<KeybindingTableRow> _rows;
  int _selected = 0;
  FocusNode get _focus => widget.focusNode ?? _ownedFocus;

  @override
  void initState() {
    super.initState();
    _scroll =
        ScrollController(initialScrollOffset: widget.position.scrollOffset)
          ..addListener(_rememberScroll);
    _refreshRows();
  }

  @override
  void didUpdateWidget(covariant KeybindingsTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision ||
        oldWidget.keybindings != widget.keybindings ||
        oldWidget.commands != widget.commands) {
      _refreshRows();
    }
  }

  void _refreshRows() {
    _rows = keybindingTableRows(widget.keybindings, widget.commands.all);
    if (_rows.isEmpty) return;
    final previous = widget.position.selection;
    final selected = previous == null ? -1 : _rows.indexOf(previous);
    _selected = selected < 0 ? _selected.clamp(0, _rows.length - 1) : selected;
    widget.position.selection = _rows[_selected];
  }

  void _rememberScroll() {
    widget.position.scrollOffset = _scroll.offset;
  }

  void _select(int target) {
    if (_rows.isEmpty) return;
    setState(() {
      _selected = target.clamp(0, _rows.length - 1);
      widget.position.selection = _rows[_selected];
    });
    if (!_scroll.hasClients) return;
    final top = _selected * _rowHeight;
    final bottom = top + _rowHeight;
    final position = _scroll.position;
    final offset = position.pixels;
    final viewport = position.viewportDimension;
    if (top < offset || bottom > offset + viewport) {
      _scroll.jumpTo((top < offset ? top : bottom - viewport)
          .clamp(0.0, position.maxScrollExtent));
    }
  }

  KeyEventResult _navigate(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final page = _scroll.hasClients
        ? (_scroll.position.viewportDimension / _rowHeight)
            .floor()
            .clamp(1, 100)
        : 1;
    final target = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => _selected - 1,
      LogicalKeyboardKey.arrowDown => _selected + 1,
      LogicalKeyboardKey.pageUp => _selected - page,
      LogicalKeyboardKey.pageDown => _selected + page,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => _rows.length - 1,
      _ => null,
    };
    if (target == null) return KeyEventResult.ignored;
    _select(target);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strong =
        theme.textTheme.labelMedium?.copyWith(color: colors.onSurface);
    return Material(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: const ValueKey('keybindings-table-open-json'),
                onPressed: widget.onOpenJson,
                icon: const Icon(Icons.data_object, size: 16),
                label: const Text('打开键位 JSON'),
              ),
            ),
          ),
          ColoredBox(
            color: colors.surfaceContainer,
            child: SizedBox(
              height: 34,
              child: _columns([
                for (final title in ['命令', '键位', 'When', '来源'])
                  Text(title, style: strong),
              ]),
            ),
          ),
          Expanded(
            child: Focus(
              key: const ValueKey('keybindings-table-navigation'),
              focusNode: _focus,
              autofocus: true,
              onKeyEvent: _navigate,
              onFocusChange: (_) {
                if (mounted) setState(() {});
              },
              child: Scrollbar(
                controller: _scroll,
                child: ListView.builder(
                  key: const ValueKey('keybindings-table-list'),
                  controller: _scroll,
                  itemCount: _rows.length,
                  itemExtent: _rowHeight,
                  itemBuilder: (context, index) {
                    final row = _rows[index];
                    final selected = index == _selected;
                    return Semantics(
                      key: ValueKey(row),
                      selected: selected,
                      child: InkWell(
                        canRequestFocus: false,
                        onTap: () {
                          _focus.requestFocus();
                          _select(index);
                        },
                        child: Ink(
                          color: selected
                              ? colors.primary
                                  .withAlpha(_focus.hasFocus ? 54 : 27)
                              : index.isEven
                                  ? colors.surfaceContainerLow
                                  : colors.surface,
                          child: _columns([
                            Tooltip(
                              message: row.command,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _text(row.label.isNotEmpty
                                      ? row.label
                                      : row.command),
                                  if (row.label.isNotEmpty)
                                    _text(row.command,
                                        style: theme.textTheme.bodySmall),
                                ],
                              ),
                            ),
                            if (row.keybinding case final key?)
                              Tooltip(message: key, child: _text(key))
                            else
                              _text('未绑定'),
                            if (row.when case final condition?)
                              Tooltip(
                                  message: condition, child: _text(condition))
                            else
                              const SizedBox.shrink(),
                            _text(row.user ? '用户' : '系统'),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _columns(List<Widget> cells) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final (index, flex) in [38, 22, 27, 13].indexed)
            Expanded(
              flex: flex,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: cells[index],
              ),
            ),
        ]),
      );

  Widget _text(String text, {TextStyle? style}) =>
      Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);

  @override
  void dispose() {
    _ownedFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
