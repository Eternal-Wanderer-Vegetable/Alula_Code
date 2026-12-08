import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/workbench/explorer_view_rules.dart';
import 'package:alula_app/workbench/workspace_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/cfg-05/layers.json')
        .readAsStringSync(),
  ) as Map<String, Object?>;

  for (final testCase in fixture['cases'] as List<dynamic>) {
    final testCaseValues = testCase as Map<String, Object?>;
    test('parity-cfg-05-${testCaseValues['name']}', () {
      final key = testCaseValues['key'] as String;
      final user = fixture['user'] as Map<String, Object?>;
      final workspace = fixture['workspace'] as Map<String, Object?>;
      final folder = fixture['folder'] as Map<String, Object?>;
      final layers = ConfigurationLayers(
        user: user,
        workspace: workspace,
        folder: folder,
      );
      final expectedLayers = {
        if (testCaseValues.containsKey('defaults'))
          ConfigurationLayer.defaults: testCaseValues['defaults'],
        if (user.containsKey(key)) ConfigurationLayer.user: user[key],
        if (workspace.containsKey(key))
          ConfigurationLayer.workspace: workspace[key],
        if (folder.containsKey(key)) ConfigurationLayer.folder: folder[key],
      };

      final result = layers.inspect(key);
      expect(result.value, testCaseValues['value']);
      expect(layers.getValue(key), testCaseValues['value']);
      expect(result.layerValues, expectedLayers);
      expect(
        result.source,
        expectedLayers.isEmpty ? null : expectedLayers.keys.last,
      );
    });
  }

  test('parity-cfg-05-files removal falls through each applicable layer', () {
    final temp = Directory.systemTemp.createTempSync('alula-cfg-05-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final user = File(p.join(temp.path, 'user', 'settings.json'));
    final root = Directory(p.join(temp.path, 'root'));
    final folder = File(p.join(root.path, '.vscode', 'settings.json'));
    final workspace = File(p.join(temp.path, 'multi.code-workspace'));

    void write(File file, String contents) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(contents);
    }

    write(user, jsonEncode(fixture['user']));
    write(folder, jsonEncode(fixture['folder']));
    write(
        workspace,
        '\uFEFF{\r\n'
        '  // Workspace settings 🐙\r\n'
        '  "folders": [{"path": "root"}],\r\n'
        '  "settings": ${jsonEncode(fixture['workspace'])},\r\n'
        '  "tasks": {"editor.tabSize": 99},\r\n'
        '}\r\n');

    ConfigurationInspection evaluate() => ConfigurationLayers(
          user: readExplorerConfiguration(user.path),
          workspace: workspace.existsSync()
              ? WorkspaceFile.read(workspace.path).settings
              : const {},
          folder: readExplorerConfiguration(folder.path),
        ).inspect('editor.tabSize');

    final first = evaluate();
    expect((first.value, first.source), (8, ConfigurationLayer.folder));
    expect(first.layerValues, {
      ConfigurationLayer.defaults: 4,
      ConfigurationLayer.user: 2,
      ConfigurationLayer.workspace: 6,
      ConfigurationLayer.folder: 8,
    });
    folder.deleteSync();
    final withoutFolder = evaluate();
    expect((withoutFolder.value, withoutFolder.source),
        (6, ConfigurationLayer.workspace));
    expect(
        withoutFolder.layerValues, isNot(contains(ConfigurationLayer.folder)));

    workspace.deleteSync();
    final withoutWorkspace = evaluate();
    expect((withoutWorkspace.value, withoutWorkspace.source),
        (2, ConfigurationLayer.user));

    user.deleteSync();
    final withoutUser = evaluate();
    expect((withoutUser.value, withoutUser.source),
        (4, ConfigurationLayer.defaults));
    expect(withoutUser.layerValues, {ConfigurationLayer.defaults: 4});
    expect(first.value, 8);
  });

  test('parity-cfg-05-isolation protects original and inspected JSON trees',
      () {
    const key = 'fixture.object';
    final items = <Object?>[
      {'label': 'original'}
    ];
    final userValue = <String, Object?>{'items': items, 'user': true};
    final folderValue = <String, Object?>{'folder': true};
    final layers = ConfigurationLayers(
      user: {key: userValue},
      folder: {key: folderValue},
    );
    final first = layers.inspect(key);
    final effective = first.value as Map<String, Object?>;
    final rawUser =
        first.layerValues[ConfigurationLayer.user] as Map<String, Object?>;
    final effectiveItems = effective['items'] as List<Object?>;
    final item = effectiveItems.single as Map<String, Object?>;
    final rawItems = rawUser['items'] as List<Object?>;
    final rawItem = rawItems.single as Map<String, Object?>;

    expect(effective, {'items': items, 'user': true, 'folder': true});
    expect(userValue, {'items': items, 'user': true});
    expect(folderValue, {'folder': true});
    expect(() => first.layerValues.clear(), throwsUnsupportedError);
    expect(() => effective.clear(), throwsUnsupportedError);
    expect(() => effectiveItems.clear(), throwsUnsupportedError);
    expect(() => item['label'] = 'changed', throwsUnsupportedError);
    expect(() => rawItem['label'] = 'changed', throwsUnsupportedError);

    (items.single as Map)['label'] = 'updated';
    expect(item['label'], 'original');
    expect(rawItem['label'], 'original');
    expect(
        layers.getValue(key), {'items': items, 'user': true, 'folder': true});
  });
}
