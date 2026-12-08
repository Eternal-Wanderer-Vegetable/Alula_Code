import 'dart:io';

part 'configuration_defaults.g.dart';

enum ConfigurationPlatform { windows, linux, macOS }

/// The upstream schema type and effective JSON default for a registered key.
typedef ConfigurationSetting = ({Object? type, Object? value});

/// Read access to the pinned catalog of desktop configuration defaults.
class ConfigurationDefaults {
  const ConfigurationDefaults(this.platform);

  static final current =
      ConfigurationDefaults(switch (Platform.operatingSystem) {
    'windows' => ConfigurationPlatform.windows,
    'macos' => ConfigurationPlatform.macOS,
    _ => ConfigurationPlatform.linux,
  });

  final ConfigurationPlatform platform;

  /// Exact registered keys, including the bracketed language defaults.
  Iterable<String> get keys =>
      _commonSettings.keys.followedBy(_platformSettings.keys);

  Map<String, ConfigurationSetting> get _platformSettings => switch (platform) {
        ConfigurationPlatform.windows => _windowsSettings,
        ConfigurationPlatform.linux => _linuxSettings,
        ConfigurationPlatform.macOS => _macOSSettings,
      };

  /// Returns null for an unregistered key. A registered JSON null has metadata.
  ConfigurationSetting? lookup(String key) =>
      _commonSettings[key] ?? _platformSettings[key];

  /// Returns the effective default for an exact key, or null if absent.
  ///
  /// Lists, maps and their nested values are immutable. A language's object
  /// contributions merge into the base object. Arrays and scalars replace it.
  Object? getValue(String key, {String? languageId}) {
    final setting = lookup(key);
    if (setting == null || languageId == null) return setting?.value;

    final overrides = lookup('[$languageId]')?.value;
    if (overrides is! Map<String, Object?> || !overrides.containsKey(key)) {
      return setting.value;
    }
    return mergeConfigurationValues(setting.value, overrides[key]);
  }
}

/// Merges immutable JSON objects recursively. Other values replace the base.
Object? mergeConfigurationValues(Object? base, Object? override) {
  if (base is! Map<String, Object?> || override is! Map<String, Object?>) {
    return override;
  }
  return Map<String, Object?>.unmodifiable({
    ...base,
    for (final MapEntry(:key, :value) in override.entries)
      key: mergeConfigurationValues(base[key], value),
  });
}
