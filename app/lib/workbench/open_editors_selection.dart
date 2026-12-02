/// Transient list selection, bounded by the current Open Editors rows.
class OpenEditorsSelection {
  final Set<String> _selected = {};
  String? _anchor;

  bool get isEmpty => _selected.isEmpty;

  bool get hasMultiple => _selected.length > 1;
  bool get hasExactlyTwo => _selected.length == 2;

  bool contains(String? id) => _selected.contains(id);

  void selectOnly(String? id) {
    _selected.clear();
    if (id != null) _selected.add(id);
    _anchor = id;
  }

  void selectAll(Iterable<String> ids) {
    _selected
      ..clear()
      ..addAll(ids);
    _anchor = null;
  }

  void retain(Set<String> ids) {
    _selected.retainAll(ids);
    if (!ids.contains(_anchor)) _anchor = null;
  }

  void moveAnchor(String? id) {
    _anchor = id;
  }

  void toggle(String id) {
    if (!_selected.remove(id)) _selected.add(id);
    _anchor = id;
  }

  void extendByKeyboard(String? previous, String next) {
    if (_selected.contains(next)) {
      _selected.remove(previous);
    } else {
      _selected.add(next);
    }
  }

  void extendByPointer(List<String> ids, String target, String? previous) {
    final end = ids.indexOf(target);
    if (end < 0) return;
    final anchorId = _anchor ?? previous;
    final savedAnchor = ids.indexWhere((id) => id == anchorId);
    final anchor = savedAnchor < 0 ? end : savedAnchor;
    _anchor = ids[anchor];

    var first = anchor;
    var last = anchor;
    while (first > 0 && _selected.contains(ids[first - 1])) {
      first--;
    }
    while (last + 1 < ids.length && _selected.contains(ids[last + 1])) {
      last++;
    }

    // Replace only the contiguous selection around the anchor.
    _selected.removeAll(ids.getRange(first, last + 1));
    final rangeStart = anchor < end ? anchor : end;
    final rangeEnd = anchor > end ? anchor : end;
    _selected.addAll(ids.getRange(rangeStart, rangeEnd + 1));
  }
}
