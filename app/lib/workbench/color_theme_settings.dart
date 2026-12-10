import '../configuration/configuration_defaults.dart';
import '../configuration/configuration_layers.dart';
import 'bundled_color_themes.dart';
import 'semantic_token_theme.dart';
import 'textmate_theme.dart';
import 'workbench_color_values.g.dart';
import 'workbench_colors.dart';

const colorThemeSettingKey = 'workbench.colorTheme';
const colorCustomizationsSettingKey = 'workbench.colorCustomizations';
const detectColorSchemeSettingKey = 'window.autoDetectColorScheme';
const detectHighContrastSettingKey = 'window.autoDetectHighContrast';

String preferredThemeSettingKey(ColorThemeKind kind) => switch (kind) {
      ColorThemeKind.light => 'workbench.preferredLightColorTheme',
      ColorThemeKind.dark => 'workbench.preferredDarkColorTheme',
      ColorThemeKind.highContrastDark =>
        'workbench.preferredHighContrastColorTheme',
      ColorThemeKind.highContrastLight =>
        'workbench.preferredHighContrastLightColorTheme',
    };

/// Read once from the resolved window layers when configuration changes.
class ColorThemeSettings {
  ColorThemeSettings.read(ConfigurationLayers settings)
      : followSystem = settings.getValue(detectColorSchemeSettingKey) == true,
        followHighContrast =
            settings.getValue(detectHighContrastSettingKey) == true,
        _customizations =
            switch (settings.getValue(colorCustomizationsSettingKey)) {
          final Map<String, Object?> customizations => customizations,
          _ => const {},
        },
        _semanticCustomizations =
            switch (settings.getValue(semanticTokenCustomizationsKey)) {
          final Map<String, Object?> customizations => customizations,
          _ => const {},
        },
        _values = {
          for (final key in [
            colorThemeSettingKey,
            ...ColorThemeKind.values.map(preferredThemeSettingKey),
          ])
            if (settings.getValue(key) case final String id) key: id,
        };

  final bool followSystem;
  final bool followHighContrast;
  final Map<String, String> _values;
  final Map<String, Object?> _customizations;
  final Map<String, Object?> _semanticCustomizations;
  WorkbenchColors? _cachedPalette;
  ({BundledColorTheme source, SemanticTokenTheme resolved})? _cachedSemantic;

  SemanticTokenTheme semanticTokensFor(
      BundledColorTheme source, TextMateTheme textMate) {
    if (_cachedSemantic case final current?
        when identical(current.source, source)) {
      return current.resolved;
    }
    final resolved = SemanticTokenTheme(source, textMate,
        customizations: _semanticCustomizations);
    _cachedSemantic = (source: source, resolved: resolved);
    return resolved;
  }

  String? valueFor(String key) => _values[key];

  WorkbenchColors colorsFor(ColorThemeKind? systemKind) {
    final key = systemKind == null
        ? colorThemeSettingKey
        : preferredThemeSettingKey(systemKind);
    final selected = valueFor(key);
    final fallback = ConfigurationDefaults.current.lookup(key)?.value;
    return colorsForTheme(
      workbenchColorValues.containsKey(selected)
          ? selected
          : fallback is String
              ? fallback
              : null,
    );
  }

  WorkbenchColors colorsForTheme(String? requested) {
    final id = workbenchColorValues.containsKey(requested)
        ? requested!
        : defaultWorkbenchColorTheme;
    if (_cachedPalette case final current? when current.id == id) {
      return current;
    }
    return _cachedPalette = WorkbenchColors.forTheme(
      id,
      customizations: _customizations,
    );
  }
}
