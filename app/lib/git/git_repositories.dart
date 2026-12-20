import 'dart:convert';

import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import '../workbench/workspace_configuration.dart';
import '../workspace/local_file_uri.dart';
import 'git_cli.dart';

/// Capture the effective settings once per workspace/settings change. Ordinary
/// editor events never read a directory or walk configuration synchronously.
class GitScanPlan {
  GitScanPlan._(this._options, this.firstFolder, this.looseFiles);
  final Map<String, Object?> _options;
  final String? firstFolder;
  final bool looseFiles;
  late final String identity = jsonEncode([looseFiles, _options]);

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
    final folders = <Map<String, Object?>>[];
    for (final root in configuration.roots.paths) {
      if (unavailable.contains(root)) continue;
      final settings =
          trusted ? configuration.forResource(localFileUri(root)) : window;
      if (settings.getValue('git.enabled') == false) continue;
      final depth = settings.getValue('git.repositoryScanMaxDepth');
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
    }, folders.firstOrNull?['path'] as String?,
        configuration.roots.paths.isEmpty && !configuration.roots.isUntitled);
  }

  Future<GitRepositories> discover(
    AlulaGitRunner commands, {
    required String? activeFile,
    required GitCli Function(String) query,
  }) async {
    if (firstFolder == null && (!looseFiles || activeFile == null)) {
      return const GitRepositories.empty();
    }
    final result = await commands.scan({..._options, 'activeFile': activeFile});
    final roots = <String>[];
    for (final candidate in (result['candidates'] as List).cast<String>()) {
      // A .git entry is only a hint. Never let a bogus marker open an
      // ignored ancestor, and never issue commands relative to a subfolder.
      final root = await query(candidate).worktreeRoot();
      if (root != null &&
          p.equals(candidate, root) &&
          !roots.any((item) => p.equals(item, root))) {
        roots.add(root);
      }
    }
    return GitRepositories._(
        List.unmodifiable(roots),
        result['activeFile'] as String?,
        result['truncated'] == true,
        result['directories'] as int,
        result['entries'] as int);
  }
}

class GitRepositories {
  const GitRepositories._(this.roots, this.activeFile, this.truncated,
      this.directories, this.entries);
  const GitRepositories.empty() : this._(const [], null, false, 0, 0);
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
