import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import 'workbench_color_customizations.dart';

import 'workbench_color_values.g.dart';

/// Pinned workbench color registry resolved against each packaged theme.
class WorkbenchColors extends ThemeExtension<WorkbenchColors> {
  factory WorkbenchColors.forTheme(
    String? id, {
    Map<String, Object?> customizations = const {},
  }) {
    final theme = _validThemeId(id);
    final overrides = resolveWorkbenchColorOverrides(theme, customizations);
    return WorkbenchColors._(theme, Map.unmodifiable(overrides));
  }

  factory WorkbenchColors.fromWindow(
    String? id,
    Map<String, int?> overrides,
  ) =>
      WorkbenchColors._(_validThemeId(id), Map.unmodifiable(overrides));

  const WorkbenchColors._(this.id, this.overrides);

  static String _validThemeId(String? id) =>
      workbenchColorValues.containsKey(id) ? id! : defaultWorkbenchColorTheme;

  final String id;

  /// Resolved differences sent to an auxiliary window on the owner's channel.
  final Map<String, int?> overrides;

  static Map<String, int?> decodeWindowOverrides(Object? value) {
    if (value is! Map || value.length > _indices.length) return const {};
    return {
      for (final MapEntry(:key, :value) in value.entries)
        if (key is String &&
            _indices.containsKey(key) &&
            (value == null ||
                (value is int && value >= 0 && value <= 0xffffffff)))
          key: value as int?,
    };
  }

  bool samePalette(WorkbenchColors other) =>
      id == other.id && mapEquals(overrides, other.overrides);
  static final _default = WorkbenchColors.forTheme(null);
  static final _indices = {
    for (final (index, id) in workbenchColorIds.indexed) id: index,
  };

  static WorkbenchColors of(BuildContext context) =>
      Theme.of(context).extension<WorkbenchColors>() ?? _default;

  Color? operator [](String id) {
    final index = _indices[id];
    assert(index != null, 'Unmapped workbench color ID: $id');
    final argb = overrides.containsKey(id)
        ? overrides[id]
        : workbenchColorValues[this.id]![index!];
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
