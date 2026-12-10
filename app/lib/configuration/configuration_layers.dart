import 'configuration_defaults.dart';
import 'configuration_policy.dart';
import 'restricted_settings.g.dart';
import 'settings_metadata.dart';

enum ConfigurationLayer { defaults, user, workspace, folder, policy }

typedef ConfigurationInspection = ({
  Object? value,
  Map<ConfigurationLayer, Object?> layerValues,
  ConfigurationLayer? source,
  ConfigurationPolicy? policy,
  String? lockReason,
});

typedef SharedUserOverrides = ({
  Set<String> keys,
  Map<String, Object?> settings,
});

typedef _LanguageValue = ({Object? value, ConfigurationLayer source});

final _overrideKey = RegExp(r'^(?:\[[^\]]+\])+$');
final _overrideIdentifier = RegExp(r'\[([^\]]+)\]');

/// Resolves exact setting keys against the layers selected by the caller.
/// Pass the folder settings only when that folder applies to the query.
class ConfigurationLayers {
  const ConfigurationLayers({
    this.defaults,
    this.user = const {},
    this.workspace = const {},
    this.folder = const {},
    this.workspaceTrusted = true,
    this.readPolicy,
    this.sharedUserOverrides,
  });

  final ConfigurationDefaults? defaults;
  final Map<String, Object?> user;
  final Map<String, Object?> workspace;
  final Map<String, Object?> folder;
  final bool workspaceTrusted;
  final ConfigurationPolicyReader? readPolicy;

  /// Language blocks in the default profile retain their own ordering.
  final SharedUserOverrides? sharedUserOverrides;

  /// Whether a setting from the pinned catalog can contribute at this layer.
  static bool appliesTo(String key, ConfigurationLayer layer) {
    if (layer != ConfigurationLayer.workspace &&
        layer != ConfigurationLayer.folder) {
      return true;
    }
    return switch (_scope(key)) {
      'application' || 'application-machine' || 'machine' => false,
      'window' => layer == ConfigurationLayer.workspace,
      _ => true,
    };
  }

  static Object? _scope(String key) =>
      settingSchema(key)['scope'] ?? restrictedSettingScopes[key];

  bool _acceptsValue(String key, ConfigurationLayer layer) =>
      appliesTo(key, layer) &&
      (workspaceTrusted ||
          (layer != ConfigurationLayer.workspace &&
              layer != ConfigurationLayer.folder) ||
          !restrictedSettingScopes.containsKey(key));

  /// Effective keys in the selected target, including combined language blocks.
  Set<String> configuredKeys(ConfigurationLayer target, {String? languageId}) {
    final settings = switch (target) {
      ConfigurationLayer.user => user,
      ConfigurationLayer.workspace => workspace,
      ConfigurationLayer.folder => folder,
      _ => const <String, Object?>{},
    };
    if (languageId == null) {
      return settings.keys.where((key) => _acceptsValue(key, target)).toSet();
    }
    Iterable<String> overrideKeys(Map<String, Object?> values) sync* {
      for (final MapEntry(key: blockKey, value: block) in values.entries) {
        if (block is Map<String, Object?> &&
            _overrideKey.hasMatch(blockKey) &&
            _overrideIdentifier
                .allMatches(blockKey)
                .any((match) => match[1]!.trim() == languageId)) {
          yield* block.keys.where((key) => _acceptsValue(key, target));
        }
      }
    }

    final shared =
        target == ConfigurationLayer.user ? sharedUserOverrides : null;
    if (shared == null) return overrideKeys(settings).toSet();
    return {
      ...overrideKeys(settings).where((key) => !shared.keys.contains(key)),
      ...overrideKeys(shared.settings).where(shared.keys.contains),
    };
  }

  Object? getValue(String key, {String? languageId}) =>
      inspect(key, languageId: languageId).value;

