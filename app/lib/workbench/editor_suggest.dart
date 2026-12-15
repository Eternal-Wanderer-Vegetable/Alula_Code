import '../bridge/alula_core.dart';
import 'tree_fuzzy_score.dart';

enum SuggestTextContext { other, comments, strings }

enum SuggestWordScope { off, current, matching, all }

class SuggestCandidate {
  const SuggestCandidate({
    required this.label,
    required this.insertText,
    required this.source,
    this.detail,
    this.filterText,
    this.sortText,
    this.kind = 1,
    this.preselect = false,
    this.isLsp = false,
    this.deprecated = false,
    this.isSnippet = false,
    this.metadata = const {},
    this.wordStart,
    this.typeScript,
  });

  factory SuggestCandidate.lsp(LspCompletionCandidate candidate) {
    final metadata = candidate.metadata;
    final kind = metadata['kind'];
    String? string(String key) =>
        metadata[key] is String ? metadata[key] as String : null;
    return SuggestCandidate(
      label: candidate.label,
      insertText: candidate.insertText,
      source: 'LSP',
      isLsp: true,
      detail: string('detail'),
      filterText: string('filterText'),
      sortText: string('sortText'),
      kind: kind is int ? kind : 1,
      preselect: metadata['preselect'] == true,
      deprecated: metadata['deprecated'] == true ||
          (metadata['tags'] is List && (metadata['tags'] as List).contains(1)),
      isSnippet: metadata['insertTextFormat'] == 2,
      metadata: metadata,
    );
  }

  factory SuggestCandidate.typeScript(TypeScriptCompletionEntry entry) =>
      SuggestCandidate(
        label: entry.name,
        insertText: entry.insertText,
        source: entry.source,
        kind: entry.kind,
        isSnippet: entry.snippet,
        detail: entry.metadata['detail'] as String?,
        sortText: entry.metadata['sortText'] as String?,
        filterText: entry.metadata['filterText'] as String?,
        preselect: entry.metadata['preselect'] == true,
        deprecated: entry.metadata['deprecated'] == true,
        metadata: entry.metadata,
        typeScript: entry,
      );

  final String label;
  final String insertText;
  final String source;
  final String? detail;
  final String? filterText;
  final String? sortText;
  final int kind;
  final bool preselect;
  final bool isLsp;
  final bool deprecated;
  final bool isSnippet;
  final Map<String, Object?> metadata;
  final int? wordStart;
  final TypeScriptCompletionEntry? typeScript;
}

/// Preserve native resolve metadata when Emmet offers the very same snippet.
/// A label alone is insufficient. Different replacement ranges are distinct.
Iterable<SuggestCandidate> mergeEmmetSuggestions(
  Iterable<SuggestCandidate> native,
  List<SuggestCandidate> emmet,
) sync* {
  final seen = <(String, String, int, int, int, int)>{};
  (String, String, int, int, int, int)? key(SuggestCandidate item) {
    if (!item.isSnippet) return null;
    if (item.metadata['textEdit']
        case {
          'newText': final String text,
          'range': {
            'start': {'line': final int a, 'character': final int b},
            'end': {'line': final int c, 'character': final int d},
          }
        }) {
      return (item.label, text, a, b, c, d);
    }
    return null;
  }

  for (final item in native) {
    if (emmet.isNotEmpty) {
      final edit = key(item);
      if (edit != null) seen.add(edit);
    }
    yield item;
  }
  for (final item in emmet) {
    final edit = key(item);
    if (edit == null || seen.add(edit)) yield item;
  }
}

class SuggestOptions {
  SuggestOptions.fromConfiguration(Object? Function(String) read)
      : triggerCharacters = read('editor.suggestOnTriggerCharacters') != false,
        quickSuggestions = read('editor.quickSuggestions'),
        quickDelay = _milliseconds(read('editor.quickSuggestionsDelay')),
        snippets = read('editor.snippetSuggestions') as String? ?? 'inline',
        words = switch (read('editor.wordBasedSuggestions')) {
          'off' => SuggestWordScope.off,
          'currentDocument' => SuggestWordScope.current,
          'allDocuments' => SuggestWordScope.all,
          _ => SuggestWordScope.matching,
        },
        hideDeprecated = read('editor.suggest.showDeprecated') == false,
        showDetails = read('editor.suggest.showInlineDetails') != false,
        matchOnWordStartOnly =
            read('editor.suggest.matchOnWordStartOnly') != false,
        filterGraceful = read('editor.suggest.filterGraceful') != false,
        selectionMode =
            read('editor.suggest.selectionMode') as String? ?? 'always',
        hiddenKinds = {
          for (final entry in _kindSettings.entries)
            if (read('editor.suggest.show${entry.value}') == false) entry.key,
        };

  static Duration _milliseconds(Object? value) =>
      Duration(milliseconds: value is int ? value.clamp(0, 2000).toInt() : 10);

  final bool triggerCharacters;
  final Object? quickSuggestions;
  final Duration quickDelay;
  final String snippets;
  final SuggestWordScope words;
  final bool hideDeprecated;
  final bool showDetails;
  final bool matchOnWordStartOnly;
  final bool filterGraceful;
  final String selectionMode;
  final Set<int> hiddenKinds;

  bool get allowsSnippets => snippets != 'none' && !hiddenKinds.contains(15);

  bool get allowsDocumentWords =>
      words != SuggestWordScope.off && !hiddenKinds.contains(1);

  bool quickFor(SuggestTextContext context) {
    final value = quickSuggestions is Map
        ? (quickSuggestions as Map)[context.name]
        : quickSuggestions;
    return value == true ||
        value == 'on' ||
        value == 'offWhenInlineCompletions' ||
        (value == null && context == SuggestTextContext.other);
  }

