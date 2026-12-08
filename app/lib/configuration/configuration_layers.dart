import 'configuration_defaults.dart';
import 'settings_metadata.dart';

enum ConfigurationLayer { defaults, user, workspace, folder }

typedef ConfigurationInspection = ({
  Object? value,
  Map<ConfigurationLayer, Object?> layerValues,
  ConfigurationLayer? source,
});

/// Resolves exact setting keys against the layers selected by the caller.
/// Pass the folder settings only when that folder applies to the query.
class ConfigurationLayers {
  const ConfigurationLayers({
    this.defaults,
    this.user = const {},
    this.workspace = const {},
    this.folder = const {},
  });

  final ConfigurationDefaults? defaults;
  final Map<String, Object?> user;
  final Map<String, Object?> workspace;
  final Map<String, Object?> folder;

  Object? getValue(String key) => inspect(key).value;

  /// Returns immutable copies of the effective value and each applicable layer.
  /// Membership in layerValues distinguishes an explicit null from absence.
  /// For merged objects, source is the highest layer that defines the key.
  ConfigurationInspection inspect(String key) {
    final setting = (defaults ?? ConfigurationDefaults.current).lookup(key);
    final scope = settingSchema(key)['scope'];
    final allowsWorkspace = switch (scope) {
      'application' || 'application-machine' || 'machine' => false,
      _ => true,
    };
    final allowsFolder = allowsWorkspace && scope != 'window';
    final layerValues = <ConfigurationLayer, Object?>{
      if (setting != null) ConfigurationLayer.defaults: setting.value,
      if (user.containsKey(key)) ConfigurationLayer.user: _freeze(user[key]),
      if (allowsWorkspace && workspace.containsKey(key))
        ConfigurationLayer.workspace: _freeze(workspace[key]),
      if (allowsFolder && folder.containsKey(key))
        ConfigurationLayer.folder: _freeze(folder[key]),
    };
    Object? value;
    ConfigurationLayer? source;
    for (final MapEntry(key: layer, value: raw) in layerValues.entries) {
      value = mergeConfigurationValues(value, raw);
      source = layer;
    }
    return (
      value: value,
      layerValues: Map<ConfigurationLayer, Object?>.unmodifiable(layerValues),
      source: source,
    );
  }
}

/// Detaches nested JSON values so later changes cannot affect an inspection.
Object? _freeze(Object? value) => switch (value) {
      Map<String, Object?>() => Map<String, Object?>.unmodifiable({
          for (final entry in value.entries) entry.key: _freeze(entry.value),
        }),
      List<Object?>() => List<Object?>.unmodifiable(value.map(_freeze)),
      _ => value,
    };
