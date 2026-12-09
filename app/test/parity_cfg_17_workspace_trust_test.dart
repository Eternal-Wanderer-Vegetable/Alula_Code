import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/workspace_file.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory fixture;
  late String appData;
  late WorkspaceTrustStore store;

  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('parity-cfg-17-');
    appData = p.join(fixture.path, 'app-data');
    store = WorkspaceTrustStore(applicationDataDirectory: appData);
  });
  tearDown(() => fixture.delete(recursive: true));

  String path(List<String> parts) => p.joinAll([fixture.path, ...parts]);
  String source(String path) => localFileUri(
      Platform.isMacOS ? path.toLowerCase() : localFilePathKey(path));

  test('parity-cfg-17 selects the closest ancestor at a segment boundary',
      () async {
    final parent = path(['trusted parent']);
    final project = p.join(parent, 'project');
    final nested = p.join(project, 'nested');
    final peer = path(['elsewhere', 'project']);
    for (final folder in [
      nested,
      peer,
      path(['trusted parent extra'])
    ]) {
      await Directory(folder).create(recursive: true);
    }

    await store.setTrust(parent, trusted: true);
    await store.setTrust(nested, trusted: true);
    final trust = await store.load();
    expect(trust.sourceForUri(localFileUri(parent)), source(parent));
    expect(trust.sourceForUri(localFileUri(project)), source(parent));
    expect(
      trust.sourceForUri('${localFileUri(p.join(nested, '样本 #.txt'))}?q=1#L2'),
      source(nested),
    );
    expect(trust.sourceForUri(localFileUri(peer)), isNull);
    expect(trust.sourceForUri(localFileUri(path(['trusted parent extra']))),
        isNull);
    expect(trust.isWorkspaceTrusted(WorkspaceRoots.folder(project)), isTrue);
    expect(trust.isWorkspaceTrusted(WorkspaceRoots.folder(peer)), isFalse);
  });

  test('parity-cfg-17 normalizes supported path and URI variants', () async {
    final parent = path(['trust space']);
    final uri = localFileUri(parent);
    await store.setTrust(parent, trusted: true);
    await store.setTrust('$parent${p.separator}', trusted: true);
    final trust = await store.load();
    expect(trust.trustedUris, [source(parent)]);
    expect(trust.sourceForUri('$uri/./child/'), source(parent));
    expect(trust.sourceForUri('$uri/%2E%2E/other'), isNull);
    expect(trust.sourceForUri('$uri/child%2Fencoded'), isNull);
    expect(trust.sourceForUri('$uri/child%00encoded'), isNull);
    expect(trust.sourceForUri('vscode-remote://host/trust%20space'), isNull);
    await expectLater(
        store.setTrust('relative', trusted: true), throwsFormatException);

    if (Platform.isWindows) {
      final variant = localFileUri(parent.toUpperCase());
      expect(trust.sourceForUri(variant), source(parent));
      expect(
          trust.sourceForUri(
              variant.replaceFirst('file:///', 'file://localhost/')),
          source(parent));
      expect(trust.sourceForUri('$uri/%2E%2E%5Celsewhere'), isNull);
      await store.setTrust(r'\\Server\Share\Area', trusted: true);
      await store.setTrust(r'\\?\UNC\server\share\area', trusted: true);
      await store.setTrust('//SERVER/SHARE/AREA/', trusted: true);
      final withUnc = await store.load();
      expect(withUnc.trustedUris, [source(parent), 'file://server/share/area']);
      expect(withUnc.sourceForUri('file:////SERVER/SHARE/area/child'),
          'file://server/share/area');
      expect(withUnc.sourceForUri('file://server/other/area/child'), isNull);
      expect(withUnc.sourceForUri('file:///server/share/area/child'), isNull);
      return;
    }

    expect(
        trust.sourceForUri(uri.replaceFirst('file:///', 'file://localhost/')),
        source(parent));
    expect(trust.sourceForUri(localFileUri(path(['TRUST SPACE']))),
        Platform.isMacOS ? source(parent) : isNull);
    expect(trust.sourceForUri(uri.replaceFirst('file:///', 'file://other/')),
        isNull);
  });

  test('parity-cfg-17 recomputes saved workspace trust from all live roots',
      () async {
    final parent = path(['trusted']);
    final project = p.join(parent, 'project');
    final nested = p.join(project, 'nested');
    final peer = path(['elsewhere', 'project']);
    final manifest = File(p.join(parent, 'session.code-workspace'));
    final outsideManifest = File(path(['elsewhere', 'session.code-workspace']));
    for (final file in [manifest, outsideManifest]) {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({
        'folders': [
          {'path': project, 'name': 'duplicate'},
          {'path': nested, 'name': 'duplicate'},
        ],
      }));
    }
    final workspace = WorkspaceFile.read(manifest.path);
    final initial = await store.load();
    expect(initial.isWorkspaceTrusted(const WorkspaceRoots.empty()), isTrue);
    expect(
        initial.isWorkspaceTrusted(workspace.roots,
            workspaceFilePath: workspace.path),
        isFalse);

    await store.setTrust(parent, trusted: true);
    final trust = await store.load();
    bool trusted(WorkspaceRoots roots) =>
        trust.isWorkspaceTrusted(roots, workspaceFilePath: workspace.path);

    final mixed = workspace.roots.add(peer);
    expect(trusted(workspace.roots), isTrue);
    expect(trusted(mixed), isFalse);
    expect(trusted(mixed.move(peer, project, after: false)), isFalse);
    expect(trusted(mixed.remove(peer)), isTrue);
    final outside = WorkspaceFile.read(outsideManifest.path);
    expect(
        trust.isWorkspaceTrusted(outside.roots,
            workspaceFilePath: outside.path),
        isFalse);
    expect(trust.isWorkspaceTrusted(outside.roots), isTrue);
    expect(trust.trustedUris, [source(parent)]);
  });

  test('parity-cfg-17 restarts with revoked trust despite workspace settings',
      () async {
    final parent = path(['trusted']);
    final project = p.join(parent, 'project');
    final nested = p.join(project, 'nested');
    final manifest = File(p.join(parent, 'session.code-workspace'));
    await Directory(nested).create(recursive: true);
    final workspaceData = {
      'version': 1,
      'trustedUris': [localFileUri(parent)],
      'folders': [
        {'path': project},
        {'path': nested},
      ],
      'settings': {
        'security.workspace.trust.enabled': false,
        'security.workspace.trust.trustedFolders': [parent],
      },
    };
    await manifest.writeAsString(jsonEncode(workspaceData));
    final settings = File(p.join(project, '.vscode', 'settings.json'));
    await settings.parent.create();
    await settings.writeAsString(jsonEncode(workspaceData['settings']));

    await store.setTrust(parent, trusted: true);
    await store.setTrust(nested, trusted: true);
    final actor = await _writeActor(fixture);
    expect(await _actor(actor, [appData, 'read', manifest.path]),
        [true, true, true]);
    await _actor(actor, [appData, 'revoke', parent]);
    // Rewriting the manifest after the revoke still cannot grant trust.
    await manifest.writeAsString(
        '// rewritten after revocation\n${jsonEncode(workspaceData)}');
    expect(await _actor(actor, [appData, 'read', manifest.path]),
        [false, false, true]);
    expect((await store.load()).trustedUris, [source(nested)]);
  });

  test('parity-cfg-17 preserves independent grants across concurrent writers',
      () async {
    final actor = await _writeActor(fixture);
    final paths = [
      path(['first process']),
      path(['second process']),
      path(['first store']),
      path(['second store']),
    ];
    await Future.wait([
      _actor(actor, [appData, 'grant', paths[0]]),
      _actor(actor, [appData, 'grant', paths[1]]),
      store.setTrust(paths[2], trusted: true),
      WorkspaceTrustStore(applicationDataDirectory: appData)
          .setTrust(paths[3], trusted: true),
    ]);
    expect(
        (await store.load()).trustedUris, unorderedEquals(paths.map(source)));
  });

  test('parity-cfg-17 ignores uncommitted and invalid grants', () async {
    final parent = path(['trusted']);
    final file = File(p.join(appData, 'workspace-trust.json'));
    final temporary = File('${file.path}.tmp');
    await store.setTrust(parent, trusted: true);
    final original = await file.readAsString();
    final blockedTemporary = await Directory(temporary.path).create();
    await expectLater(store.setTrust(parent, trusted: false),
        throwsA(isA<FileSystemException>()));
    expect((await store.load()).trustedUris, [source(parent)]);
    await blockedTemporary.delete();

    await store.setTrust(parent, trusted: false);
    await temporary.writeAsString(original);
    await File('${file.path}.bak').writeAsString(original);
    expect((await store.load()).trustedUris, isEmpty);
    await file
        .writeAsString(original.replaceFirst('"version":1', '"version":2'));
    expect((await store.load()).trustedUris, isEmpty);
    await expectLater(
        store.setTrust(parent, trusted: true), throwsFormatException);
    expect(await file.readAsString(), contains('"version":2'));
    await file.writeAsString('{"version":1,"trustedUris":[');
    expect((await store.load()).trustedUris, isEmpty);
  });
}

