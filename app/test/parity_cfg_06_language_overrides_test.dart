import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/workbench/explorer_view_rules.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_file.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/cfg-06/language-overrides.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  final folders = fixture['folders'] as Map<String, dynamic>;
  late Directory temp;
  late File userFile;
  late File workspaceFile;
  late Map<String, File> folderFiles;

  String path(String relative) =>
      p.joinAll([temp.path, ...relative.split('/')]);

  File writeSettings(String relative, Map<String, dynamic> settings) {
    final json = const JsonEncoder.withIndent('  ').convert(settings);
    final body = json.substring(1, json.length - 2).replaceAll('\n', '\r\n');
    return File(path(relative))
      ..createSync(recursive: true)
      ..writeAsStringSync('\uFEFF{\r\n  // CFG-06 😀$body,\r\n}\r\n');
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('alula-cfg-06-language-');
    addTearDown(() => temp.deleteSync(recursive: true));
    userFile = writeSettings('user/settings.json', fixture['user']);
    folderFiles = {
      for (final entry in folders.entries)
        path(entry.key): writeSettings(
          '${entry.key}/.vscode/settings.json',
          entry.value,
        ),
    };
    workspaceFile = writeSettings('language.code-workspace', {
      'folders': [
        for (final name in folders.keys) {'path': name}
      ],
      'settings': fixture['workspace'],
    });
  });

  WorkspaceConfiguration readConfiguration() {
    final manifest = WorkspaceFile.read(workspaceFile.path);
    return WorkspaceConfiguration(
      roots: manifest.roots,
      user: readExplorerConfiguration(userFile.path),
      workspace: manifest.settings,
      folders: {
        for (final entry in folderFiles.entries)
          entry.key: readExplorerConfiguration(entry.value.path),
      },
    );
  }

  for (final item in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('parity-cfg-06-${item['name']}', () {
      final resource = item['resource'] as String?;
      final uri = resource == null ? null : localFileUri(path(resource));
      if (item['remove'] case final List changes) {
        final owner = readConfiguration().rootForResource(uri);
        for (final change in changes) {
          final layer = change[0] as String;
          final key = change[1] as String;
          final (file, prefix) = switch (layer) {
            'folder' => (folderFiles[owner]!, <String>[]),
            'user' => (userFile, <String>[]),
            'workspace' => (workspaceFile, ['settings']),
            _ => throw StateError('Unexpected layer $layer'),
          };
          final edited = JsoncPropertyEdit.remove([...prefix, key])
              .apply(file.readAsStringSync());
          expect(edited, isNotNull);
          file.writeAsStringSync(edited!);
        }
      }

      final layers = readConfiguration().forResource(uri);
      final key = item['key'] as String;
      final languageId = item['language'] as String?;
      final result = layers.inspect(key, languageId: languageId);
      expect(result.value, item['value']);
      expect(result.source, ConfigurationLayer.values.byName(item['source']));
      expect(layers.getValue(key, languageId: languageId), item['value']);
    });
  }

  test('parity-cfg-06 re-read the same editor resource after language switches',
      () {
    final layers = readConfiguration().forResource(
      localFileUri(path('left/same/doc #😀.txt')),
    );
    for (final (language, expected, source) in [
      ('markdown', 12, ConfigurationLayer.folder),
      ('yaml', 7, ConfigurationLayer.user),
      (null, 10, ConfigurationLayer.folder),
      ('markdown', 12, ConfigurationLayer.folder),
    ]) {
      final result = layers.inspect('editor.tabSize', languageId: language);
      expect((result.value, result.source), (expected, source));
      expect(result.layerValues, {
        ConfigurationLayer.defaults: 4,
        ConfigurationLayer.user: 3,
        ConfigurationLayer.workspace: 8,
        ConfigurationLayer.folder: 10,
      });
    }
  });
}
