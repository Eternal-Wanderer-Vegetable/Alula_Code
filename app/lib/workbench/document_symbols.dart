import 'package:intl4x/collation.dart';

import 'tree_fuzzy_score.dart';

/// A document symbol with a UTF-16 offset and one-based, inclusive line range.
class DocumentSymbolNode {
  DocumentSymbolNode({
    required this.kind,
    required this.name,
    required this.startUtf16,
    required this.line,
    required this.endLine,
    this.endUtf16,
    this.rangeStartUtf16,
    this.containerName,
    List<DocumentSymbolNode> children = const [],
  }) : children = List.unmodifiable(children);

  final String kind;
  final String name;
  final String? containerName;
  final int startUtf16;
  // Older symbol payloads contain only a start and line range.
  final int? endUtf16;
  final int? rangeStartUtf16;
  final int line;
  final int endLine;
  final List<DocumentSymbolNode> children;

  /// Length-prefixing the kind keeps IDs unambiguous even with ':' in names.
  String get id => '$startUtf16:${kind.length}:$kind:$name';
}

enum DocumentSymbolSort { position, name, kind }

/// Builds a tree without changing [raw]. Invalid rows are omitted.
///
/// More than 10,000 input rows throws [ArgumentError], including invalid rows.
/// A parent must precede its child in UTF-16 position and contain its inclusive
/// line range. Equal ranges and equal starts cannot establish parentage. When
/// several parents qualify, the latest preceding symbol wins.
List<DocumentSymbolNode> buildDocumentSymbolTree(
  List<Map<String, Object?>> raw,
) {
  if (raw.length > 10000) {
    throw ArgumentError.value(
      raw.length,
      'raw.length',
      'Document symbol input exceeds the 10000 row limit',
    );
  }
  final symbols = <DocumentSymbolNode>[];
  for (final row in raw) {
    final kind = row['kind'];
    final name = row['name'];
    final start = row['start_utf16'];
    final end = row['end_utf16'];
    final line = row['line'];
    final endLine = row['end_line'];
    if (kind is! String ||
        kind.trim().isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        start is! int ||
        start < 0 ||
        line is! int ||
        line < 1 ||
        endLine is! int ||
        endLine < line) {
      continue;
    }
    symbols.add(DocumentSymbolNode(
      kind: kind,
      name: name,
      startUtf16: start,
      endUtf16: end is int && end >= start ? end : null,
      line: line,
      endLine: endLine,
    ));
  }
  symbols.sort(_comparePosition);
  final childIndices = List.generate(symbols.length, (_) => <int>[]);
  final rootIndices = <int>[];
  for (var index = 0; index < symbols.length; index++) {
    final child = symbols[index];
    int? parentIndex;
    for (var previous = index - 1; previous >= 0; previous--) {
      final parent = symbols[previous];
      if (parent.startUtf16 < child.startUtf16 &&
          parent.line <= child.line &&
          parent.endLine >= child.endLine &&
          (parent.line != child.line || parent.endLine != child.endLine)) {
        parentIndex = previous;
        break;
      }
    }
    if (parentIndex == null) {
      rootIndices.add(index);
    } else {
      childIndices[parentIndex].add(index);
    }
  }
  // Construct from the leaves, avoiding recursion even at the input cap.
  final built = List<DocumentSymbolNode?>.filled(symbols.length, null);
  for (var index = symbols.length - 1; index >= 0; index--) {
    final symbol = symbols[index];
    built[index] = DocumentSymbolNode(
      kind: symbol.kind,
      name: symbol.name,
      startUtf16: symbol.startUtf16,
      endUtf16: symbol.endUtf16,
      line: symbol.line,
      endLine: symbol.endLine,
      children: [for (final child in childIndices[index]) built[child]!],
    );
  }
  return [for (final index in rootIndices) built[index]!];
}

/// Preorder display rows, sorting each sibling group independently.
///
/// A name query retains matches and their ancestors and ignores collapse state.
/// [matchesName] supplies an alternate matcher to the default substring query.
List<({DocumentSymbolNode symbol, int depth})> projectDocumentSymbols(
  List<DocumentSymbolNode> roots, {
  String query = '',
  bool Function(String)? matchesName,
  DocumentSymbolSort sort = DocumentSymbolSort.position,
  Set<String> collapsed = const {},
}) {
  final needle = query.trim().toLowerCase();
  Set<DocumentSymbolNode>? included;
  if (matchesName != null || needle.isNotEmpty) {
    included = <DocumentSymbolNode>{};
    final pending = <({DocumentSymbolNode symbol, DocumentSymbolNode? parent})>[
      for (final root in roots) (symbol: root, parent: null),
    ];
    final visited =
        <({DocumentSymbolNode symbol, DocumentSymbolNode? parent})>[];
    while (pending.isNotEmpty) {
      final entry = pending.removeLast();
      visited.add(entry);
      for (final child in entry.symbol.children) {
        pending.add((symbol: child, parent: entry.symbol));
      }
    }
    // Reverse preorder visits every descendant before its ancestors.
    for (final entry in visited.reversed) {
      if (included.contains(entry.symbol) ||
          (matchesName?.call(entry.symbol.name) ??
              entry.symbol.name.toLowerCase().contains(needle))) {
        included.add(entry.symbol);
        if (entry.parent != null) included.add(entry.parent!);
      }
    }
  }

  final output = <({DocumentSymbolNode symbol, int depth})>[];
  final pending = <({DocumentSymbolNode symbol, int depth})>[];
  void pushSiblings(List<DocumentSymbolNode> siblings, int depth) {
    final ordered = siblings.toList()..sort((a, b) => _compare(a, b, sort));
    for (final symbol in ordered.reversed) {
      if (included == null || included.contains(symbol)) {
        pending.add((symbol: symbol, depth: depth));
      }
    }
  }

  pushSiblings(roots, 0);
  while (pending.isNotEmpty) {
    final entry = pending.removeLast();
    output.add(entry);
    if (included != null || !collapsed.contains(entry.symbol.id)) {
      pushSiblings(entry.symbol.children, entry.depth + 1);
    }
  }
  return output;
}

