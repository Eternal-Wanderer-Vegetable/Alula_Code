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
        isUntitled = false;

  WorkspaceRoots.folder(String path)
      : paths = List.unmodifiable([path]),
        isUntitled = false;

  factory WorkspaceRoots.untitled(Iterable<String> paths) {
    final unique = <String, String>{};
    for (final path in paths) {
      unique.putIfAbsent(_workspaceRootKey(path), () => path);
    }
    return WorkspaceRoots._(List.unmodifiable(unique.values));
  }

  const WorkspaceRoots._(this.paths) : isUntitled = true;

  final List<String> paths;
  final bool isUntitled;

  String? get primary => paths.firstOrNull;

  WorkspaceRoots add(String path) {
    final key = _workspaceRootKey(path);
    if (paths.any((root) => _workspaceRootKey(root) == key)) return this;
    return WorkspaceRoots._(List.unmodifiable([...paths, path]));
  }

  WorkspaceRoots remove(String path) {
    final key = _workspaceRootKey(path);
    final remaining =
        paths.where((root) => _workspaceRootKey(root) != key).toList();
    if (remaining.length == paths.length) return this;
    return WorkspaceRoots._(List.unmodifiable(remaining));
  }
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
