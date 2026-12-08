import '../configuration/settings_search_metadata.dart';

enum SettingsSearchMatchKind {
  description,
  partialKeyWords,
  contiguousKeyId,
  allKeyWords,
  exactId,
}

class SettingsSearchMatch {
  const SettingsSearchMatch(this.key, this.kind, this.keyWordScore, this.order);

  final String key;
  final SettingsSearchMatchKind kind;
  final int keyWordScore;
  final int order;
}

String normalizeSettingsSearchQuery(String query) => query
    .replaceAll(RegExp(r'[":]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

List<SettingsSearchMatch> searchSettings(Iterable<String> keys, String query) {
  final normalizedQuery = normalizeSettingsSearchQuery(query);
  final queryWords = normalizedQuery
      .toLowerCase()
      .split(' ')
      .where((word) => word.isNotEmpty)
      .toSet()
      .toList(growable: false);
  if (queryWords.isEmpty) {
    return [
      for (final (order, key) in keys.toSet().indexed)
        SettingsSearchMatch(key, SettingsSearchMatchKind.description, 0, order),
    ];
  }

  final queryId = _alphaNumeric(normalizedQuery);
  final matches = <SettingsSearchMatch>[];
  final seen = <String>{};
  var order = 0;
  for (final key in keys) {
    if (!seen.add(key)) continue;
    final label = _settingKeyLabel(key);
    final keyWordScore = queryWords.where(label.contains).length;
    final description = settingsSearchMetadata(key)?.toLowerCase() ?? '';
    final descriptionMatches =
        queryWords.every((word) => description.contains(word));
    final exactId = key.toLowerCase() == normalizedQuery.toLowerCase();
    final allKeyWords = keyWordScore == queryWords.length;
    final contiguousId =
        queryId.isNotEmpty && _alphaNumeric(key).contains(queryId);
    final partialKeyWords =
        keyWordScore >= 2 || queryWords.length == 1 && keyWordScore == 1;

    final kind = exactId
        ? SettingsSearchMatchKind.exactId
        : allKeyWords
            ? SettingsSearchMatchKind.allKeyWords
            : contiguousId
                ? SettingsSearchMatchKind.contiguousKeyId
                : partialKeyWords
                    ? SettingsSearchMatchKind.partialKeyWords
                    : descriptionMatches
                        ? SettingsSearchMatchKind.description
                        : null;
    if (kind != null) {
      matches.add(SettingsSearchMatch(key, kind, keyWordScore, order));
    }
    order++;
  }

  matches.sort((a, b) {
    final byKind = b.kind.index.compareTo(a.kind.index);
    if (byKind != 0) return byKind;
    if (a.kind == SettingsSearchMatchKind.partialKeyWords &&
        a.keyWordScore != b.keyWordScore) {
      return b.keyWordScore.compareTo(a.keyWordScore);
    }
    return a.order.compareTo(b.order);
  });
  return matches;
}

String _settingKeyLabel(String key) => key
    .replaceAll(RegExp(r'[-._]'), ' ')
    .replaceAllMapped(RegExp(r'([a-z]+)([A-Z])'),
        (match) => '${match.group(1)} ${match.group(2)}')
    .replaceAllMapped(RegExp(r'([A-Za-z]+)(\d+)'),
        (match) => '${match.group(1)} ${match.group(2)}')
    .replaceAllMapped(RegExp(r'(\d+)([A-Za-z]+)'),
        (match) => '${match.group(1)} ${match.group(2)}')
    .toLowerCase();

String _alphaNumeric(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