/// Returns the deepest symbol containing [line], independent of display state.
/// Ties at the same depth prefer the later UTF-16 start.
DocumentSymbolNode? documentSymbolAtLine(
  List<DocumentSymbolNode> roots,
  int line,
) {
  if (line < 1) return null;
  DocumentSymbolNode? found;
  var foundDepth = -1;
  final pending = <({DocumentSymbolNode symbol, int depth})>[
    for (final root in roots) (symbol: root, depth: 0),
  ];
  while (pending.isNotEmpty) {
    final entry = pending.removeLast();
    final symbol = entry.symbol;
    if (line < symbol.line || line > symbol.endLine) continue;
    if (entry.depth > foundDepth ||
        (entry.depth == foundDepth &&
            (found == null || symbol.startUtf16 > found.startUtf16))) {
      found = symbol;
      foundDepth = entry.depth;
    }
    for (final child in symbol.children) {
      pending.add((symbol: child, depth: entry.depth + 1));
    }
  }
  return found;
}

/// Returns the inclusive ancestor chain containing [line], from root to the
/// deepest symbol. Ties match [documentSymbolAtLine]: deeper nodes win, then
/// the later UTF-16 start at the same depth.
List<DocumentSymbolNode> documentSymbolPathAtLine(
  List<DocumentSymbolNode> roots,
  int line,
) {
  if (line < 1) return const [];
  final pending = <_SymbolPathEntry>[];
  for (final root in roots) {
    if (line >= root.line && line <= root.endLine) {
      pending.add(_SymbolPathEntry(root, 0, null));
    }
  }
  _SymbolPathEntry? found;
  while (pending.isNotEmpty) {
    final entry = pending.removeLast();
    final symbol = entry.symbol;
    if (found == null ||
        entry.depth > found.depth ||
        (entry.depth == found.depth &&
            symbol.startUtf16 > found.symbol.startUtf16)) {
      found = entry;
    }
    for (final child in symbol.children) {
      if (line >= child.line && line <= child.endLine) {
        pending.add(_SymbolPathEntry(child, entry.depth + 1, entry));
      }
    }
  }
  if (found == null) return const [];
  final path = <DocumentSymbolNode>[];
  _SymbolPathEntry? entry = found;
  while (entry != null) {
    path.add(entry.symbol);
    entry = entry.parent;
  }
  return path.reversed.toList(growable: false);
}

class _SymbolPathEntry {
  const _SymbolPathEntry(this.symbol, this.depth, this.parent);

  final DocumentSymbolNode symbol;
  final int depth;
  final _SymbolPathEntry? parent;
}

int _comparePosition(DocumentSymbolNode a, DocumentSymbolNode b) {
  var result = a.startUtf16.compareTo(b.startUtf16);
  if (result != 0) return result;
  result = a.line.compareTo(b.line);
  if (result != 0) return result;
  result = b.endLine.compareTo(a.endLine);
  if (result != 0) return result;
  result = a.kind.compareTo(b.kind);
  return result != 0 ? result : a.name.compareTo(b.name);
}

// Matches the numeric locale collation used for the reference symbol labels.
final Collation _documentSymbolNameCollation = Collation(numeric: true);

const _documentSymbolKindOrder = {
  'file': 0,
  'module': 1,
  'mod': 1,
  'namespace': 2,
  'package': 3,
  'class': 4,
  'method': 5,
  'property': 6,
  'field': 7,
  'constructor': 8,
  'enum': 9,
  'interface': 10,
  'trait': 10,
  'function': 11,
  'variable': 12,
  'static': 12,
  'constant': 13,
  'const': 13,
  'string': 14,
  'number': 15,
  'boolean': 16,
  'array': 17,
  'object': 18,
  'key': 19,
  'null': 20,
  'enummember': 21,
  'struct': 22,
  'event': 23,
  'operator': 24,
  'typeparameter': 25,
};

int? breadcrumbSymbolKindRank(String kind) => _documentSymbolKindOrder[
      switch (kind.toLowerCase()) {
        'impl' => 'class',
        'macro' => 'function',
        'type' => 'typeparameter',
        final value => value,
      }
    ];

