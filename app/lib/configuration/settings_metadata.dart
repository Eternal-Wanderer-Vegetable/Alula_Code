part 'settings_metadata.g.dart';

/// Schema metadata projected from the pinned desktop settings registry.
Map<String, Object?> settingSchema(String key) =>
    _settingsMetadata[key] ?? const {};
