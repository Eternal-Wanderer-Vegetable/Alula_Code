import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'bundled_snippets.dart';
import 'pinned_builtin_extensions.dart';
import 'profile_extension_state.dart';
import 'product_icon_theme.dart';
import 'user_language_snippets.dart';

const _manifestLimit = 128 * 1024;
const _snippetLimit = 1024 * 1024;
const _pickerByteLimit = 8 * _snippetLimit;
const _pickerItemLimit = 2048;

typedef _SnippetContribution = ({String path, String? language});
typedef ProfileJsonConfiguration = ({
  Map<String, Map<String, Object?>> settings,
  Map<String, Object?> schemas,
});

class ProfileExtensionInstallation {
  const ProfileExtensionInstallation._({
    required this.id,
    required this.version,
    this.displayName,
    this.bundled = false,
    this.available = false,
    this.defaultApplicationScoped = false,
    List<_SnippetContribution> snippets = const [],
    this.productIconThemes = const [],
    this.configuration = const {},
    this.taskDefinitions = const [],
    this.debuggers = const [],
    this.root,
  }) : _snippets = snippets;

  final String id;
  final String version;
  final String? displayName;
  final bool bundled;

  /// Availability of a supported contribution in the current build.
  final bool available;
  final bool defaultApplicationScoped;
  final List<_SnippetContribution> _snippets;
  final List<ProductIconThemeContribution> productIconThemes;
  final Map<String, Map<String, Object?>> configuration;
  final List<Map<String, Object?>> taskDefinitions;
  final List<Map<String, Object?>> debuggers;
  final String? root;

  bool get canShare => !bundled && !defaultApplicationScoped;
  bool supportsVersion(ProfileExtensionSelection? requested) =>
      requested?.version == null || requested!.version == version;

  ProfileExtensionSelection get reference =>
      ProfileExtensionSelection(id: id, displayName: displayName);
}

Future<List<ProfileExtensionInstallation>> readProfileExtensionInventory(
  AssetBundle assets,
  String localDirectory,
) async {
  final bundledIds = <String>{};
  try {
    final data = jsonDecode(await assets.loadString(bundledSnippetCatalog));
    if (data case {'contributions': final List rows}) {
      for (final row in rows) {
        if (row case {'extension': final String id}) bundledIds.add(id);
      }
    }
  } on FormatException {
    // Continue to show the pinned reference if its local contribution list fails.
  } on FlutterError {
    // A build without the catalogue has no bundled snippet contributions.
  }
  return [
    for (final MapEntry(:key, :value) in pinnedBuiltinExtensionVersions.entries)
      ProfileExtensionInstallation._(
        id: key,
        version: value,
        bundled: true,
        available: bundledIds.contains(key),
      ),
    ...await compute(_readLocalExtensions, localDirectory),
  ];
}

Future<List<BundledSnippet>> readLocalExtensionSnippets(
  String directory,
  ProfileExtensionState state, {
  required String? language,
  required String documentLanguage,
  required String resourcePath,
  required bool fileTemplatesOnly,
}) {
  final selected = {
    for (final id in state.ids)
      if (!pinnedBuiltinExtensionVersions.containsKey(id) &&
          state.isEnabled(id))
        id: state.selection(id)?.version,
  };
  if (selected.isEmpty) return Future.value(const []);
  return Isolate.run(() async {
    final rows = <BundledSnippet>[];
    var remainingBytes = _pickerByteLimit;
    for (final extension in await _readLocalExtensions(directory)) {
      if (!selected.containsKey(extension.id) ||
          (selected[extension.id] != null &&
              selected[extension.id] != extension.version)) {
        continue;
      }
      for (final contribution in extension._snippets) {
        final id = contribution.language ?? language ?? documentLanguage;
        if (language != null &&
            contribution.language != null &&
            contribution.language != language) {
          continue;
        }
        try {
          final file = File(contribution.path).resolveSymbolicLinksSync();
          if (!p.isWithin(extension.root!, file)) continue;
          final maxSize =
              remainingBytes < _snippetLimit ? remainingBytes : _snippetLimit;
          final read = _readBytesBounded(file, maxSize);
          remainingBytes -= read.length;
          for (final snippet in parseUserLanguageSnippets(utf8.decode(read))) {
            if ((!fileTemplatesOnly || snippet.isFileTemplate) &&
                snippet.appliesTo(id, resourcePath,
                    languageFile: contribution.language != null)) {
              rows.add(BundledSnippet(
                language: id,
                languageName: UserLanguageSnippets.languages[id] ?? id,
                extension: extension.id,
                snippet: snippet,
              ));
              if (rows.length == _pickerItemLimit) return rows;
            }
          }
          if (remainingBytes == 0) return rows;
        } on FileSystemException {
          // An extension may have been removed while the picker was opening.
        } on FormatException {
          // A malformed contribution does not block the other snippets.
        }
      }
    }
    return rows;
  });
}

