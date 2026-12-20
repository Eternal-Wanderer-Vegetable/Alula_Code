import 'dart:convert';

import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import '../workbench/workspace_configuration.dart';
import '../workspace/local_file_uri.dart';
import 'git_cli.dart';

/// Capture the effective settings once per workspace/settings change. Ordinary
/// editor events never read a directory or walk configuration synchronously.
class GitScanPlan {
  GitScanPlan._(
      this._options, this.firstFolder, this.looseFiles, this._parentModes);
  final List<String> _parentModes;
  final Map<String, Object?> _options;
  final String? firstFolder;
  final bool looseFiles;
  late final String identity = jsonEncode([looseFiles, _options, _parentModes]);

  factory GitScanPlan.from(WorkspaceConfiguration configuration,
      {Set<String> unavailable = const {}}) {
    final trusted = configuration.workspaceTrusted;
    final window =
        trusted ? configuration.forResource() : configuration.forUser();
    final mode = window.getValue('git.autoRepositoryDetection');
    final children = mode == true || mode == 'subFolders';
    List<String> paths(Object? value) => value is List
        ? value
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .take(129)
            .toList()
        : const [];
    final modes = <String>[];
    final folders = <Map<String, Object?>>[];
    for (final root in configuration.roots.paths) {
      if (unavailable.contains(root)) continue;
      final settings =
          trusted ? configuration.forResource(localFileUri(root)) : window;
      if (settings.getValue('git.enabled') == false) continue;
      final depth = settings.getValue('git.repositoryScanMaxDepth');
      final parent = settings.getValue('git.openRepositoryInParentFolders');
      modes.add(parent is String ? parent : 'prompt');
      folders.add({
        'path': root,
        'depth':
            children ? (depth is num ? depth.toInt().clamp(-1, 4096) : 1) : 0,
        'include': children
            ? paths(settings.getValue('git.scanRepositories'))
            : const <String>[],
        'skip': paths(settings.getValue('git.repositoryScanIgnoredFolders')),
      });
      if (folders.length == 65) break; // one extra to signal truncation
    }
    return GitScanPlan._({
      'folders': folders,
      'ignored': paths(window.getValue('git.ignoredRepositories')),
      'detectEditor': trusted && (mode == true || mode == 'openEditors'),
    },
        folders.firstOrNull?['path'] as String?,
        configuration.roots.paths.isEmpty && !configuration.roots.isUntitled,
        modes);
  }

  Future<GitRepositories> discover(
    AlulaGitRunner commands, {
    required String? activeFile,
    required GitCli Function(String) query,
    Future<Iterable<String>> Function()? rememberedParents,
    Iterable<String> manual = const [],
  }) async {
    if (manual.isEmpty &&
        firstFolder == null &&
        (!looseFiles || activeFile == null)) {
      return const GitRepositories.empty();
    }
    final result = await commands.scan({
      ..._options,
      'activeFile': activeFile,
      if (manual.isNotEmpty)
        'folders': [
          ..._options['folders'] as List,
          for (final path in manual)
            {'path': path, 'depth': 0, 'include': const [], 'skip': const []},
        ],
    });
    final roots = <String>[];
    final parents = <String>[];
    final unsafe = <String>[];
    var prompt = false;
    Iterable<String>? grants;
    final folders = (result['workspaceRoots'] as List).cast<String?>();
    String? parentMode(String candidate) {
      if (looseFiles) return null;
      String? mode;
      for (final (i, folder) in folders.indexed) {
        if (folder == null) continue;
        if (i >= _parentModes.length) {
          // An explicit open is exact. A missing marker must not promote
          // a different ancestor to an approved repository.
          if (p.equals(folder, candidate)) return null;
          continue;
        }
        if (p.equals(folder, candidate) || p.isWithin(folder, candidate)) {
          return null;
        }
        if (p.isWithin(candidate, folder)) mode ??= _parentModes[i];
      }
      return mode ?? 'prompt';
    }

    for (final candidate in (result['candidates'] as List).cast<String>()) {
      if (manual.isNotEmpty &&
          !folders.take(_parentModes.length).any((path) =>
              path != null &&
              (p.equals(candidate, path) ||
                  p.isWithin(path, candidate) ||
                  p.isWithin(candidate, path))) &&
          !manual.any((path) => p.equals(path, candidate)) &&
          !(looseFiles && activeFile != null)) {
        continue;
      }
      // A .git entry is only a hint. Never let a bogus marker open an
      // ignored ancestor, and never issue commands relative to a subfolder.
      var rejected = false;
      try {
        final root = await query(candidate).worktreeRoot(reportUnsafe: true);
        if (root == null || !p.equals(candidate, root)) continue;
      } on GitError catch (error) {
        if (error.diagnostic != 'unsafeRepository') rethrow;
        rejected = true;
      }
      final mode = parentMode(candidate);
      if (mode != null && mode != 'always') {
        grants ??= await rememberedParents?.call() ?? const <String>[];
        // Unlike workspace trust, an explicit parent grant never cascades.
        if (!grants.any((path) => p.equals(path, candidate))) {
          parents.add(candidate);
          prompt |= mode != 'never';
          continue;
        }
      }
      (rejected ? unsafe : roots).add(candidate);
    }
    return GitRepositories._(
        List.unmodifiable(roots),
        List.unmodifiable(parents),
        List.unmodifiable(unsafe),
        prompt,
        result['activeFile'] as String?,
        result['truncated'] == true,
        result['directories'] as int,
        result['entries'] as int);
  }
}

class GitRepositories {
  const GitRepositories._(this.roots, this.parents, this.unsafe, this.prompt,
      this.activeFile, this.truncated, this.directories, this.entries);
  const GitRepositories.empty()
      : this._(const [], const [], const [], false, null, false, 0, 0);
  final List<String> parents;
  final List<String> unsafe;
  final bool prompt;
  final List<String> roots;
  final String? activeFile;
  final bool truncated;
  final int directories;
  final int entries;

  String? ownerOf(String physicalPath) {
    String? owner;
    for (final root in roots) {
      if ((owner == null || root.length > owner.length) &&
          (p.isWithin(root, physicalPath) || p.equals(root, physicalPath))) {
        owner = root;
      }
    }
    return owner;
  }

  String? get activeRoot => activeFile == null ? null : ownerOf(activeFile!);
  String? get selected => activeRoot ?? roots.firstOrNull;
}
