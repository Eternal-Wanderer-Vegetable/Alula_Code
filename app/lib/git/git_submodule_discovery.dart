part of 'git_repositories.dart';

// Keep names and paths. The URL is required by the Git extension's declaration
// format but may contain credentials and is never needed for discovery.
Iterable<({String name, String path})> _moduleDeclarations(
    String contents) sync* {
  final section = RegExp(r'^\s*\[\s*submodule\s+"([^"]+)"\s*\]\s*$');
  final property = RegExp(r'^\s*(path|url)\s*=\s*"?([^"]+)"?$');
  var hasUrl = false;
  String? name, path;
  for (final line in LineSplitter.split(contents)) {
    if (line.trimLeft().startsWith('[')) {
      if (name != null && path != null && hasUrl) {
        yield (name: name, path: path);
      }
      name = section.firstMatch(line)?[1];
      path = null;
      hasUrl = false;
    } else if (name != null) {
      final match = property.firstMatch(line);
      if (match == null) continue;
      if (match[1] == 'url') {
        hasUrl = true;
      } else {
        path ??= match[2];
      }
    }
  }
  if (name != null && path != null && hasUrl) yield (name: name, path: path);
}

Future<String?> _moduleText(String path, int limit) async {
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.file) {
    return null;
  }
  final file = await File(path).open();
  try {
    final bytes = await file.read(limit + 1);
    if (bytes.length > limit) {
      throw const FormatException('Git metadata too large');
    }
    return utf8.decode(bytes);
  } finally {
    await file.close();
  }
}

String? _childPath(String root, String relative) {
  if (relative.length > 4096 ||
      relative.contains(RegExp(r'[\x00\r\n\\]')) ||
      p.windows.rootPrefix(relative).isNotEmpty ||
      relative.split('/').any((part) =>
          part.isEmpty ||
          part == '.' ||
          part == '..' ||
          part.toLowerCase() == '.git' ||
          (Platform.isWindows &&
              (part.contains(':') ||
                  part.endsWith('.') ||
                  part.endsWith(' '))))) {
    return null;
  }
  final path = p.joinAll([root, ...relative.split('/')]);
  return p.isWithin(root, path) ? path : null;
}

Future<String?> _moduleAdmin(String root, {String? expected}) async {
  final marker = p.join(root, '.git');
  final type = await FileSystemEntity.type(marker, followLinks: false);
  if (type == FileSystemEntityType.directory) return marker;
  if (type != FileSystemEntityType.file) return null;
  final text = await _moduleText(marker, 4096);
  if (text == null || !text.startsWith('gitdir: ')) return null;
  final location = text.substring(8).trimRight();
  if (location.isEmpty || location.contains(RegExp(r'[\x00\r\n]'))) return null;
  final target = p.join(root, location);
  if (expected != null && !p.equals(expected, p.normalize(target))) return null;
  return Directory(target).resolveSymbolicLinks();
}

Future<bool> _hasOrphanMarker(String child) async {
  try {
    // Never read through a symlink, including one in an intermediate folder.
    if (!p.equals(await Directory(child).resolveSymbolicLinks(), child)) {
      return true;
    }
    return await FileSystemEntity.type(p.join(child, '.git'),
            followLinks: false) !=
        FileSystemEntityType.notFound;
  } on FileSystemException {
    return false;
  }
}

// Names can differ from checkout paths. A sibling's administrative directory
// could otherwise be accepted if core.worktree was unset.
Future<bool> _moduleMarker(String parent, String child, String name) async {
  if (!p.equals(await Directory(child).resolveSymbolicLinks(), child)) {
    return false;
  }
  final parentAdmin = await _moduleAdmin(parent);
  if (parentAdmin == null) return false;
  final expected = _childPath(p.join(parentAdmin, 'modules'), name);
  if (expected == null) return false;
  final admin = await _moduleAdmin(child, expected: expected);
  if (admin == null) return false;
  // Older submodules have their own .git/ directory.
  if (p.equals(admin, p.join(child, '.git'))) return true;
  return p.equals(admin, expected) &&
      // A worktree of a submodule lives under modules/<name>/worktrees/.
      await FileSystemEntity.type(p.join(admin, 'commondir'),
              followLinks: false) ==
          FileSystemEntityType.notFound;
}

