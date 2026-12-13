import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/language_provider_registry.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

typedef _Json = Map<String, Object?>;

const _capability = LanguageCapability<String>('hover');
const _hoverSetting = 'editor.hover.enabled';

LanguageDocumentSelector _filter(Object? selector) {
  if (selector is String) return LanguageDocumentSelector(languageId: selector);
  final fields = selector as _Json;
  final pattern = fields['pattern'];
  return LanguageDocumentSelector(
    languageId: fields['language'] as String?,
    scheme: fields['scheme'] as String?,
    pattern:
        pattern is _Json ? pattern['pattern'] as String : pattern as String?,
    patternBase: pattern is _Json
        ? Uri.file(pattern['base'] as String, windows: false)
        : null,
    notebookType: fields['notebookType'] as String?,
    accessesUnsynchronizedDocuments: fields['hasAccessToAllModels'] == true,
    exclusive: fields['exclusive'] == true,
  );
}

LanguageProviderContext _context(_Json row) {
  final notebook = row['notebookResource'] as String?;
  return LanguageProviderContext(
    resource: Uri.parse(row['resource'] as String),
    languageId: row['language'] as String? ?? 'typescript',
    workspaceTrusted: true,
    synchronized: row['synchronized'] != false,
    notebookResource: notebook == null ? null : Uri.parse(notebook),
    notebookType: row['notebookType'] as String?,
  );
}

void main() {
  const fixturePath = '../tools/vscode-parity/fixtures/lng-05/registry.json';

  test(
      'matches fixed Code-OSS scores, ordering, exclusivity and duplicate disposal',
      () {
    final fixture = jsonDecode(File(fixturePath).readAsStringSync()) as _Json;
    expect(fixture['sourceRef'], '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
    for (final row in (fixture['scores'] as List).cast<_Json>()) {
      final selector = row['selector'];
      final filters = selector is List
          ? selector.map(_filter).toList()
          : [_filter(selector)];
      final scores = filters.map((filter) => filter.score(_context(row)));
      expect(scores.reduce((a, b) => a > b ? a : b), row['score'],
          reason: '$row');
    }

    final registry = LanguageProviderRegistry<LanguageProviderContext>();
    addTearDown(registry.dispose);
    final handles = [
      for (final entry in (fixture['registrations'] as List).cast<_Json>())
        registry.register(
          capability: _capability,
          implementation: entry['id'] as String,
          selector: [_filter(entry['selector'])],
          origin: entry['builtIn'] == true
              ? LanguageProviderOrigin.bundled
              : LanguageProviderOrigin.additional,
        ),
    ];
    for (final row in (fixture['orders'] as List).cast<_Json>()) {
      if (row['disposed'] case final int index) {
        handles[index]();
        handles[index]();
      }
      final matches = registry.ordered(
        _capability,
        _context(row),
        recursive: row['recursive'] == true,
      );
      expect(matches.map((match) => match.implementation), row['result'],
          reason: '$row');
    }
  });

  test(
      'capability changes track two folders, untitled, effective settings and trust',
      () async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-provider-registry');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    final manifest = p.join(scratch.path, 'work.code-workspace');
    final store = WorkspaceTrustStore(
      applicationDataDirectory: p.join(scratch.path, 'profile'),
    );
    final roots = WorkspaceRoots.untitled([left, right]);
    final registry = LanguageProviderRegistry<LanguageProviderContext>();
    addTearDown(registry.dispose);
    var ready = true;
    var rightEnabled = false;
    var notifications = 0;
    registry.addListener(() => notifications++);
    final remove = registry.register(
      capability: _capability,
      implementation: 'external',
      origin: LanguageProviderOrigin.additional,
      selector: [
        LanguageDocumentSelector(languageId: 'typescript', scheme: 'file')
      ],
      requiresTrust: true,
      isEnabled: (document) =>
          ready && document.readSetting?.call(_hoverSetting) == true,
    );
    registry.register(
      capability: _capability,
      implementation: 'untitled',
      origin: LanguageProviderOrigin.bundled,
      selector: [
        LanguageDocumentSelector(languageId: 'typescript', scheme: 'untitled')
      ],
    );

    final leftFile = localFileUri(p.join(left, 'demo.ts'));
    final rightFile = localFileUri(p.join(right, 'demo.ts'));
    Future<void> select(String uri, {String language = 'typescript'}) async {
      final snapshot = await store.load();
      final trusted = snapshot.isWorkspaceTrusted(
        roots,
        workspaceFilePath: manifest,
      );
      final configuration = WorkspaceConfiguration(
        roots: roots,
        workspaceTrusted: trusted,
        folders: {
          left: {_hoverSetting: true},
          right: {_hoverSetting: rightEnabled},
        },
      );
      registry.updateContext(LanguageProviderContext(
        resource: Uri.parse(uri),
        languageId: language,
        workspaceTrusted: trusted,
        readSetting: (key) =>
            configuration.forResource(uri).getValue(key, languageId: language),
      ));
    }

    List<String> active() => registry
        .active(_capability)
        .map((provider) => provider.implementation)
        .toList();

    await select(leftFile);
    expect(active(), isEmpty);
    expect(notifications, 0);
    await store.setTrustForPaths([left, right, manifest], trusted: true);
    await select(leftFile);
    expect(active(), ['external']);
    expect(notifications, 1);
    await select(leftFile);
    expect(notifications, 1);
    await select(rightFile);
    expect(active(), isEmpty);
    expect(notifications, 2);
    rightEnabled = true;
    await select(rightFile);
    expect(active(), ['external']);
    expect(notifications, 3);
    ready = false;
    await select(rightFile);
    expect(active(), isEmpty);
    ready = true;
    await select(rightFile);
    expect(active(), ['external']);
    await select(rightFile, language: 'plaintext');
    expect(active(), isEmpty);
    await select('untitled:Untitled-1');
    expect(active(), ['untitled']);
    await store.setTrust(right, trusted: false);
    await select('untitled:Untitled-1');
    expect(active(), ['untitled']);
    await select(leftFile);
    expect(active(), isEmpty);
    await store.setTrust(right, trusted: true);
    await select(leftFile);
    expect(active(), ['external']);
    remove();
    expect(active(), isEmpty);
    final afterRemoval = notifications;
    remove();
    expect(notifications, afterRemoval);
  });
}
