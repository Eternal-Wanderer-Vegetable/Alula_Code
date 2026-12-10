import 'package:flutter/foundation.dart';

import 'bundled_color_themes.dart';
import 'quick_input.dart';

const colorThemeSettingKey = 'workbench.colorTheme';

/// The installed-theme order when system color-following is disabled.
List<QuickItem> colorThemePickerItems(
  ColorThemeCatalog catalog, {
  required String currentId,
  required ValueChanged<String> onPreview,
  required ValueChanged<String> onAccept,
}) {
  final light = catalog.defaults[ColorThemeKind.light];
  final dark = catalog.defaults[ColorThemeKind.dark];
  final groups = <String, List<ColorThemeEntry>>{
    '浅色主题': [],
    '深色主题': [],
    '高对比度主题': [],
  };
  for (final theme in catalog.themes.values) {
    final group = switch (theme.kind) {
      ColorThemeKind.light => '浅色主题',
      ColorThemeKind.dark => '深色主题',
      ColorThemeKind.highContrastDark ||
      ColorThemeKind.highContrastLight =>
        '高对比度主题',
    };
    groups[group]!.add(theme);
  }
  int order(ColorThemeEntry a, ColorThemeEntry b) {
    final aPinned = a.id == light || a.id == dark;
    final bPinned = b.id == light || b.id == dark;
    if (aPinned != bPinned) return aPinned ? -1 : 1;
    return a.label.toLowerCase().compareTo(b.label.toLowerCase());
  }

  return [
    for (final group
        in groups.entries.where((group) => group.value.isNotEmpty)) ...[
      QuickItem(label: group.key, kind: QuickItemKind.separator),
      for (final item in group.value..sort(order))
        QuickItem(
          label: item.label,
          description: switch (item.id) {
            final id when id == light => '默认浅色',
            final id when id == dark => '默认深色',
            final id when id != item.label => id,
            _ => null,
          },
          initiallyActive: item.id == currentId,
          onPreview: () => onPreview(item.id),
          onRun: () async => onAccept(item.id),
        ),
    ],
  ];
}
