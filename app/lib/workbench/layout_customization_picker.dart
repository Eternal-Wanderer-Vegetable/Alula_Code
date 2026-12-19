import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'commands.dart';
import 'title_bar.dart';

/// Modeless layout actions. The workbench owns placement and focus restoration.
class LayoutCustomizationPicker extends StatelessWidget {
  const LayoutCustomizationPicker({
    super.key,
    required this.commands,
    required this.items,
    required this.positionItems,
    required this.panelAlignmentItems,
    required this.quickInputPositionItems,
    required this.densityItems,
    required this.modeItems,
    required this.focusScope,
    required this.onRestoreDefaults,
    required this.onClose,
  });

  final CommandService commands;
  final List<TitleMenuItem> items;
  final List<TitleMenuItem> positionItems;
  final List<TitleMenuItem> panelAlignmentItems;
  final List<TitleMenuItem> quickInputPositionItems;
  final List<TitleMenuItem> densityItems;
  final List<TitleMenuItem> modeItems;
  final FocusScopeNode focusScope;
  final VoidCallback onRestoreDefaults;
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
                    key: const ValueKey('layout-customization-restore-defaults'),
                    onPressed: onRestoreDefaults,
                    tooltip: '恢复默认',
                    icon: const Icon(Icons.restore, size: 17),
                    visualDensity: VisualDensity.compact,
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
            Flexible(
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionHeader(context, '可见性'),
                    for (final (index, item) in items.indexed)
                      _visibilityRow(item, autofocus: index == 0),
                    const Divider(height: 1),
                    _sectionHeader(context, '主侧栏位置'),
                    for (final item in positionItems) _positionRow(item),
                    const Divider(height: 1),
                    _sectionHeader(context, '面板对齐方式'),
                    for (final item in panelAlignmentItems) _positionRow(item),
                    const Divider(height: 1),
                    _sectionHeader(context, '快速输入位置'),
                    for (final item in quickInputPositionItems)
                      _positionRow(item),
                    const Divider(height: 1),
                    _sectionHeader(context, '布局密度'),
                    for (final item in densityItems) _positionRow(item),
                    const Divider(height: 1),
                    _sectionHeader(context, '模式'),
                    for (final item in modeItems) _modeRow(item),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.labelSmall),
      ),
    );
  }

  Widget _visibilityRow(TitleMenuItem item, {required bool autofocus}) {
    final checked = item.currentChecked == true;
    return _optionRow(
      item,
      autofocus: autofocus,
      icon: checked ? Icons.visibility : Icons.visibility_off,
      toggled: checked,
    );
  }

  Widget _positionRow(TitleMenuItem item) {
    final checked = item.currentChecked == true;
    return _optionRow(
      item,
      icon: checked ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      selected: checked,
    );
  }

  Widget _modeRow(TitleMenuItem item) {
    final active = item.currentChecked == true;
    return _optionRow(
      item,
      icon: active ? Icons.check_box : Icons.check_box_outline_blank,
      toggled: active,
    );
  }

  Widget _optionRow(
    TitleMenuItem item, {
    required IconData icon,
    bool autofocus = false,
    bool? toggled,
    bool? selected,
  }) {
    final id = item.commandId!;
    final enabled = item.enabled && commands.isEnabled(id);
    final shortcut = commands.byId(id)?.shortcut;
    final onTap = enabled
        ? () => unawaited(commands.execute(id, arguments: item.arguments))
        : null;
    return Semantics(
      key: ValueKey('layout-customization-state-$id'),
      button: true,
      label: item.label,
      toggled: toggled,
      selected: selected,
      inMutuallyExclusiveGroup: selected != null,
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
                Icon(icon, size: 16),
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
