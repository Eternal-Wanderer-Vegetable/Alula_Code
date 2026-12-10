import '../configuration/settings_metadata.dart';

const applySettingsToAllProfilesKey = 'workbench.settings.applyToAllProfiles';

bool canShareProfileSetting(String key) =>
    switch (settingSchema(key)['scope']) {
      'application' || 'application-machine' => false,
      _ => true,
    };

Set<String> sharedProfileSettingKeys(Map<String, Object?> defaults) =>
    switch (defaults[applySettingsToAllProfilesKey]) {
      final List<Object?> keys => keys.whereType<String>().toSet(),
      _ => const {},
    };

/// Selects the default profile's shared keys and the active profile's other
/// user keys. Workspace, folder and policy precedence are resolved afterwards.
Map<String, Object?> resolveProfileSettings(
  Map<String, Object?> local,
  Map<String, Object?> defaults,
  Set<String> shared,
) {
  bool fromDefault(String key) =>
      key == applySettingsToAllProfilesKey || shared.contains(key);
  return {
    for (final MapEntry(:key, :value) in local.entries)
      if (!fromDefault(key)) key: value,
    for (final MapEntry(:key, :value) in defaults.entries)
      if (fromDefault(key)) key: value,
  };
}
