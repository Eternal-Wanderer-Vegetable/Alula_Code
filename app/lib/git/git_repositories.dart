import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import '../workbench/workspace_configuration.dart';
import '../workspace/local_file_uri.dart';
import 'git_cli.dart';

part 'git_submodule_discovery.dart';

/// Capture the effective settings once per workspace/settings change. Ordinary
/// editor events never read a directory or walk configuration synchronously.
class GitScanPlan {
  GitScanPlan._(
      this._options,
      this.firstFolder,
      this.looseFiles,
      this._parentModes,
      this._limits,
      this._windowLimit,
      this._submoduleLimits,
      this._windowSubmoduleLimit);
  final List<int?> _limits;
  final int? _windowLimit;
  final List<int?> _submoduleLimits;
  final int? _windowSubmoduleLimit;
  bool get detectWorktrees =>
      _windowLimit != null || _limits.any((n) => n != null);
  bool get detectSubmodules =>
      _windowSubmoduleLimit != null || _submoduleLimits.any((n) => n != null);
  final List<String> _parentModes;
  final Map<String, Object?> _options;
  final String? firstFolder;
  final bool looseFiles;
  late final String identity = jsonEncode([
    looseFiles,
    _options,
    _parentModes,
    _limits,
    _windowLimit,
    _submoduleLimits,
    _windowSubmoduleLimit
  ]);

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
    int? limit(Object? enabled, Object? bound, [int fallback = 50]) {
      if (!trusted || enabled != true) return null;
      return bound is num && bound.isFinite
          ? bound.toInt().clamp(0, 4096)
          : fallback;
    }

    final limits = <int?>[];
    final submoduleLimits = <int?>[];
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
      limits.add(limit(settings.getValue('git.detectWorktrees'),
          settings.getValue('git.detectWorktreesLimit')));
      submoduleLimits.add(limit(settings.getValue('git.detectSubmodules'),
          settings.getValue('git.detectSubmodulesLimit'), 10));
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
    return GitScanPlan._(
        {
          'folders': folders,
          'ignored': paths(window.getValue('git.ignoredRepositories')),
          'detectEditor': trusted && (mode == true || mode == 'openEditors'),
        },
        folders.firstOrNull?['path'] as String?,
        configuration.roots.paths.isEmpty && !configuration.roots.isUntitled,
        modes,
        limits,
        limit(window.getValue('git.detectWorktrees'),
            window.getValue('git.detectWorktreesLimit')),
        submoduleLimits,
        limit(window.getValue('git.detectSubmodules'),
            window.getValue('git.detectSubmodulesLimit'), 10));
  }

  Future<GitRepositories> discover(
    AlulaGitRunner commands, {
    required String? activeFile,
    required GitCli Function(String) query,
    Future<Iterable<String>> Function()? rememberedParents,
    Iterable<String> manual = const [],
    Iterable<String> closed = const [],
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
    var overLimit = false;
    var truncated = result['truncated'] == true;
    int? limitFor(String source, List<int?> limits, int? fallback) {
      var limit = fallback;
      var longest = -1;
      for (final (i, folder) in folders.take(limits.length).indexed) {
        if (folder != null &&
            folder.length > longest &&
            (p.equals(folder, source) || p.isWithin(folder, source))) {
          limit = limits[i];
          longest = folder.length;
        }
      }
      return limit;
    }

    final ignored = (_options['ignored'] as List).cast<String>();
    if (detectWorktrees) {
      final pending = <String, GitCli>{};
      // Only expand the initial scan. A linked tree cannot discover its
      // siblings, and explicit roots always take priority over auto-detection.
      for (final source in roots) {
        final limit = limitFor(source, _limits, _windowLimit);
        if (limit == null) continue;
        final git = query(source);
        final List<GitWorktree> rows;
        try {
          rows = await git.listWorktrees();
        } on GitError {
          // Older Git versions can still provide the regular SCM provider.
          continue;
        }
        if (!p.equals(rows.first.path, source)) continue;
        overLimit |= rows.length > limit;
        for (final row in rows.take(limit).skip(1)) {
          if (row.prunable || roots.any((r) => p.equals(row.path, r))) continue;
          if (pending.length + roots.length >= 64) {
            truncated = true;
            break;
          }
          if (ignored.any((item) =>
              !p.isAbsolute(item) &&
              folders.whereType<String>().any(
                  (f) => p.equals(p.normalize(p.join(f, item)), row.path)))) {
            continue;
          }
          pending[row.path] = git;
        }
      }
      if (pending.isNotEmpty) {
        final linked = await commands.scan({
          'folders': [
            for (final path in pending.keys)
              {'path': path, 'depth': 0, 'include': const [], 'skip': const []},
          ],
          'ignored': ignored.where(p.isAbsolute).toList(),
          'detectEditor': false,
        });
        for (final path in (linked['candidates'] as List).cast<String>()) {
          final owner = pending[path];
          if (owner == null || !await File(p.join(path, '.git')).exists()) {
            continue;
          }
          try {
            if (await owner.ownsWorktree(query(path))) roots.add(path);
          } on GitError {
            continue;
          } on FileSystemException {
            continue;
          }
        }
      }
    }
    final modules = _SubmoduleDiscovery();
    await modules.expand(
      roots: roots,
      query: query,
      closed: closed,
      ignored: ignored,
      folders: folders.whereType<String>(),
      unsafe: unsafe,
      activeFile: _options['detectEditor'] == true
          ? result['activeFile'] as String?
          : null,
      limitFor: (source) =>
          limitFor(source, _submoduleLimits, _windowSubmoduleLimit),
    );
    return GitRepositories._(
        List.unmodifiable(roots),
        List.unmodifiable(parents),
        List.unmodifiable(unsafe),
        prompt,
        result['activeFile'] as String?,
        truncated || modules.truncated,
        overLimit,
        result['directories'] as int,
        result['entries'] as int,
        submoduleLimitReached: modules.overLimit,
        submoduleParents: Map.unmodifiable(modules.parents),
        submoduleLinks: Map.unmodifiable(modules.links),
        submodulePaths: Map.unmodifiable(modules.paths),
        boundaries: Set.unmodifiable(modules.boundaries),
        closed: Set.unmodifiable(closed.map(localFilePathKey)));
  }
}

