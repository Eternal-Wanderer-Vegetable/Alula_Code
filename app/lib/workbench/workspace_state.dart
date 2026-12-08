import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../workspace/local_file_uri.dart';

String workspaceRootPath(String path) {
  final absolute = p.absolute(path);
  if (Platform.isWindows) return p.normalize(absolute);
  return absolute == '/' ? absolute : absolute.replaceFirst(RegExp(r'/+$'), '');
}

String _workspaceRootKey(String path) =>
    localFilePathKey(workspaceRootPath(path));

/// Ordered local folders of the current window. An untitled workspace can
/// contain zero or one folder and still display workspace root rows.
class WorkspaceRoots {
  const WorkspaceRoots.empty()
      : paths = const [],
        customNames = const {},
        isUntitled = false;

  WorkspaceRoots.folder(String path)
      : paths = List.unmodifiable([path]),
        customNames = const {},
        isUntitled = false;

  factory WorkspaceRoots.untitled(
    Iterable<String> paths, {
    Object? names,
    bool preserveNames = false,
  }) {
    final unique = <String, String>{};
    for (final path in paths) {
      unique.putIfAbsent(_workspaceRootKey(path), () => path);
    }
    final customNames = <String, String>{};
    if (names is Map<Object?, Object?>) {
      for (final path in unique.values) {
        if (names[path] case final String name) {
          final label = preserveNames ? name : name.trim();
          if (label.isNotEmpty) customNames[path] = label;
        }
      }
    }
    return WorkspaceRoots._(
      List.unmodifiable(unique.values),
      Map.unmodifiable(customNames),
    );
  }

  const WorkspaceRoots._(this.paths, this.customNames) : isUntitled = true;

  final List<String> paths;
  final Map<String, String> customNames;
  final bool isUntitled;

  String? get primary => paths.firstOrNull;

  String label(String path) {
    final basename = p.basename(path);
    return customNames[path] ?? (basename.isEmpty ? path : basename);
  }

  /// Show the part of the path that differs between roots with the same label.
  String? duplicateLabelDescription(String path) {
    final name = label(path);
    final peers = [
      for (final other in paths)
        if (other != path && label(other) == name) p.split(other),
    ];
    if (peers.isEmpty) return null;
    final parts = p.split(path);
    var prefix = 0;
    while (prefix < parts.length - 1 &&
        peers.every((peer) =>
            prefix < peer.length - 1 && peer[prefix] == parts[prefix])) {
      prefix++;
    }
    return p.joinAll(parts.skip(prefix));
  }

  WorkspaceRoots rename(String path, String name) {
    if (!isUntitled || !paths.contains(path)) return this;
    final trimmed = name.trim();
    final names = Map<String, String>.of(customNames);
    if (trimmed.isEmpty) {
      if (names.remove(path) == null) return this;
    } else {
      if (names[path] == trimmed) return this;
      names[path] = trimmed;
    }
    return WorkspaceRoots._(paths, Map.unmodifiable(names));
  }

  /// Insert a root on the requested side of another root in the same workspace.
  WorkspaceRoots move(String path, String target, {required bool after}) {
    final sourceIndex = paths.indexOf(path);
    final targetIndex = paths.indexOf(target);
    if (sourceIndex < 0 || targetIndex < 0 || sourceIndex == targetIndex) {
      return this;
    }
    final insertion = targetIndex + (after ? 1 : 0);
    final destination = sourceIndex < insertion ? insertion - 1 : insertion;
    if (destination == sourceIndex) return this;
    final reordered = paths.toList()
      ..removeAt(sourceIndex)
      ..insert(destination, path);
    return WorkspaceRoots._(List.unmodifiable(reordered), customNames);
  }

  WorkspaceRoots add(String path) {
    final key = _workspaceRootKey(path);
    if (paths.any((root) => _workspaceRootKey(root) == key)) return this;
    return WorkspaceRoots._(List.unmodifiable([...paths, path]), customNames);
  }

  WorkspaceRoots remove(String path) {
    final key = _workspaceRootKey(path);
    final remaining =
        paths.where((root) => _workspaceRootKey(root) != key).toList();
    if (remaining.length == paths.length) return this;
    return WorkspaceRoots._(
      List.unmodifiable(remaining),
      Map.unmodifiable({
        for (final root in remaining)
          if (customNames[root] case final String name) root: name,
      }),
    );
  }
}

/// Finds the deepest current root containing the path, including the root itself.
String? containingWorkspaceRoot(WorkspaceRoots roots, String path) {
  if (roots.paths.contains(path)) return path;
  final pathKey = _workspaceRootKey(path);
  String? closest;
  var closestLength = -1;
  for (final root in roots.paths) {
    final key = _workspaceRootKey(root);
    if (key == pathKey) return root;
    final prefix = key.endsWith('/') ? key : '$key/';
    if (key.length > closestLength && pathKey.startsWith(prefix)) {
      closest = root;
      closestLength = key.length;
    }
  }
  return closest;
}

String workspaceStateIdentity(String? workspaceRoot) {
  if (workspaceRoot == null || workspaceRoot.isEmpty) {
    return 'empty-workspace';
  }
  var normalized = workspaceRoot.replaceAll('\\', '/');
  while (normalized.length > 1 &&
      normalized.endsWith('/') &&
      !RegExp(r'^[a-zA-Z]:/$').hasMatch(normalized)) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  if (Platform.isWindows) normalized = normalized.toLowerCase();
  return 'workspace:$normalized';
}

String workspaceStateFileKey(String value) {
  final mask = BigInt.parse('ffffffffffffffff', radix: 16);
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  for (final byte in utf8.encode(value)) {
    hash ^= BigInt.from(byte);
    hash = (hash * BigInt.from(0x100000001b3)) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}
