import 'dart:convert';

import '../configuration/configuration_defaults.dart';
import 'jsonc.dart';

const defaultSettingsName = 'defaultSettings.jsonc';
const defaultSettingsUri = 'vscode://defaultsettings/$defaultSettingsName';

String defaultSettingsJson() {
  final defaults = ConfigurationDefaults.current;
  final keys = defaults.keys.toList()..sort();
  final values = {for (final key in keys) key: defaults.lookup(key)!.value};
  const encoder = JsonEncoder.withIndent('  ');
  return '${encoder.convert(values)}\n';
}

/// Insert the missing top-level section without reserializing the JSONC.
String? insertWorkspaceSettings(String source) {
  final parsed = decodeJsonc(source);
  if (parsed is! Map<String, Object?>) {
    throw const FormatException('工作区配置必须是对象');
  }
  if (parsed.containsKey('settings')) return null;

  final masked = maskJsonc(source, keepTrailingCommas: true);
  final close = masked.lastIndexOf('}');
  final last = masked.substring(0, close).trimRight().length;
  final trailingComma = masked[last - 1] == ',';
  final comma = trailingComma || masked[last - 1] == '{' ? '' : ',';
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final firstProperty = RegExp(r'\r?\n([ \t]+)"').firstMatch(masked);
  final indent = firstProperty?.group(1) ?? '\t';
  final closingLine = source.lastIndexOf('\n', close - 1) + 1;
  final separateClosingLine =
      closingLine > 0 && source.substring(closingLine, close).trim().isEmpty;
  final insertAt = separateClosingLine ? closingLine : close;
  final lineBreak = separateClosingLine ? '' : eol;
  return '${source.substring(0, last)}$comma'
      '${source.substring(last, insertAt)}$lineBreak'
      '$indent"settings": {}${trailingComma ? ',' : ''}'
      '$eol${source.substring(insertAt)}';
}
