import 'package:flutter/material.dart';

import 'workbench_color_values.g.dart';

/// Pinned workbench color registry resolved against each packaged theme.
class WorkbenchColors extends ThemeExtension<WorkbenchColors> {
  WorkbenchColors.forTheme(String? id)
      : id = workbenchColorValues.containsKey(id)
            ? id!
            : defaultWorkbenchColorTheme;

  final String id;
  static final _default = WorkbenchColors.forTheme(null);
  static final _indices = {
    for (final (index, id) in workbenchColorIds.indexed) id: index,
  };

  static WorkbenchColors of(BuildContext context) =>
      Theme.of(context).extension<WorkbenchColors>() ?? _default;

  Color? operator [](String id) {
    final index = _indices[id];
    assert(index != null, 'Unmapped workbench color ID: $id');
    final argb = workbenchColorValues[this.id]![index!];
    return argb == null ? null : Color(argb);
  }

  Color get background => Color(workbenchBackgroundValues[id]!);
  Color get foreground => this['foreground']!;
  Color? get focusBorder => this['focusBorder'];

  BorderSide listFocusOutline({required bool selected}) =>
      selected && this['list.focusAndSelectionOutline'] != null
          ? borderSide('list.focusAndSelectionOutline')
          : borderSide('list.focusOutline');

  BorderSide borderSide(String id) {
    final color = this[id];
    return color == null ? BorderSide.none : BorderSide(color: color);
  }

  MenuStyle popupStyle(MenuStyle style) => style.copyWith(
        backgroundColor: WidgetStatePropertyAll(this['menu.background']),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(borderSide('menu.border')),
      );

  ButtonStyle popupItemStyle(ButtonStyle style) =>
      _menuItemStyle(style, 'menu', this['menu.foreground'] ?? foreground);

  ButtonStyle menubarItemStyle(ButtonStyle style, Color foreground) =>
      _menuItemStyle(style, 'menubar', foreground);

  ButtonStyle _menuItemStyle(
    ButtonStyle style,
    String prefix,
    Color foreground,
  ) {
    bool selected(Set<WidgetState> states) =>
        states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused) ||
        states.contains(WidgetState.pressed);
    return style.copyWith(
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? this['disabledForeground']
            : selected(states)
                ? this['$prefix.selectionForeground'] ?? foreground
                : foreground,
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => selected(states)
            ? this['$prefix.selectionBackground'] ?? Colors.transparent
            : Colors.transparent,
      ),
      side: WidgetStateProperty.resolveWith(
        (states) => selected(states)
            ? borderSide('$prefix.selectionBorder')
            : BorderSide.none,
      ),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    );
  }

  @override
  WorkbenchColors copyWith() => this;

  @override
  WorkbenchColors lerp(WorkbenchColors? other, double t) => other ?? this;
}
