import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'commands.dart';
import 'title_bar.dart';

/// Modeless layout actions. The workbench owns placement and focus restoration.
class LayoutCustomizationPicker extends StatelessWidget {
  const LayoutCustomizationPicker({
    super.key,
    required this.commands,
    required this.items,
    required this.focusScope,
    required this.onClose,
  });

  final CommandService commands;
  final List<TitleMenuItem> items;
  final FocusScopeNode focusScope;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FocusScope(
      node: focusScope,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final direction = switch (event.logicalKey) {
          LogicalKeyboardKey.arrowDown => TraversalDirection.down,
          LogicalKeyboardKey.arrowUp => TraversalDirection.up,
          _ => null,
        };
        if (direction == null) return KeyEventResult.ignored;
        FocusManager.instance.primaryFocus?.focusInDirection(direction);
        return KeyEventResult.handled;
      },
      child: Material(
        color: const Color(0xFF252932),
        elevation: 9,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(6)),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: const Text('自定义布局'),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('layout-customization-close'),
                    onPressed: onClose,
                    tooltip: '关闭',
                    icon: const Icon(Icons.close, size: 17),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Semantics(
                header: true,
                child: Text(
                  '可见性',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
            for (final (index, item) in items.indexed)
              _visibilityRow(item, autofocus: index == 0),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _visibilityRow(TitleMenuItem item, {required bool autofocus}) {
    final id = item.commandId!;
    final checked = item.currentChecked == true;
    final enabled = item.enabled && commands.isEnabled(id);
    final shortcut = commands.byId(id)?.shortcut;
    final onTap = enabled
        ? () => unawaited(commands.execute(id, arguments: item.arguments))
        : null;
    return Semantics(
      button: true,
      label: item.label,
      toggled: checked,
      enabled: enabled,
      hint: shortcut,
      onTap: onTap,
      child: InkWell(
        key: ValueKey('layout-customization-$id'),
        autofocus: autofocus,
        canRequestFocus: enabled,
        excludeFromSemantics: true,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Icon(checked ? Icons.visibility : Icons.visibility_off,
                    size: 16),
                const SizedBox(width: 8),
                Expanded(child: Text(item.label)),
                if (shortcut != null) Text(shortcut),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
