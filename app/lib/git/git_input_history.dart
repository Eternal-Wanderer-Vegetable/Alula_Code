import 'package:flutter/services.dart';

/// One history per physical root. The live draft occupies the hundredth
/// slot and stays in the repository selection while older entries are shown.
class GitInputHistory {
  static const capacity = 100;
  static const budget = 128 * 1024;
  final _older = <String>[];
  int? _cursor;
  int _units = 0;
  String? _suggestion;
  bool _cleared = false;

  String? _operation;
  TextEditingValue? _rebaseInput;

  // A replay message belongs to one stopped commit. It must not overwrite
  // a draft from before the rebase or become the next ordinary message.
  TextEditingValue? bindOperation(String? operation, String? rebaseMessage,
      TextEditingValue? draft) {
    if (_operation == operation) return null;
    _operation = operation;
    suggest(null);
    _rebaseInput = rebaseMessage == null
        ? null
        : _value(rebaseMessage, rebaseMessage.length);
    return display(draft);
  }

  void editRebaseInput(TextEditingValue value) {
    if (_rebaseInput == null) return;
    if (value.text.length <= budget) {
      _rebaseInput = value.copyWith(composing: TextRange.empty);
    }
  }

  bool get browsing => _cursor != null;
  bool get acceptsTemplate => !browsing && !_cleared;
  Iterable<String> get newestFirst => _older.reversed;

  void remember(String text, {String? replacement}) {
    // A restored value occupies the live slot. Remove its older occurrence
    // before trimming so it does not needlessly evict the oldest entry.
    if (replacement != null && _older.remove(replacement)) {
      _units -= replacement.length;
    }
    if (text.isEmpty || text.length > budget) return;
    if (_older.remove(text)) _units -= text.length;
    _older.add(text);
    _units += text.length;
    while (_older.length >= capacity || _units > budget) {
      _units -= _older.removeAt(0).length;
    }
  }

  void edited(String text) {
    _cursor = null;
    _suggestion = null;
    _cleared = text.isEmpty;
  }

  void suggest(String? text) {
    _cursor = null;
    _suggestion = text;
    _cleared = false;
  }

  TextEditingValue display(TextEditingValue? draft) {
    if (_rebaseInput case final value?) return value;
    if (_cursor case final int i) return _value(_older[i], 0);
    final text = _suggestion ?? '';
    return draft ?? _value(text, text.length);
  }

  TextEditingValue? move(int step, TextEditingValue? draft) {
    if (_cursor == null) {
      if (step > 0) return null;
      final text = display(draft).text;
      if (_older.remove(text)) _units -= text.length;
    }
    final index = (_cursor ?? _older.length) + step;
    if (index < 0 || index > _older.length) return null;
    _cursor = index == _older.length ? null : index;
    final text = display(draft).text;
    return _value(text, step < 0 ? 0 : text.length);
  }

  static TextEditingValue _value(String text, int offset) => TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: offset));
}
