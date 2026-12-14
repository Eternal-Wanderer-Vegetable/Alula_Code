enum EditorSaveReason { explicit, afterDelay, focusChange, windowChange }

enum FormatOnSaveMode {
  file,
  modifications,
  modificationsIfAvailable;

  static FormatOnSaveMode read(Object? value) =>
      values.where((mode) => mode.name == value).firstOrNull ?? file;
}

class SaveCodeActionKinds {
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
