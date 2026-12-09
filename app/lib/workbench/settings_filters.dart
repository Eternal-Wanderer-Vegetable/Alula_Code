import '../configuration/configuration_layers.dart';
import '../configuration/settings_metadata.dart';
import 'settings_categories.dart';
import 'settings_filter_metadata.dart';
import 'settings_search.dart';

enum _Filter { tag, id, extension, feature, language }

class SettingsFilterToken {
  const SettingsFilterToken._(
      this.label, this.start, this.end, this._kind, this._values);
  final String label;
  final int start;
  final int end;
  final _Filter _kind;
  final List<String> _values;
}

final _filterPattern = RegExp(
  r'(?<!\S)@(?:(tag|id|ext|feature|lang):(?:"([^"]*)"|([^"\s]\S*))?|(modified|hasPolicy|stable|override:agentsWindow)(?!\S))',
);

class SettingsFilterQuery {
  SettingsFilterQuery(String input) {
    final textParts = <String>[];
    var offset = 0;
    for (final match in _filterPattern.allMatches(input)) {
      textParts.add(input.substring(offset, match.start));
      offset = match.end;
      final kind = switch (match[1]) {
        'id' => _Filter.id,
        'ext' => _Filter.extension,
        'feature' => _Filter.feature,
        'lang' => _Filter.language,
        _ => _Filter.tag,
      };
      final raw = match[2] ?? match[3] ?? match[4] ?? '';
      final values = (kind == _Filter.tag ? [raw] : raw.split(','))
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
      if (values.isNotEmpty) {
        _tokens.add(SettingsFilterToken._(
            match[0]!, match.start, match.end, kind, values));
      }
    }
    textParts.add(input.substring(offset));
    final text = textParts.join(' ').trim();
    _text = text == '@' ? '' : text;
  }

  final _tokens = <SettingsFilterToken>[];
  late final String _text;
  List<SettingsFilterToken> get tokens => _tokens;
  String get text => _text;
  late final bool isActive =
      _tokens.isNotEmpty || normalizeSettingsSearchQuery(text).isNotEmpty;

  Iterable<String> _values(_Filter kind) => _tokens
      .where((token) => token._kind == kind)
      .expand((token) => token._values);

  String? get language => _values(_Filter.language).firstOrNull;

  Iterable<String> matchingKeys(
    Iterable<String> keys,
    ConfigurationLayers layers,
    ConfigurationLayer target,
  ) {
    final language = this.language;
    if (language != null && !settingsFilterLanguages.contains(language)) {
      return const [];
    }
    final ids = _values(_Filter.id).toSet();
    final owners =
        _values(_Filter.extension).map((id) => id.toLowerCase()).toSet();
    final features = _values(_Filter.feature).toSet();
    final featurePatterns = _settingsFeaturePatterns.entries
        .where((entry) => features.contains(entry.key))
        .expand((entry) => entry.value)
        .toList(growable: false);
    final tags = _values(_Filter.tag).toSet();
    final managed = tags.remove('hasPolicy');
    final modified = tags.remove('modified');
    final stable = tags.remove('stable');
    if (tags.remove('override:agentsWindow') || tags.remove('expassigned')) {
      // These tags depend on an Agents window or an active experiment assignment.
      return const [];
    }
    final configured = modified
        ? layers.configuredKeys(target, languageId: language)
        : const <String>{};

    return keys.where((key) {
      if (language != null &&
          settingSchema(key)['scope'] != 'language-overridable') {
        return false;
      }
      if (ids.isNotEmpty &&
          !ids.contains(key) &&
          !ids.any((id) =>
              id.endsWith('*') &&
              key.startsWith(id.substring(0, id.length - 1)))) {
        return false;
      }
      final extension = settingsFilterOwner(key);
      if (owners.isNotEmpty && !owners.contains(extension)) return false;
      if (features.isNotEmpty &&
          (extension != null ||
              !featurePatterns.any((pattern) => pattern.hasMatch(key)))) {
        return false;
      }
      final registeredTags = settingsFilterTags(key);
      if (!tags.every(registeredTags.contains)) return false;
      if (stable &&
          (registeredTags.contains('preview') ||
              registeredTags.contains('experimental'))) {
        return false;
      }
      if (modified && !configured.contains(key)) return false;
      final hasPolicy =
          (modified || managed) && layers.readPolicy?.call(key) != null;
      return (!modified || !hasPolicy) && (!managed || hasPolicy);
    });
  }
}

// Include the in-scope Chat keys from the pinned layout.
// The Issue Reporter category is web-only.
final _settingsFeaturePatterns = <String, List<RegExp>>{
  'chat': [
    RegExp(
        r'^accessibility\.signals\.(chatUserActionRequired|chatResponseReceived)$'),
  ],
  for (final category in settingsCategories
      .singleWhere((group) => group.id == 'features')
      .children)
    (category.id == 'merge' ? 'mergeEditor' : category.id): [
      for (final pattern in category.patterns)
        RegExp('^${pattern.split('*').map(RegExp.escape).join('.*')}\$',
            caseSensitive: false),
    ],
};

const _suggestedTags = [
  'notebookLayout',
  'notebookOutputLayout',
  'requireTrustedWorkspace',
  'workspaceTrust',
  'sync',
  'usesOnlineServices',
  'telemetry',
  'accessibility',
  'preview',
  'experimental',
  'expassigned',
  'agentMerge',
  'chatPermissions',
  'advanced',
];

const _suggestedFeatures = [
  'scm',
  'explorer',
  'search',
  'debug',
  'extensions',
  'terminal',
  'task',
  'problems',
  'output',
  'comments',
  'remote',
  'timeline',
  'notebook',
  'chat',
];

List<String> settingsFilterSuggestions(String prefix, Set<String> existing) {
  final options = switch (prefix) {
    _ when prefix.startsWith('@lang:') => [
        for (final language in settingsFilterLanguages) '@lang:$language ',
      ],
    _ when prefix.startsWith('@ext:') => [
        for (final owner in settingsFilterOwners) '@ext:$owner ',
      ],
    _ => [
        '@modified ',
        for (final tag in _suggestedTags) '@tag:$tag ',
        '@id:',
        '@ext:',
        for (final feature in _suggestedFeatures) '@feature:$feature ',
        '@hasPolicy ',
        '@lang:',
        '@stable ',
      ],
  };
  return [
    for (final option in options)
      if (option.toLowerCase().startsWith(prefix.toLowerCase()) &&
          !existing.contains(option.trimRight()))
        option,
  ];
}