/// Orders a single picker level, preserving provider order for equal symbols.
List<DocumentSymbolNode> orderBreadcrumbSymbols(
  Iterable<DocumentSymbolNode> siblings,
  DocumentSymbolSort sort,
) {
  int compareRange(DocumentSymbolNode a, DocumentSymbolNode b) {
    final start = (a.rangeStartUtf16 ?? a.startUtf16)
        .compareTo(b.rangeStartUtf16 ?? b.startUtf16);
    return start != 0
        ? start
        : (a.endUtf16 ?? a.startUtf16).compareTo(b.endUtf16 ?? b.startUtf16);
  }

  final ordered = siblings.indexed.toList();
  ordered.sort((first, second) {
    final (ai, a) = first;
    final (bi, b) = second;
    final rank = switch (sort) {
      DocumentSymbolSort.position => compareRange(a, b),
      DocumentSymbolSort.name => _documentSymbolNameCollation.compare(a.name, b.name),
      DocumentSymbolSort.kind => (breadcrumbSymbolKindRank(a.kind) ?? 26)
          .compareTo(breadcrumbSymbolKindRank(b.kind) ?? 26),
    };
    if (rank != 0) return rank;
    final tie = sort == DocumentSymbolSort.name
        ? compareRange(a, b)
        : _documentSymbolNameCollation.compare(a.name, b.name);
    return tie != 0 ? tie : ai.compareTo(bi);
  });
  return [for (final (_, symbol) in ordered) symbol];
}

int _compare(
  DocumentSymbolNode a,
  DocumentSymbolNode b,
  DocumentSymbolSort sort,
) {
  if (sort == DocumentSymbolSort.position) {
    final position = (a.rangeStartUtf16 ?? a.startUtf16)
        .compareTo(b.rangeStartUtf16 ?? b.startUtf16);
    if (position != 0) return position;
  }
  if (sort == DocumentSymbolSort.kind) {
    const unrecognizedKind = 26;
    final firstKind = a.kind.toLowerCase();
    final secondKind = b.kind.toLowerCase();
    final first = _documentSymbolKindOrder[firstKind] ?? unrecognizedKind;
    final second = _documentSymbolKindOrder[secondKind] ?? unrecognizedKind;
    final rank = first.compareTo(second);
    if (rank != 0) return rank;
    if (first == unrecognizedKind) {
      final kind = firstKind.compareTo(secondKind);
      if (kind != 0) return kind;
    }
  }
  final name = _documentSymbolNameCollation.compare(a.name, b.name);
  return name != 0 ? name : _comparePosition(a, b);
}

typedef DocumentSymbolMatch = ({
  int score,
  TreeFuzzyScore name,
  List<({int start, int end})> containerRanges,
});

/// Matches a picker query against a symbol name and its enclosing symbol.
class DocumentSymbolQuery {
  DocumentSymbolQuery(String query)
      : _wholePattern = _normalize(query),
        _terms = query
            .split(' ')
            .map(_normalize)
            .where((term) => term.isNotEmpty)
            .toList(growable: false);

  static final _ignored = RegExp(r'[*…\s"]');
  final String _wholePattern;
  final List<String> _terms;

  static String _normalize(String value) {
    final normalized = value.replaceAll(_ignored, '');
    return normalized.length > 1 && normalized.endsWith('#')
        ? normalized.substring(0, normalized.length - 1)
        : normalized;
  }

  DocumentSymbolMatch? match(String name, String? container) {
    final whole = treeFuzzyScore(_wholePattern, name);
    if (whole != null) {
      return (score: whole.score, name: whole, containerRanges: const []);
    }
    if (_terms.length < 2 || container == null) return null;

    final nameMatch = treeFuzzyScore(_terms.first, name);
    if (nameMatch == null) return null;
    var score = nameMatch.score;
    // Collect source units once even when several terms cover the same range.
    final covered = <int>{};
    for (final term in _terms.skip(1)) {
      final match = treeFuzzyScore(term, container);
      if (match == null) return null;
      score += match.score;
      for (final range in match.matchesInSource(container)) {
        for (var offset = range.start; offset < range.end; offset++) {
          covered.add(offset);
        }
      }
    }
    final ranges = <({int start, int end})>[];
    for (final offset in covered.toList()..sort()) {
      if (ranges.isNotEmpty && ranges.last.end == offset) {
        ranges[ranges.length - 1] = (start: ranges.last.start, end: offset + 1);
      } else {
        ranges.add((start: offset, end: offset + 1));
      }
    }
    return (score: score, name: nameMatch, containerRanges: ranges);
  }
}

/// The immediate enclosing symbol name for each non-root node.
Map<DocumentSymbolNode, String> documentSymbolContainers(
    List<DocumentSymbolNode> roots) {
  final containers = <DocumentSymbolNode, String>{
    for (final root in roots)
      if (root.containerName case final container?) root: container,
  };
  final pending = roots.toList();
  while (pending.isNotEmpty) {
    final parent = pending.removeLast();
    for (final child in parent.children) {
      containers[child] = parent.name;
      pending.add(child);
    }
  }
  return containers;
}
