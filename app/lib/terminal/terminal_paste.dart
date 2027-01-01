import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

/// A single immutable decision for clipboard, PRIMARY and menu pastes.
/// Keep only the input and a three-line preview, even for all-newline input.
class TerminalPaste {
  static const maxUnits = 2 * 1024 * 1024;
  TerminalPaste._(this.text, this.bracketed, this.lines, this.preview);
  final String text;
  final bool bracketed;
  final int lines;
  final String? preview;

  static String warning(Object? value) => switch (value) {
        'always' => 'always',
        'never' || false => 'never',
        _ => 'auto',
      };

  static TerminalPaste? prepare(String? raw,
      {required bool bracketed, required String policy}) {
    if (raw == null || raw.isEmpty || raw.length > maxUnits) return null;
    // A lone CR is also Enter at the PTY. Do not let it bypass the warning.
    final input = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final first = input.indexOf('\n');
    if (first < 0) return TerminalPaste._(input, bracketed, 1, null);
    final mode = warning(policy);
    if (mode == 'never' || mode == 'auto' && bracketed) {
      return TerminalPaste._(input, bracketed, 0, null);
    }
    if (mode == 'auto' &&
        input.indexOf('\n', first + 1) < 0 &&
        input.substring(first + 1).trim().isEmpty) {
      return first == 0
          ? null
          : TerminalPaste._(input.substring(0, first), false, 1, null);
    }
    final preview = <String>[];
    int start = 0, lines = 0;
    for (int i = 0; i <= input.length; i++) {
      if (i < input.length && input.codeUnitAt(i) != 10) continue;
      lines++;
      if (lines <= 3) {
        var end = i;
        if (end - start > 30) {
          end = start + 30;
          if (input.codeUnitAt(end) & 0xfc00 == 0xdc00) end--;
        }
        final safe = input.substring(start, end).replaceAllMapped(
            RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]'),
            (m) =>
                '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}');
        preview.add(end < i ? '$safe…' : safe);
      }
      start = i + 1;
    }
    if (lines > 3) preview.add('…');
    return TerminalPaste._(input, bracketed, lines, preview.join('\n'));
  }

  String normalized({bool singleLine = false}) =>
      text.replaceAll('\n', singleLine ? '' : '\r');
  static String wrap(String input, bool bracketed) {
    if (!bracketed) return input;
    final safe = input.replaceAll('\x1b', '\u241b');
    return '\x1b[200~$safe\x1b[201~';
  }
}

/// Each accepted paste occupies one ordered slot. It cannot be interleaved
/// with a later keystroke, even when native input pauses at its high water.
class TerminalInputQueue {
  // editor-terminal/src/flow.rs. WouldBlock consumes none of the head batch.
  static const batchBytes = 8192;
  static const _regularBudget = 100000;
  final _entries = Queue<Uint8List>();
  Uint8List? _large;
  int _regular = 0;
  int _offset = 0;
  int get pendingBytes => _regular + (_large?.length ?? 0) - _offset;
  bool get isEmpty => _entries.isEmpty;
  bool get isNotEmpty => _entries.isNotEmpty;
  int get length => _entries.length;

  bool add(Uint8List bytes, {bool paste = false}) {
    if (bytes.isEmpty || length >= 256) return false;
    if (paste && bytes.length > batchBytes) {
      if (_large != null || bytes.length > TerminalPaste.maxUnits * 3 + 12) {
        return false;
      }
      _large = bytes;
    } else {
      if (_regular + bytes.length > _regularBudget) return false;
      _regular += bytes.length;
    }
    _entries.add(bytes);
    return true;
  }

  bool addPaste(String text, bool bracketed) {
    if (text.isEmpty || text.length > TerminalPaste.maxUnits) return false;
    return add(utf8.encode(TerminalPaste.wrap(text, bracketed)), paste: true);
  }

  Uint8List get head {
    final bytes = _entries.first;
    var end = _offset + batchBytes;
    if (end >= bytes.length) return Uint8List.sublistView(bytes, _offset);
    // Mouse reports may be binary, but are always six bytes. All input
    // requiring a split has been UTF-8 encoded by the owner.
    while (end > _offset && bytes[end] & 0xc0 == 0x80) {
      end--;
    }
    if (end == _offset) throw StateError('Invalid UTF-8 batch');
    return Uint8List.sublistView(bytes, _offset, end);
  }

  void accept(int length) {
    final entry = _entries.first;
    _offset += length;
    if (_offset < entry.length) return;
    _entries.removeFirst();
    if (identical(entry, _large)) {
      _large = null;
    } else {
      _regular -= entry.length;
    }
    _offset = 0;
  }

  void clear() {
    _entries.clear();
    _large = null;
    _offset = 0;
    _regular = 0;
  }
}
