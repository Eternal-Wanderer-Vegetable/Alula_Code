import 'dart:convert';

import '../configuration/configuration_defaults.dart';
import 'jsonc_edit.dart';

const defaultSettingsName = 'defaultSettings.jsonc';
const defaultSettingsUri = 'vscode://defaultsettings/$defaultSettingsName';

String defaultSettingsJson() {
  final defaults = ConfigurationDefaults.current;
  final keys = defaults.keys.toList()..sort();
  final values = {for (final key in keys) key: defaults.lookup(key)!.value};
  const encoder = JsonEncoder.withIndent('  ');
  return '${encoder.convert(values)}\n';
}

/// Initialize the section when opening a saved workspace's settings editor.
String? insertWorkspaceSettings(String source) =>
    const JsoncPropertyEdit.set(['settings'], {})
        .apply(source, onlyIfMissing: true);

const writeSettingsJsonCommandId = 'alula.configuration.writeSetting';

enum SettingsJsonScope { user, workspace, folder }

/// Arguments for the workbench's programmatic settings write command.
class SettingsJsonWrite {
  const SettingsJsonWrite(this.scope, this.edit, {this.folder});

  final SettingsJsonScope scope;
  final JsoncPropertyEdit edit;

  /// Required for folder scope and must identify a current workspace root.
  final String? folder;
}
