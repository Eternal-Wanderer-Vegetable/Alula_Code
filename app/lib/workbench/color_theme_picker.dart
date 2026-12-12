import 'package:flutter/foundation.dart';

import 'bundled_color_themes.dart';
import 'quick_input.dart';

/// The installed themes, with the detected color scheme's group first.
List<QuickItem> colorThemePickerItems(
  ColorThemeCatalog catalog, {
  required String currentId,
  ColorThemeKind? systemKind,
  required ValueChanged<String> onPreview,
  required ValueChanged<String> onAccept,
}) {
  final light = catalog.defaults[ColorThemeKind.light];
  final dark = catalog.defaults[ColorThemeKind.dark];
  const lightLabel = '浅色主题';
  const darkLabel = '深色主题';
  const contrastLabel = '高对比度主题';
  final contrastFirst = systemKind == ColorThemeKind.highContrastDark ||
      systemKind == ColorThemeKind.highContrastLight;
  final groups = <String, List<ColorThemeEntry>>{
    if (contrastFirst) contrastLabel: [],
    if (systemKind == ColorThemeKind.dark) darkLabel: [],
    lightLabel: [],
    if (systemKind != ColorThemeKind.dark) darkLabel: [],
    if (!contrastFirst) contrastLabel: [],
  };
  for (final theme in catalog.themes.values) {
    final group = switch (theme.kind) {
      ColorThemeKind.light => lightLabel,
      ColorThemeKind.dark => darkLabel,
      ColorThemeKind.highContrastDark ||
      ColorThemeKind.highContrastLight =>
        contrastLabel,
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