Future<List<ProductIconThemeContribution>> readLocalProductIconThemes(
  String directory,
  ProfileExtensionState state,
) {
  if (state.ids.isEmpty) return Future.value(const []);
  return Isolate.run(() async {
    final themes = <String, ProductIconThemeContribution>{};
    for (final extension in await _readLocalExtensions(directory)) {
      if (!state.isEnabled(extension.id) ||
          !extension.supportsVersion(state.selection(extension.id))) {
        continue;
      }
      for (final theme in extension.productIconThemes) {
        themes.putIfAbsent(theme.id, () => theme);
      }
    }
    return themes.values.toList()
      ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  });
}

List<ProductIconThemeContribution> _productIconThemes(String root, Object? contributions) {
  if (contributions is! List) return const [];
  final themes = <ProductIconThemeContribution>[];
  for (final value in contributions.take(64)) {
    if (value case {'id': final String id, 'path': final String path}
        when id.trim().isNotEmpty && id.length <= 128 &&
            id != defaultProductIconThemeId && !p.isAbsolute(path) && path.length <= 512) {
      final resolved = p.normalize(p.join(root, path));
      if (!p.isWithin(root, resolved)) continue;
      final label = value['label'];
      final description = value['description'];
      themes.add((
        id: id,
        label: label is String && label.isNotEmpty && label.length <= 256 ? label : p.basename(path),
        description: description is String && description.length <= 256 ? description : null,
        root: root,
        path: resolved,
      ));
    }
  }
  return themes;
}

Future<ProfileJsonConfiguration> readLocalExtensionConfiguration(
    String directory, ProfileExtensionState state) {
  final selected = {
    for (final id in state.ids)
      if (!pinnedBuiltinExtensionVersions.containsKey(id) &&
          state.isEnabled(id))
        id: state.selection(id)?.version,
  };
  final disabledBuiltIns = [
    for (final MapEntry(:key, :value) in pinnedBuiltinExtensionVersions.entries)
      if (!state.isEnabled(key, builtIn: true) ||
          (state.selection(key)?.version != null &&
              state.selection(key)?.version != value))
        key,
  ];
  if (selected.isEmpty) {
    return Future.value((
      settings: const <String, Map<String, Object?>>{},
      schemas: <String, Object?>{
        if (disabledBuiltIns.isNotEmpty) 'disabledBuiltIns': disabledBuiltIns
      },
    ));
  }
  return Isolate.run(() async {
    final settings = <String, Map<String, Object?>>{};
    final tasks = <Map<String, Object?>>[];
    final debuggers = <Map<String, Object?>>[];
    var remainingBytes = _manifestLimit;

    bool reserve(Object value) {
      final size = utf8.encode(jsonEncode(value)).length;
      if (size > remainingBytes) return false;
      remainingBytes -= size;
      return true;
    }

    for (final extension in await _readLocalExtensions(directory,
        configurationSelections: selected)) {
      for (final MapEntry(:key, :value) in extension.configuration.entries) {
        if (settings.length == 256) break;
        if (!settings.containsKey(key) && reserve({key: value})) {
          settings[key] = value;
        }
      }
      for (final task in extension.taskDefinitions) {
        if (tasks.length == 64) break;
        if (reserve(task)) tasks.add(task);
      }
      for (final debugger in extension.debuggers) {
        if (debuggers.length == 48) break;
        if (reserve(debugger)) debuggers.add(debugger);
      }
    }
    return (
      settings: settings,
      schemas: {
        if (disabledBuiltIns.isNotEmpty) 'disabledBuiltIns': disabledBuiltIns,
        if (tasks.isNotEmpty) 'tasks': tasks,
        if (debuggers.isNotEmpty) 'debuggers': debuggers,
      },
    );
  });
}

Map<String, Map<String, Object?>> _configurationProperties(Object? value) {
  final nodes = value is List ? value.take(32) : [value];
  final settings = <String, Map<String, Object?>>{};
  for (final node in nodes) {
    if (node is! Map || node['properties'] is! Map) continue;
    for (final MapEntry(:key, :value) in (node['properties'] as Map).entries) {
      if (settings.length == 128) return settings;
      if (key is! String ||
          key.isEmpty ||
          key.length > 256 ||
          key.startsWith('[') ||
          key == r'$schema' ||
          value is! Map<String, Object?>) {
        continue;
      }
      settings.putIfAbsent(key, () => {'scope': 'window', ...value});
    }
  }
  return settings;
}

