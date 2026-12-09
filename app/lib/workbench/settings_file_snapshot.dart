import 'dart:convert';

import 'jsonc.dart';
import 'settings_jsonc_tree.dart';

/// A settings layer read from disk, with a recoverable configuration error.
typedef SettingsFileSnapshot = ({Map<String, Object?> values, String? error});

SettingsFileSnapshot parseSettingsFile(String source,
    {required bool workspaceFile}) {
  const empty = <String, Object?>{};
  try {
    final masked = maskJsonc(source);
    if (masked.trim().isEmpty) return (values: empty, error: null);
    final root = jsonDecode(masked);
    if (root is! Map<String, Object?>) {
      return (values: empty, error: '配置必须是 JSON 对象');
    }
    if (!workspaceFile) return (values: root, error: null);
    if (!root.containsKey('settings')) return (values: empty, error: null);
    if (root['settings'] case final Map<String, Object?> settings) {
      return (values: settings, error: null);
    }
    return (values: empty, error: 'settings 必须是 JSON 对象');
  } on FormatException {
    // Continue with the tolerant syntax tree.
  }

  // Keep complete values from the current file. A missing or broken value
  // must not keep a stale entry from an older revision of the file.
  var settings = SettingsJsonTree(source).root;
  if (workspaceFile) {
    settings = settings?.properties
        .where((property) => property.key.scalar == 'settings')
        .lastOrNull
        ?.value;
  }
  final values = <String, Object?>{
    if (settings?.kind == '{')
      for (final property in settings!.properties)
        if (property.key.scalar case final String key)
          if (property.value case final node?)
            if (_completeValue(source, node) case (true, final value))
              key: value,
  };
  return (values: values, error: 'JSONC 语法错误');
}

(bool, Object?) _completeValue(String source, SettingsJsonNode node) {
  try {
    return (true, decodeJsonc(source.substring(node.start, node.end)));
  } on FormatException {
    return (false, null);
  }
}
