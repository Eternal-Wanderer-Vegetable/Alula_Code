import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/workbench/settings_file_snapshot.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_file.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/cfg-17/restricted-settings.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final folders = fixture['folders'] as Map<String, dynamic>;
  final root = p.absolute('parity-cfg-17-restricted-settings');
  String path(String name) => p.joinAll([root, ...name.split('/')]);

  Map<String, Object?> readLayer(Object? input) =>
      parseSettingsFile(jsonEncode(input), workspaceFile: false).values;

  final manifest = WorkspaceFile.parse(
      path('example.code-workspace'),
      jsonEncode({
        'folders': [
          for (final name in folders.keys) {'path': name}
        ],
        'settings': fixture['workspace'],
      }));

  WorkspaceConfiguration configuration(
          {required bool trusted, bool single = false}) =>
      WorkspaceConfiguration(
        roots: single ? WorkspaceRoots.folder(path('left')) : manifest.roots,
        user: readLayer(fixture['user']),
        workspace: manifest.settings,
        folders: {
          for (final entry in folders.entries)
            path(entry.key): readLayer(entry.value),
        },
        workspaceTrusted: trusted,
        readPolicy: (_) => null,
      );

  for (final entry in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('parity-cfg-17-${entry['name']}', () {
      final config = configuration(
        trusted: entry['trusted'] == true,
        single: entry['single'] == true,
      );
      final String? resource = entry['resource'];
      final layers = config
          .forResource(resource == null ? null : localFileUri(path(resource)));
      final result = layers.inspect(entry['key'] as String,
          languageId: entry['language'] as String?);
      expect(result.value, entry['value']);
      expect(result.source?.name, entry['source']);
      expect({
        for (final explicit in result.layerValues.entries)
          if (explicit.key != ConfigurationLayer.defaults)
            explicit.key.name: explicit.value,
      }, entry['layers']);
    });
  }

  test('parity-cfg-17 configured keys respect scope and trust', () {
    const markdown = 'markdown';
    const allowedCharacters = 'editor.unicodeHighlight.allowedCharacters';
    const styles = 'markdown.styles';
    const trustEnabled = 'security.workspace.trust.enabled';
    for (final trusted in [false, true]) {
      final layers = configuration(trusted: trusted)
          .forResource(localFileUri(path('left/readme.md')));
      for (final target in [
        ConfigurationLayer.workspace,
        ConfigurationLayer.folder
      ]) {
        final explicit = layers.configuredKeys(target);
        expect(explicit.contains(styles), trusted);
        expect(explicit, isNot(contains(trustEnabled)));
        final language = layers.configuredKeys(target, languageId: markdown);
        expect(language.contains(allowedCharacters), trusted);
        expect(language, contains('editor.tabSize'));
        expect(language, isNot(contains(trustEnabled)));
      }
      expect(layers.configuredKeys(ConfigurationLayer.user), contains(styles));
      expect(
          layers.configuredKeys(ConfigurationLayer.user, languageId: markdown),
          contains(allowedCharacters));
    }
  });
}