Future<List<ProfileExtensionInstallation>> _readLocalExtensions(
    String directory,
    {Map<String, String?> configurationSelections = const {}}) async {
  final root = Directory(directory);
  final installations = <String, ProfileExtensionInstallation>{};
  if (!await root.exists()) return const [];
  try {
    await for (final entry in root.list(followLinks: false).take(256)) {
      if (entry is! Directory) continue;
      try {
        final local = entry.resolveSymbolicLinksSync();
        final manifestPath =
            File(p.join(local, 'package.json')).resolveSymbolicLinksSync();
        if (!p.isWithin(local, manifestPath)) continue;
        final manifest = jsonDecode(_readBounded(manifestPath, _manifestLimit));
        if (manifest
            case {
              'publisher': final String publisher,
              'name': final String name,
              'version': final String version,
            } when version.isNotEmpty && version.length <= 128) {
          final id = profileExtensionId('$publisher.$name');
          if (pinnedBuiltinExtensionVersions.containsKey(id)) continue;
          final contributions = manifest['contributes'];
          final snippets = <_SnippetContribution>[];
          if (contributions is Map && contributions['snippets'] is List) {
            for (final contribution
                in (contributions['snippets'] as List).take(64)) {
              if (contribution case {'path': final String path}
                  when !p.isAbsolute(path) && path.length <= 512) {
                final resolved = p.normalize(p.join(local, path));
                if (!p.isWithin(local, resolved)) continue;
                try {
                  final file = File(resolved).resolveSymbolicLinksSync();
                  final stat = FileStat.statSync(file);
                  if (!p.isWithin(local, file) ||
                      stat.type != FileSystemEntityType.file ||
                      stat.size > _snippetLimit) {
                    continue;
                  }
                  final language = contribution['language'];
                  snippets.add((
                    path: resolved,
                    language: language is String ? language : null,
                  ));
                } on FileSystemException {
                  // A package can remain installed with missing contribution files.
                }
              }
            }
          }
          final productIcons = _productIconThemes(
            local,
            contributions is Map ? contributions['productIconThemes'] : null,
          );
          final configuration =
              contributions is Map ? contributions['configuration'] : null;
          final taskDefinitions =
              contributions is Map ? contributions['taskDefinitions'] : null;
          final debuggers =
              contributions is Map ? contributions['debuggers'] : null;
          final selectedVersion = configurationSelections[id];
          final includeConfiguration =
              configurationSelections.containsKey(id) &&
                  (selectedVersion == null || selectedVersion == version);
          final displayName = manifest['displayName'];
          final applicationScoped = contributions is Map &&
              contributions['localizations'] is List &&
              (contributions['localizations'] as List).isNotEmpty;
          final installation = ProfileExtensionInstallation._(
            id: id,
            version: version,
            displayName: displayName is String && displayName.length <= 256
                ? displayName
                : null,
            available: snippets.isNotEmpty ||
                productIcons.isNotEmpty ||
                configuration is Map ||
                configuration is List ||
                taskDefinitions is List ||
                debuggers is List,
            defaultApplicationScoped: applicationScoped,
            snippets: snippets,
            productIconThemes: productIcons,
            configuration: includeConfiguration
                ? _configurationProperties(configuration)
                : const {},
            taskDefinitions: includeConfiguration && taskDefinitions is List
                ? taskDefinitions
                    .whereType<Map<String, Object?>>()
                    .take(64)
                    .toList()
                : const [],
            debuggers: includeConfiguration && debuggers is List
                ? debuggers.whereType<Map<String, Object?>>().take(48).toList()
                : const [],
            root: local,
          );
          // A deterministic result if more than one folder claims the same ID.
          final existing = installations[id];
          if (existing == null || local.compareTo(existing.root!) < 0) {
            installations[id] = installation;
          }
        }
      } on FileSystemException {
        // Other installed packages remain usable during a concurrent update.
      } on FormatException {
        // Ignore an incomplete manifest rather than treating it as installed.
      }
    }
  } on FileSystemException {
    // An unavailable local directory still permits reading the shipped catalogue.
  }
  return installations.values.toList()..sort((a, b) => a.id.compareTo(b.id));
}

String _readBounded(String path, int limit) =>
    utf8.decode(_readBytesBounded(path, limit));

List<int> _readBytesBounded(String path, int limit) {
  final file = File(path);
  if (file.statSync().type != FileSystemEntityType.file) {
    throw FileSystemException('扩展资源必须是普通文件。', path);
  }
  final handle = file.openSync();
  try {
    final bytes = handle.readSync(limit + 1);
    if (bytes.length > limit) throw const FormatException('扩展文件过大。');
    return bytes;
  } finally {
    handle.closeSync();
  }
}