class GitRepositories {
  const GitRepositories._(
    this.roots,
    this.parents,
    this.unsafe,
    this.prompt,
    this.activeFile,
    this.truncated,
    this.worktreeLimitReached,
    this.directories,
    this.entries, {
    this.submoduleLimitReached = false,
    this.submoduleParents = const {},
    this.submoduleLinks = const {},
    this.submodulePaths = const {},
    Set<String> boundaries = const {},
    Set<String> closed = const {},
  })  : _boundaries = boundaries,
        _closed = closed;
  const GitRepositories.empty()
      : this._(const [], const [], const [], false, null, false, false, 0, 0);
  final List<String> parents;
  final List<String> unsafe;
  final bool prompt;
  final List<String> roots;
  final String? activeFile;
  final bool truncated;
  final bool worktreeLimitReached;
  final bool submoduleLimitReached;
  final Map<String, String> submoduleParents;
  final Map<String, Map<String, String>> submoduleLinks;
  final Map<String, List<String>> submodulePaths;
  final Set<String> _boundaries;
  final Set<String> _closed;
  final int directories;
  final int entries;

  String? submoduleParentOf(String path) =>
      submoduleParents[path] ??
      submoduleParents.entries
          .where((e) => p.equals(e.key, path))
          .firstOrNull
          ?.value;

  /// Revalidate the original row after the user clicks it. An ordinary open
  /// has its own entry point and never requires a submodule declaration.
  Future<bool> canOpenSubmodule(GitCli parent, String child) async {
    final root = parent.root;
    if (submodulePaths[root]?.contains(child) != true) return false;
    final relative = p.split(p.relative(child, from: root)).join('/');
    try {
      final text = await _moduleText(p.join(root, '.gitmodules'), 1024 * 1024);
      if (text == null) return false;
      final declaration = _moduleDeclarations(text)
          .where((entry) => entry.path == relative)
          .firstOrNull;
      return declaration != null &&
          (await parent.gitlinkPaths()).contains(relative) &&
          await _moduleMarker(root, child, declaration.name);
    } on GitError {
      return false;
    } on ProcessException {
      // Includes cancelled and failed supervised Git reads (GitRunFailure).
      return false;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
  }

  String? ownerOf(String physicalPath) {
    String? owner;
    for (final root in roots) {
      if (_closed.isNotEmpty && _closed.contains(localFilePathKey(root))) {
        continue;
      }
      if ((owner == null || root.length > owner.length) &&
          (p.isWithin(root, physicalPath) || p.equals(root, physicalPath))) {
        owner = root;
      }
    }
    // The gitlink itself is a resource of its parent. Its contents never
    // belong to the parent, even while the child is closed or uninitialized.
    if (owner != null && _boundaries.isNotEmpty) {
      var dir = p.dirname(physicalPath);
      while (p.isWithin(owner, dir)) {
        if (_boundaries.contains(localFilePathKey(dir))) return null;
        dir = p.dirname(dir);
      }
    }
    return owner;
  }

  String? get activeRoot => activeFile == null ? null : ownerOf(activeFile!);
  String? get selected => activeRoot ?? roots.firstOrNull;
}
