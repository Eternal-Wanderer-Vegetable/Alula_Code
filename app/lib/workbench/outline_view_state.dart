import 'document_symbols.dart';

typedef OutlineResource = ({int workspace, Object document, bool provider});

typedef _ViewState = ({
  Set<_SymbolIdentity> collapsed,
  _SymbolIdentity? selected,
  _SymbolIdentity? focused,
});

/// View state only. Never caches provider snapshots or navigation offsets.
class OutlineViewStates {
  static const _capacity = 10;
  final _states = <OutlineResource, _ViewState>{};

  void remember(
    OutlineResource resource,
    List<DocumentSymbolNode> roots,
    Set<String> collapsed,
    String? selected,
    String? focused,
  ) {
    if (roots.isEmpty) return;
    final identities = _outlineIdentities(roots);
    _states.remove(resource);
    _states[resource] = (
      collapsed: {
        for (final id in collapsed)
          if (identities[id] case final identity?) identity,
      },
      selected: identities[selected],
      focused: identities[focused],
    );
    if (_states.length > _capacity) _states.remove(_states.keys.first);
  }

  ({Set<String> collapsed, String? selected, String? focused}) restore(
    OutlineResource resource,
    List<DocumentSymbolNode> roots,
  ) {
    final previous = _states.remove(resource);
    if (previous == null) {
      return (collapsed: {}, selected: null, focused: null);
    }
    _states[resource] = previous;
    final identities = _outlineIdentities(roots);
    String? selected;
    String? focused;
    final collapsed = <String>{};
    for (final MapEntry(:key, :value) in identities.entries) {
      if (previous.collapsed.contains(value)) collapsed.add(key);
      if (previous.selected == value) selected = key;
      if (previous.focused == value) focused = key;
    }
    return (collapsed: collapsed, selected: selected, focused: focused);
  }
}

Map<String, _SymbolIdentity> _outlineIdentities(
    List<DocumentSymbolNode> roots) {
  final identities = <String, _SymbolIdentity>{};
  final pending = <(List<DocumentSymbolNode>, _SymbolIdentity?)>[(roots, null)];
  while (pending.isNotEmpty) {
    final (siblings, parent) = pending.removeLast();
    final occurrences = <(String, String), int>{};
    for (final symbol in siblings) {
      final label = (symbol.kind, symbol.name);
      final ordinal =
          occurrences.update(label, (count) => count + 1, ifAbsent: () => 0);
      final identity = _SymbolIdentity(parent, label, ordinal);
      identities[symbol.id] = identity;
      if (symbol.children.isNotEmpty) pending.add((symbol.children, identity));
    }
  }
  return identities;
}

/// A linked path keeps memory proportional to the number of rows. The
/// occurrence only distinguishes otherwise identical siblings.
class _SymbolIdentity {
  _SymbolIdentity(this.parent, this.label, this.ordinal)
      : hashCode = Object.hash(parent, label, ordinal);

  final _SymbolIdentity? parent;
  final (String, String) label;
  final int ordinal;

  @override
  final int hashCode;

  @override
  bool operator ==(Object other) {
    if (other is! _SymbolIdentity || other.hashCode != hashCode) return false;
    _SymbolIdentity? left = this;
    _SymbolIdentity? right = other;
    while (!identical(left, right)) {
      if (left == null ||
          right == null ||
          left.label != right.label ||
          left.ordinal != right.ordinal) {
        return false;
      }
      left = left.parent;
      right = right.parent;
    }
    return true;
  }
}

/// Rust has already validated the provider's UTF-16 offsets. Build the tree
/// from explicit parent indices, including children on the same source line.
List<DocumentSymbolNode> buildProviderOutline(
  List<Map<String, Object?>> rows,
  String Function(int kind) kindName,
) {
  if (rows.length > 10000) throw ArgumentError('符号结果超出预算');
  final children = List.generate(rows.length, (_) => <DocumentSymbolNode>[]);
  final roots = <DocumentSymbolNode>[];
  for (var i = rows.length - 1; i >= 0; i--) {
    final row = rows[i];
    final parent = row['parent_index'] as int?;
    if (parent != null && (parent < 0 || parent >= i)) {
      throw ArgumentError('无效的符号父节点');
    }
    final symbol = DocumentSymbolNode(
      kind: kindName(row['kind'] as int),
      name: row['name'] as String,
      containerName: row['container_name'] as String?,
      startUtf16: row['start_utf16'] as int,
      rangeStartUtf16: row['range_start_utf16'] as int,
      endUtf16: row['end_utf16'] as int,
      line: row['line'] as int,
      endLine: row['end_line'] as int,
      children: children[i].reversed.toList(),
    );
    (parent == null ? roots : children[parent]).add(symbol);
  }
  return roots.reversed.toList();
}
