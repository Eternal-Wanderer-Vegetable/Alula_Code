import '../bridge/alula_core.dart';

enum EditorSaveReason { explicit, afterDelay, focusChange, windowChange }

/// Uses only the current TextMate snapshot. Missing ranges, including skipped
/// long lines and text outside the viewport, have no reliable token type.
({String text, List<TextOp>? operations}) trimSaveWhitespace(
  String text, {
  required bool trimInStrings,
  List<Map<String, Object?>> tokens = const [],
  Iterable<int> cursors = const [],
}) {
  final carets = cursors.toList()..sort();
  var cursor = 0;
  var token = 0;
  var copied = 0;
  final result = StringBuffer();
  List<TextOp>? deletes = [];
  for (final spaces in RegExp(r'[ \t]+').allMatches(text)) {
    final end = spaces.end;
    if (end < text.length &&
        text.codeUnitAt(end) != 10 &&
        text.codeUnitAt(end) != 13) {
      continue;
    }
    var start = spaces.start;
    if (!trimInStrings) {
      // Code-OSS passes the one-based deletion column to findTokenIndexAtOffset,
      // which clamps a line-end lookup to the final token.
      final probe = start + 1 < end ? start + 1 : start;
      while (token < tokens.length &&
          (tokens[token]['end_utf16'] as int) <= probe) {
        token++;
      }
      if (token == tokens.length) break;
      final span = tokens[token];
      final type = span['token_type'];
      if ((span['start_utf16'] as int) > probe ||
          (type != 'Other' && type != 'Comment')) {
        continue;
      }
    }
    while (cursor < carets.length && carets[cursor] <= end) {
      if (carets[cursor] > start) start = carets[cursor];
      cursor++;
    }
    if (start == end) continue;
    result.write(text.substring(copied, start));
    copied = end;
    // Bound per-line FFI operations. Very large batches use the normal
    // document diff, with the exact same resulting text.
    if (deletes?.length == 4096) deletes = null;
    deletes?.add(TextOp.delete(start, end - start));
  }
  if (copied == 0) return (text: text, operations: const <TextOp>[]);
  result.write(text.substring(copied));
  return (text: result.toString(), operations: deletes?.reversed.toList());
}

enum FormatOnSaveMode {
  file,
  modifications,
  modificationsIfAvailable;

  static FormatOnSaveMode read(Object? value) =>
      values.where((mode) => mode.name == value).firstOrNull ?? file;
}

class SaveCodeActionKinds {
  /// A focus event requests only literal "always" source actions, in the
  /// configured order. It is independent of the delayed save itself.
  SaveCodeActionKinds.onFocusChange(Object? setting) {
    if (setting is! Map<String, Object?>) return;
    for (final entry in setting.entries) {
      if (entry.value == 'always' && contains('source', entry.key)) {
        requested.add(entry.key);
      }
    }
  }

  SaveCodeActionKinds(Object? setting, EditorSaveReason reason) {
    if (reason == EditorSaveReason.afterDelay) return;
    final explicit = reason == EditorSaveReason.explicit;
    if (setting is List<Object?>) {
      if (explicit) _add(setting.whereType<String>());
      return;
    }
    if (setting is! Map<String, Object?>) return;
    excluded.addAll(setting.entries.where((entry) {
      return entry.value == false || entry.value == 'never';
    }).map((entry) => entry.key));
    _add(setting.entries.where((entry) {
      final value = entry.value;
      return value == 'always' ||
          explicit && (value == true || value == 'explicit');
    }).map((entry) => entry.key));
    final fixAll =
        requested.where((kind) => contains('source.fixAll', kind)).toList();
    requested.removeWhere(fixAll.contains);
    requested.insertAll(0, fixAll);
  }

  final requested = <String>[];
  final excluded = <String>[];

  static bool contains(String parent, String kind) =>
      parent == kind || kind.startsWith('$parent.');

  void _add(Iterable<String> kinds) {
    for (final kind in kinds) {
      if (!contains('source', kind) ||
          requested.any((parent) => contains(parent, kind))) {
        continue;
      }
      requested.removeWhere((previous) => contains(kind, previous));
      requested.add(kind);
    }
  }

  bool allows(String requestedKind, String? kind) =>
      kind != null &&
      contains(requestedKind, kind) &&
      !excluded.any((parent) => contains(parent, kind));
}
