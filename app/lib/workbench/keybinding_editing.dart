import 'commands.dart';
import 'context_keys.dart';
import 'jsonc.dart';
import 'jsonc_edit.dart';
import 'keybinding_recording.dart';
import 'keybindings.dart';
import 'settings_jsonc_tree.dart';

enum KeybindingEditKind { add, replace, condition, remove, reset }

class KeybindingEdit {
  const KeybindingEdit({
    required this.kind,
    required this.command,
    this.oldKey,
    this.oldWhen,
    this.userIndex,
    this.newKey,
    this.newWhen,
  });

  final KeybindingEditKind kind;
  final String command;
  final String? oldKey;
  final String? oldWhen;
  final int? userIndex;
  final String? newKey;
  final String? newWhen;

  String? apply(String source) {
    // Validate before using the tolerant tree's offsets for any file edits.
    final masked = maskJsonc(source, keepTrailingCommas: true);
    final entries = masked.trim().isEmpty ? const [] : decodeJsonc(source);
    if (entries is! List) throw const FormatException('键位 JSON 必须是数组');
    final index = userIndex;
    if (index != null && !_matchesSelectedRule(entries, index)) {
      throw const FormatException('该键位规则已更改，请刷新后重试');
    }
    final when = newWhen?.trim().isEmpty == true ? null : newWhen;
    if (when != null) {
      final error = ContextKeyService.validationError(when);
      if (error != null) throw error;
    }
    final key = newKey ?? oldKey;
    if (key != null &&
        parseChord(key) == null &&
        parseChordSequence(key) == null) {
      throw const FormatException('键位格式无效');
    }
    final array = entries.isEmpty ? null : SettingsJsonTree(source).root!;
    final writable = masked.trim().isEmpty && source.trim().isNotEmpty
        ? '$source${_lineEnding(source)}[]${_lineEnding(source)}'
        : source;
    switch (kind) {
      case KeybindingEditKind.add:
        return key == null || key == oldKey && when == oldWhen
            ? null
            : appendRecordedKeybinding(writable, command, key, when);
      case KeybindingEditKind.replace || KeybindingEditKind.condition:
        if (key == null || key == oldKey && when == oldWhen) return null;
        if (index != null) {
          return _updateUserRule(source, array!.items[index], newKey, when);
        }
        final updated = appendRecordedKeybinding(writable, command, key, when);
        return _removeDefault(updated ?? writable) ?? updated;
      case KeybindingEditKind.remove:
        if (index != null) return _removeRules(source, masked, array!, {index});
        return _removeDefault(writable);
      case KeybindingEditKind.reset:
        final removing = <int>{if (index != null) index};
        for (final (position, entry) in entries.indexed) {
          final id = entry is Map ? entry['command'] : null;
          if (id is String &&
              id.startsWith('-') &&
              _canonical(id.substring(1)) == command) {
            removing.add(position);
          }
        }
        return removing.isEmpty
            ? null
            : _removeRules(source, masked, array!, removing);
    }
  }

  bool _matchesSelectedRule(List entries, int index) {
    if (index < 0 ||
        index >= entries.length ||
        entries[index] is! Map ||
        oldKey == null) {
      return false;
    }
    final entry = entries[index] as Map;
    final id = entry['command'];
    final key = entry['key'];
    final when = entry['when'];
    return id is String &&
        _canonical(id) == command &&
        key is String &&
        _parseKey(key) == _parseKey(oldKey!) &&
        (when is String && when.trim().isNotEmpty ? when : null) == oldWhen;
  }

  String? _removeDefault(String source) => oldKey == null
      ? null
      : appendRecordedKeybinding(source, '-$command', oldKey!, oldWhen);
}

String _canonical(String command) =>
    keybindingCommandAliases[command] ?? command;

Object? _parseKey(String key) => parseChordSequence(key) ?? parseChord(key);

String _lineEnding(String source) => source.contains('\r\n') ? '\r\n' : '\n';

String? _updateUserRule(
    String source, SettingsJsonNode rule, String? key, String? when) {
  final original = source.substring(rule.start, rule.end);
  final withKey = key == null
      ? original
      : JsoncPropertyEdit.set(const ['key'], key).apply(original) ?? original;
  final condition = when == null
      ? const JsoncPropertyEdit.remove(['when'])
      : JsoncPropertyEdit.set(const ['when'], when);
  final updated = condition.apply(withKey) ?? withKey;
  return updated == original
      ? null
      : source.replaceRange(rule.start, rule.end, updated);
}

String _removeRules(
  String source,
  String masked,
  SettingsJsonNode array,
  Set<int> removing,
) {
  final items = array.items;
  final trailingComma =
      masked.substring(items.last.end, array.end - 1).contains(',');
  final edits = <(int, int)>[];
  var laterRuleSurvives = false;
  for (var index = items.length - 1; index >= 0; index--) {
    final item = items[index];
    final remove = removing.contains(index);
    if (remove || (!laterRuleSurvives && !trailingComma)) {
      final limit =
          index + 1 == items.length ? array.end - 1 : items[index + 1].start;
      final comma = masked.indexOf(',', item.end);
      if (comma >= 0 && comma < limit) edits.add((comma, comma + 1));
    }
    if (remove) edits.add((item.start, item.end));
    laterRuleSurvives = laterRuleSurvives || !remove;
  }
  final updated = StringBuffer();
  var offset = 0;
  for (final (start, end) in edits.reversed) {
    updated.write(source.substring(offset, start));
    offset = end;
  }
  return (updated..write(source.substring(offset))).toString();
}