class _SubmoduleDiscovery {
  final parents = <String, String>{};
  final links = <String, Map<String, String>>{};
  final paths = <String, List<String>>{};
  final boundaries = <String>{};
  bool overLimit = false, truncated = false;

  Future<void> expand({
    required List<String> roots,
    required GitCli Function(String) query,
    required Iterable<String> closed,
    required List<String> ignored,
    required Iterable<String> folders,
    required List<String> unsafe,
    required String? activeFile,
    required int? Function(String) limitFor,
  }) async {
    final known = {for (final root in roots) localFilePathKey(root): root};
    final closedKeys = closed.map(localFilePathKey).toSet();
    final excluded = {
      ...unsafe.map(localFilePathKey),
      for (final item in ignored)
        if (p.isAbsolute(item))
          localFilePathKey(p.normalize(item))
        else
          for (final folder in folders)
            localFilePathKey(p.normalize(p.join(folder, item))),
    };
    var remaining = 4096;
    var orphanChecks = 64;
    // Process ordinary and manually opened roots first. Newly discovered
    // children join the same bounded queue, each with its own detection limit.
    for (var i = 0; i < roots.length; i++) {
      final parent = roots[i];
      final config = p.join(parent, '.gitmodules');
      try {
        final text = await _moduleText(config, 1024 * 1024);
        if (text == null) continue;
        paths[parent] = const [];
        links[parent] = const {};
        final declarations = _moduleDeclarations(text).take(4097).toList();
        var gitlinks = const <String>{};
        try {
          gitlinks = await query(parent).gitlinkPaths();
        } on GitRunFailure catch (error) {
          if (error.status == 'cancelled') rethrow;
          truncated = true;
        } on GitError {
          truncated = true;
        }
        final children = <String, String>{};
        for (final link in gitlinks) {
          if (remaining == 0) {
            truncated = true;
            break;
          }
          final child = _childPath(parent, link);
          if (child == null) continue;
          remaining--;
          children[link] = child;
          boundaries.add(localFilePathKey(child));
        }
        links[parent] = Map.unmodifiable(children);
        paths[parent] = List.unmodifiable(children.values);
        final limit = closedKeys.contains(localFilePathKey(parent))
            ? null
            : limitFor(parent);
        if (limit != null && declarations.length > limit) overLimit = true;
        // Slice before validating individual entries. An uninitialized or
        // unavailable module still consumes its position in the declaration.
        final visited = <String>{};
        for (final (index, declaration) in declarations.indexed) {
          final relative = declaration.path;
          final path = children[relative] ?? _childPath(parent, relative);
          if (path == null || !visited.add(path)) continue;
          final key = localFilePathKey(path);
          if (!children.containsKey(relative)) {
            // Removing a gitlink does not necessarily remove its nested repo.
            // Do not route its files to the parent while the marker remains.
            if (remaining == 0) {
              truncated = true;
              continue;
            }
            if (orphanChecks > 0) {
              orphanChecks--;
              if (!await _hasOrphanMarker(path)) continue;
            } else {
              truncated = true;
            }
            remaining--;
            boundaries.add(key);
            continue;
          }
          final existing = known[key];
          final requested = activeFile != null && p.isWithin(path, activeFile);
          if (existing == null) {
            if (excluded.contains(key) ||
                closedKeys.contains(key) ||
                closedKeys.contains(localFilePathKey(parent)) ||
                (!requested && (limit == null || index >= limit))) {
              continue;
            }
            if (roots.length >= 64) {
              truncated = true;
              continue;
            }
          }
          try {
            if (!await _moduleMarker(parent, path, declaration.name)) continue;
            if (existing == null) {
              final top = await query(path).worktreeRoot(reportUnsafe: true);
              if (top == null || !p.equals(top, path)) continue;
              roots.add(path);
              known[key] = path;
            }
            parents[existing ?? path] = parent;
          } on GitError catch (error) {
            if (error.diagnostic == 'unsafeRepository' && excluded.add(key)) {
              unsafe.add(path);
            }
          } on FileSystemException {
            continue;
          } on FormatException {
            continue;
          }
        }
      } on GitRunFailure catch (error) {
        if (error.status == 'cancelled') rethrow;
        truncated = true;
      } on GitError {
        truncated = true;
      } on FormatException {
        truncated = true;
      } on FileSystemException {
        truncated = true;
      }
    }
  }
}