Future<File> _writeActor(Directory fixture) =>
    File(p.join(fixture.path, 'trust_actor.dart')).writeAsString(r'''
import 'dart:convert';
import 'package:alula_app/workbench/workspace_file.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workspace/local_file_uri.dart';

Future<void> main(List<String> args) async {
  final store = WorkspaceTrustStore(applicationDataDirectory: args[0]);
  if (args[1] != 'read') {
    await store.setTrust(args[2], trusted: args[1] == 'grant');
    return;
  }
  final workspace = WorkspaceFile.read(args[2]);
  final trust = await store.load();
  print(jsonEncode([
    trust.isWorkspaceTrusted(workspace.roots, workspaceFilePath: workspace.path),
    for (final root in workspace.roots.paths)
      trust.sourceForUri(localFileUri(root)) != null,
  ]));
}
''');

Future<Object?> _actor(File actor, List<String> arguments) async {
  final flutter = Platform.environment['FLUTTER_ROOT'];
  final dart = flutter == null
      ? 'dart'
      : p.join(flutter, 'bin', 'cache', 'dart-sdk', 'bin',
          Platform.isWindows ? 'dart.exe' : 'dart');
  final packages = p.absolute(p.join('.dart_tool', 'package_config.json'));
  final result = await Process.run(
      dart, ['--packages=$packages', actor.path, ...arguments]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  final output = (result.stdout as String).trim();
  return output.isEmpty ? null : jsonDecode(output);
}
