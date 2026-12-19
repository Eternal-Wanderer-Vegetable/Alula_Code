import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/explorer_view_rules.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_file.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/cfg-06/scopes.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  final folders = fixture['folders'] as Map<String, dynamic>;
  late Directory temp;
  late WorkspaceFile manifest;
  String path(String relative) =>
      p.joinAll([temp.path, ...relative.split('/')]);
  Map<String, Object?> readSettings(String root) =>
      readExplorerConfiguration(path('$root/.vscode/settings.json'));

  setUp(() {
    temp = Directory.systemTemp.createTempSync('alula-cfg-06-');
    addTearDown(() => temp.deleteSync(recursive: true));
    for (final entry in folders.entries) {
      File(path('${entry.key}/.vscode/settings.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(entry.value));
    }
    File(path('settings.json')).writeAsStringSync(jsonEncode(fixture['user']));
    final workspace = File(path('scopes.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          for (final name in folders.keys) {'path': name}
        ],
        'settings': fixture['workspace'],
      }));
    manifest = WorkspaceFile.read(workspace.path);
  });

  WorkspaceConfiguration settings(WorkspaceRoots roots) =>
      WorkspaceConfiguration(
        roots: roots,
        user: readExplorerConfiguration(path('settings.json')),
        workspace: roots.isUntitled ? manifest.settings : const {},
        // Include the on-disk settings of removed roots to catch stale selection.
        folders: {
          for (final root in folders.keys) path(root): readSettings(root)
        },
      );

  for (final item in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('parity-cfg-06-${item['name']}', () {
      var roots = switch (item['mode']) {
        'single' => WorkspaceRoots.folder(path('left/same')),
        'empty' => const WorkspaceRoots.empty(),
        _ => manifest.roots,
      };
      if (item['remove'] case final String name) {
        roots = roots.remove(path(name));
      }
      final configuration = settings(roots);
      final resource = item['resource'] as String?;
      final uri = resource == null ? null : localFileUri(path(resource));
      final owner = item['owner'];
      expect(configuration.rootForResource(uri),
          owner == null ? null : path(owner as String));
      final layers = configuration.forResource(uri);
      final source = ConfigurationLayer.values.byName(item['source'] as String);
      final tabSize = layers.inspect('editor.tabSize');
      expect((tabSize.value, tabSize.source), (item['tabSize'], source));
      expect(tabSize.layerValues, {
        ConfigurationLayer.defaults: 4,
        ConfigurationLayer.user: 2,
        if (item['mode'] == 'multi') ConfigurationLayer.workspace: 6,
        if (item['mode'] == 'single') ConfigurationLayer.workspace: 8,
        if (source == ConfigurationLayer.folder)
          ConfigurationLayer.folder: item['tabSize'],
      });

      final compact = layers.inspect('explorer.compactFolders');
      expect(compact.value, item['mode'] != 'multi');
      expect(
          compact.source,
          item['mode'] == 'empty'
              ? ConfigurationLayer.user
              : ConfigurationLayer.workspace);
      expect(
          compact.layerValues.containsKey(ConfigurationLayer.folder), isFalse);
      final updateMode = layers.inspect('update.mode');
      expect((updateMode.value, updateMode.source),
          ('manual', ConfigurationLayer.user));
      expect(updateMode.layerValues, {
        ConfigurationLayer.defaults: 'default',
        ConfigurationLayer.user: 'manual',
      });
      for (final (key, value) in [
        ('git.path', 'user-git'),
        ('security.allowedUNCHosts', ['user']),
      ]) {
        final result = layers.inspect(key);
        expect(result.value, value);
        expect(result.source, ConfigurationLayer.user);
        expect(
            result.layerValues.keys,
            everyElement(isIn([
              ConfigurationLayer.defaults,
              ConfigurationLayer.user,
            ])));
      }
      final emmet = layers.inspect('emmet.extensionsPath');
      expect(emmet.source, source);
      expect(
          emmet.value,
          switch (source) {
            ConfigurationLayer.folder => folders[owner]['emmet.extensionsPath'],
            ConfigurationLayer.workspace when item['mode'] == 'single' => [
                'left'
              ],
            ConfigurationLayer.workspace => ['workspace'],
            _ => ['user'],
          });
      final excludes = layers.inspect('files.exclude');
      final selectedFolder = item['mode'] == 'single' ? 'left/same' : owner;
      if (folders[selectedFolder]?['files.exclude']
          case final Map<String, dynamic> values) {
        expect(excludes.value, containsPair(values.keys.single, true));
        expect(
            excludes.source,
            item['mode'] == 'single'
                ? ConfigurationLayer.workspace
                : ConfigurationLayer.folder);
      } else {
        expect(excludes.source, ConfigurationLayer.defaults);
      }
    });
  }

  test('parity-cfg-06 forbidden project values fall back to defaults', () {
    const layers = ConfigurationLayers(
      workspace: {'update.mode': 'start'},
      folder: {'update.mode': null},
    );
    final result = layers.inspect('update.mode');
    expect((result.value, result.source),
        ('default', ConfigurationLayer.defaults));
    expect(result.layerValues, {ConfigurationLayer.defaults: 'default'});
  });

  test('parity-cfg-06 nonlocal and invalid URIs use the workspace layer', () {
    final configuration = settings(manifest.roots);
    for (final uri in [
      'untitled:Untitled-1',
      'https://example.invalid/left/same/file.txt',
      'file:///left/same/%ZZ',
      '${localFileUri(path('left/same/file.txt'))}#fragment',
    ]) {
      expect(configuration.rootForResource(uri), isNull);
      expect(configuration.forResource(uri).getValue('editor.tabSize'), 6);
    }
    final variedCase = localFileUri(path('LEFT/SAME/file.txt'));
    expect(configuration.rootForResource(variedCase),
        Platform.isWindows ? path('left/same') : null);
  });

  testWidgets(
      'parity-cfg-06 switching active editors preserves Explorer root filters',
      (tester) async {
    final left = path('left/same');
    final right = path('right/same');
    for (final (root, contents) in [(left, 'left'), (right, 'right')]) {
      for (final file in ['open.txt', 'left-hidden.txt', 'right-hidden.txt']) {
        File(p.join(root, file)).writeAsStringSync(contents);
      }
    }

    tester.view.physicalSize = const Size(1150, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: manifest.path,
        layoutStore: LayoutStore(path: path('layout.json')),
        sessionStore: SessionStore(path: path('session.json')),
        keybindingsStore: KeybindingsStore(path: path('keys.json')),
        recentHistoryPath: path('recent.json'),
      ),
    ));
    await tester.pumpAndSettle();

    Finder row(String root, String file) => find.byWidgetPredicate((widget) {
          final key = widget.key;
          if (key is! ValueKey<(String, String)>) return false;
          final (parent, resource) = key.value;
          return nativeTestPath(parent) == nativeTestPath(root) &&
              nativeTestPath(resource) == nativeTestPath(p.join(root, file));
        });
    void expectFilters() {
      expect(row(left, 'left-hidden.txt'), findsNothing);
      expect(row(left, 'right-hidden.txt'), findsOneWidget);
      expect(row(right, 'right-hidden.txt'), findsNothing);
      expect(row(right, 'left-hidden.txt'), findsOneWidget);
    }

    expectFilters();
    for (final (root, contents) in [
      (left, 'left'),
      (right, 'right'),
      (left, 'left')
    ]) {
      await tester.tap(row(root, 'open.txt'));
      await tester.pumpAndSettle();
      final editor =
          tester.widget<RustTextInputField>(find.byType(RustTextInputField));
      expect(editor.inputWindow.document.resync().content, contents);
      expectFilters();
    }
  });
}