  /// Returns immutable copies of the effective value and layer values.
  /// Membership in layerValues distinguishes an explicit null from absence.
  /// Source is the layer that contributed the final value or object overlay.
  /// A language override can supply that source without an ordinary layer value.
  ConfigurationInspection inspect(String key, {String? languageId}) {
    final catalog = defaults ?? ConfigurationDefaults.current;
    final setting = catalog.lookup(key);
    final scope = _scope(key);
    final layerValues = <ConfigurationLayer, Object?>{
      if (setting != null) ConfigurationLayer.defaults: setting.value,
      if (user.containsKey(key)) ConfigurationLayer.user: _freeze(user[key]),
      if (workspace.containsKey(key) &&
          _acceptsValue(key, ConfigurationLayer.workspace))
        ConfigurationLayer.workspace: _freeze(workspace[key]),
      if (folder.containsKey(key) &&
          _acceptsValue(key, ConfigurationLayer.folder))
        ConfigurationLayer.folder: _freeze(folder[key]),
    };
    Object? value;
    ConfigurationLayer? source;
    for (final MapEntry(key: layer, value: raw) in layerValues.entries) {
      value = mergeConfigurationValues(value, raw);
      source = layer;
    }
    if (languageId != null &&
        languageId.isNotEmpty &&
        scope == 'language-overridable') {
      final override = _languageValue(key, languageId, catalog);
      if (override != null) {
        value = mergeConfigurationValues(value, override.value);
        source = override.source;
      }
    }
    var policy = readPolicy?.call(key);
    if (policy != null) {
      final managedValue = _freeze(policy.value)!;
      policy =
          (name: policy.name, location: policy.location, value: managedValue);
      layerValues[ConfigurationLayer.policy] = managedValue;
      value = managedValue;
      source = ConfigurationLayer.policy;
    }
    return (
      value: value,
      layerValues: Map<ConfigurationLayer, Object?>.unmodifiable(layerValues),
      source: source,
      policy: policy,
      lockReason: policy == null ? null : configurationPolicyLockReason(policy),
    );
  }

  _LanguageValue? _languageValue(
      String key, String languageId, ConfigurationDefaults catalog) {
    final shared = sharedUserOverrides;
    final layers = {
      ConfigurationLayer.defaults: {
        for (final key in catalog.keys)
          if (key.startsWith('[')) key: catalog.lookup(key)?.value,
      },
      ConfigurationLayer.user:
          shared != null && shared.keys.contains(key) ? shared.settings : user,
      ConfigurationLayer.workspace: workspace,
      ConfigurationLayer.folder: folder,
    };
    final groups = <String, _LanguageValue?>{};
    for (final MapEntry(key: layer, value: settings) in layers.entries) {
      for (final MapEntry(key: blockKey, value: block) in settings.entries) {
        if (block is! Map<String, Object?> ||
            !_overrideKey.hasMatch(blockKey)) {
          continue;
        }
        final identifiers = _overrideIdentifier
            .allMatches(blockKey)
            .map((match) => match[1]!.trim())
            .where((id) => id.isNotEmpty)
            .toSet();
        if (!identifiers.contains(languageId)) continue;

        // Keep the first position of each ordered language group, even when
        // that block first appears with settings other than the requested key.
        final group = identifiers.map((id) => '[$id]').join();
        if (block.containsKey(key) && _acceptsValue(key, layer)) {
          groups[group] = (
            value: mergeConfigurationValues(
                groups[group]?.value, _freeze(block[key])),
            source: layer,
          );
        } else {
          groups.putIfAbsent(group, () => null);
        }
      }
    }

    // Code - OSS applies the single-language group after matching combinations.
    final single = groups.remove('[$languageId]');
    _LanguageValue? result;
    for (final contribution in [...groups.values, single].nonNulls) {
      result = (
        value: mergeConfigurationValues(result?.value, contribution.value),
        source: contribution.source,
      );
    }
    return result;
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