  bool allows(SuggestCandidate candidate) =>
      !hiddenKinds.contains(candidate.kind) &&
      (candidate.kind != 15 || allowsSnippets) &&
      (!hideDeprecated || !candidate.deprecated);

  bool selectsOn(CompletionTriggerKind trigger, {required bool manual}) {
    if (manual) return true;
    return switch (selectionMode) {
      'never' => false,
      'whenTriggerCharacter' => trigger == CompletionTriggerKind.character,
      'whenQuickSuggestion' => trigger != CompletionTriggerKind.character,
      _ => true,
    };
  }
}

const _kindSettings = {
  1: 'Words',
  2: 'Methods',
  3: 'Functions',
  4: 'Constructors',
  5: 'Fields',
  6: 'Variables',
  7: 'Classes',
  8: 'Interfaces',
  9: 'Modules',
  10: 'Properties',
  11: 'Units',
  12: 'Values',
  13: 'Enums',
  14: 'Keywords',
  15: 'Snippets',
  16: 'Colors',
  17: 'Files',
  18: 'References',
  19: 'Folders',
  20: 'EnumMembers',
  21: 'Constants',
  22: 'Structs',
  23: 'Events',
  24: 'Operators',
  25: 'TypeParameters',
};

typedef SuggestRows = ({List<SuggestCandidate> items, int selected});

int _compareLabel(SuggestCandidate left, SuggestCandidate right) {
  final a = left.sortText?.toLowerCase();
  final b = right.sortText?.toLowerCase();
  if (a != null && a.isNotEmpty && b != null && b.isNotEmpty) {
    final order = a.compareTo(b);
    if (order != 0) return order;
  }
  final order = left.label.compareTo(right.label);
  return order == 0 ? left.kind.compareTo(right.kind) : order;
}

final _wordCharacter = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

bool _isMatchStart(String value, int offset) {
  if (offset == 0) return true;
  final before =
      splitsUtf16SurrogatePair(value, offset - 1) ? offset - 2 : offset - 1;
  final after =
      splitsUtf16SurrogatePair(value, offset + 1) ? offset + 2 : offset + 1;
  final previous = value.substring(before, offset);
  final current = value.substring(offset, after);
  return !_wordCharacter.hasMatch(previous) ||
      (current.toLowerCase() != current && previous.toLowerCase() == previous);
}

int? _score(String query, String value, SuggestOptions options) {
  if (query.isEmpty) return 0;
  int? match(String term) {
    final result = treeFuzzyScore(term, value);
    if (result == null ||
        (options.matchOnWordStartOnly &&
            !_isMatchStart(value, result.matchesInSource(value).first.start))) {
      return null;
    }
    return result.score;
  }

  final direct = match(query);
  if (!options.filterGraceful || query.length < 3) return direct;
  var best = direct;
  final limit = query.length < 7 ? query.length - 1 : 6;
  for (var index = 1; index < limit; index++) {
    if (query[index] == query[index + 1] ||
        splitsUtf16SurrogatePair(query, index) ||
        splitsUtf16SurrogatePair(query, index + 1) ||
        splitsUtf16SurrogatePair(query, index + 2)) {
      continue;
    }
    final swapped =
        query.replaceRange(index, index + 2, query[index + 1] + query[index]);
    final score = match(swapped);
    if (score != null && (best == null || score - 3 > best)) best = score - 3;
  }
  return best;
}

/// Filter the published provider batch without losing duplicate labels or the
/// original candidate metadata. Stable tie-breaking keeps selection predictable.
SuggestRows rankSuggestions(
  Iterable<SuggestCandidate> candidates,
  String query,
  SuggestOptions options, {
  required bool selectInitial,
  String? wordQuery,
}) {
  final ranked = <({int sequence, int score, SuggestCandidate item})>[];
  for (final (index, item) in candidates.indexed) {
    if (!options.allows(item)) continue;
    final term = item.wordStart == null ? query : wordQuery ?? query;
    final score = _score(term, item.filterText ?? item.label, options);
    if (score != null) ranked.add((sequence: index, score: score, item: item));
  }
  ranked.sort((left, right) {
    if (left.item.kind != right.item.kind &&
        (left.item.kind == 15 || right.item.kind == 15)) {
      final snippet = left.item.kind == 15 ? -1 : 1;
      if (options.snippets == 'top') return snippet;
      if (options.snippets == 'bottom') return -snippet;
    }
    final score = right.score.compareTo(left.score);
    if (score != 0) return score;
    final order = _compareLabel(left.item, right.item);
    return order == 0 ? left.sequence.compareTo(right.sequence) : order;
  });
  final visible = ranked.take(100).toList(growable: false);
  final items = visible.map((entry) => entry.item).toList(growable: false);
  final topScore = visible.firstOrNull?.score;
  final preselect = visible
      .takeWhile((entry) => entry.score == topScore)
      .toList(growable: false)
      .indexWhere((entry) => entry.item.preselect);
  return (
    items: items,
    selected:
        items.isEmpty || !selectInitial ? -1 : (preselect < 0 ? 0 : preselect),
  );
}

final _wordTail = RegExp(r'[\p{L}\p{N}\p{M}_]+$', unicode: true);

({int start, String prefix}) suggestionPrefix(String input, int caret) {
  final leading = input.substring(0, caret);
  final word = _wordTail.firstMatch(leading);
  return (start: word?.start ?? caret, prefix: word?.group(0) ?? '');
}
