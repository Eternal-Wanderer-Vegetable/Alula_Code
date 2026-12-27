import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../workbench/workspace_state.dart' show workspaceStateFileKey;

/// null means the command did not specify a choice. An explicit [none]
/// overrides a configured push or sync, including after a restart.
enum GitPostCommit {
  none(null, '提交'),
  push('git.push', '提交并推送'),
  sync('git.sync', '提交并同步');

  const GitPostCommit(this.command, this.label);
  final String? command;
  final String label;

  static GitPostCommit fromSetting(Object? value) => switch (value) {
        'push' => push,
        'sync' => sync,
        _ => none,
      };
}

/// One small preference per repository and profile. Read on discovery or
/// setting changes only, never when rendering the action button.
final class GitPostCommitMemory {
  final _enabled = <String, bool>{};
  final _choices = <String, GitPostCommit>{};
  String? _profile;

  GitPostCommit? read(String root) => _choices[root];

  void configure(String settingsPath, Iterable<String> roots,
      bool Function(String root) remember) {
    final profile = p.isAbsolute(settingsPath) ? p.dirname(settingsPath) : null;
    if (profile != _profile) {
      _profile = profile;
      _enabled.clear();
      _choices.clear();
    }
    final open = roots.toSet();
    _enabled.removeWhere((root, _) => !open.contains(root));
    _choices.removeWhere((root, _) => !open.contains(root));
    for (final root in open) {
      final enabled = remember(root);
      if (_enabled[root] == enabled) continue;
      _enabled[root] = enabled;
      _choices.remove(root);
      if (profile == null) continue;
      try {
        final file = _file(profile, root);
        if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
                FileSystemEntityType.file ||
            file.lengthSync() > 64 * 1024) {
          continue;
        }
        final record = jsonDecode(file.readAsStringSync());
        if (record is! Map || record['root'] != root) continue;
        if (!enabled) {
          file.deleteSync();
        } else if (const ['none', 'push', 'sync'].contains(record['choice'])) {
          _choices[root] = GitPostCommit.fromSetting(record['choice']);
        }
      } on FileSystemException {
        // Keep the configured default when the profile is unavailable.
      } on FormatException {
        // Never dispatch an arbitrary command from damaged profile data.
      }
    }
  }

  File _file(String profile, String root) => File(
      p.join(profile, 'git-post-commit-${workspaceStateFileKey(root)}.json'));

  void remember(String root, GitPostCommit choice) {
    if (_enabled[root] != true || _choices[root] == choice) return;
    _choices[root] = choice;
    final profile = _profile;
    if (profile == null) return;
    final file = _file(profile, root);
    File? temporary;
    try {
      final type = FileSystemEntity.typeSync(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        return;
      }
      file.parent.createSync(recursive: true);
      final temp = File(
          '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp');
      temp.createSync(exclusive: true);
      temporary = temp;
      temp.writeAsStringSync(jsonEncode({'root': root, 'choice': choice.name}));
      temp.renameSync(file.path);
    } on FileSystemException {
      // A failed preference save must not fail the Git commit.
      try {
        temporary?.deleteSync();
      } on FileSystemException {
        // No retry on a read-only profile.
      }
    }
  }
}
