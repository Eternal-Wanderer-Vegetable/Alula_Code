import 'document_symbols.dart';

typedef DocumentSymbolProblemRange = ({
  int startUtf16,
  int endUtf16,
  int severity,
});

class DocumentSymbolProblem {
  const DocumentSymbolProblem({
    required this.directCount,
    required this.severity,
  });

  final int directCount;
  final int severity;

  String? get countLabel {
    if (directCount == 0) return null;
    return directCount < 10 ? directCount.toString() : '+9';
  }
}

/// Associates each diagnostic with its first overlapping source branch and
/// gives its count to the deepest matching symbol. Ancestors retain severity.
Map<DocumentSymbolNode, DocumentSymbolProblem> buildDocumentSymbolProblems(
  List<DocumentSymbolNode> symbols,
  Iterable<DocumentSymbolProblemRange> markers,
) {
  final problems = <DocumentSymbolNode, DocumentSymbolProblem>{};
  for (final marker in markers) {
    if (marker.startUtf16 < 0 ||
        marker.endUtf16 < marker.startUtf16 ||
        (marker.severity != 1 && marker.severity != 2)) {
      continue;
    }

    var branches = symbols;
    DocumentSymbolNode? owner;
    while (branches.isNotEmpty) {
      final branch = _firstOverlappingSymbol(branches, marker);
      if (branch == null) break;
      final previous = problems[branch];
      problems[branch] = DocumentSymbolProblem(
        directCount: previous?.directCount ?? 0,
        severity: previous != null && previous.severity < marker.severity
            ? previous.severity
            : marker.severity,
      );
      owner = branch;
      branches = branch.children;
    }
    if (owner != null) {
      final problem = problems[owner]!;
      problems[owner] = DocumentSymbolProblem(
        directCount: problem.directCount + 1,
        severity: problem.severity,
      );
    }
  }
  return problems;
}

DocumentSymbolNode? _firstOverlappingSymbol(
  List<DocumentSymbolNode> symbols,
  DocumentSymbolProblemRange marker,
) {
  // Source-order sibling spans from the syntax provider do not overlap.
  // Older rows without an endpoint cannot own a precise diagnostic.
  var first = 0;
  var last = symbols.length;
  while (first < last) {
    final middle = (first + last) ~/ 2;
    final symbol = symbols[middle];
    final end = symbol.endUtf16 ?? symbol.startUtf16;
    if (end <= marker.startUtf16) {
      first = middle + 1;
    } else {
      last = middle;
    }
  }
  for (var index = first; index < symbols.length; index++) {
    final symbol = symbols[index];
    if (symbol.startUtf16 >= marker.endUtf16) break;
    final end = symbol.endUtf16;
    if (end != null && end > symbol.startUtf16 && end > marker.startUtf16) {
      return symbol;
    }
  }
  return null;
}
