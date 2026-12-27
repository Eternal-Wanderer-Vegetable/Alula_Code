part of 'git_cli.dart';

// Keep existing full-status records source compatible. A positive limit
// belongs to the returned entries, including when exactly N rows were read.
class _StatusEntries extends UnmodifiableListView<GitStatusEntry> {
  _StatusEntries(super.source, this.statusLimit, this.didHitLimit);
  final int statusLimit;
  final bool didHitLimit;
}

extension GitStatusLimit on GitStatusData {
  int get statusLimit => switch (entries) {
        _StatusEntries page => page.statusLimit,
        _ => 0,
      };

  bool get didHitLimit => switch (entries) {
        _StatusEntries page => page.didHitLimit,
        _ => false,
      };
}

extension _Porcelain on GitCli {
  Future<({List<GitStatusEntry> entries, bool didHitLimit})> _readPorcelain({
    required int statusLimit,
    required bool expandUntracked,
    required bool hideUntracked,
    required bool ignoreSubmodules,
    required num similarityThreshold,
    required void Function(String)? onBranch,
    bool nonInteractive = false,
    bool Function()? current,
  }) async {
    final result = await _git([
      if (expandUntracked || resolveInstallation != null) '--no-optional-locks',
      'status',
      '--porcelain',
      '-z',
      if (onBranch != null) ...['--branch', '--ahead-behind'],
      ..._renameOptions(similarityThreshold),
      if (hideUntracked)
        '--untracked-files=no'
      else if (expandUntracked)
        '--untracked-files=all',
      if (ignoreSubmodules) '--ignore-submodules',
      // Only the supervisor understands this option. Injected runners see
      // ordinary Git arguments, with the same limit applied below.
      if (statusLimit > 0 && runner == null)
        '--alula-status-limit=$statusLimit',
    ], nonInteractive: nonInteractive, current: current);
    final raw = result.stdout as String;
    final entries = <GitStatusEntry>[];
    var cursor = 0;
    String next() {
      final end = raw.indexOf('\x00', cursor);
      if (end < 0) throw GitError('Git 状态记录不完整，请重新刷新。');
      final field = raw.substring(cursor, end);
      cursor = end + 1;
      return field;
    }

    // Walk NUL fields in place. Rename and copy records consume two fields
    // but count once. Only a complete additional entry proves overflow.
    while (cursor < raw.length) {
      final first = cursor == 0;
      final field = next();
      if (first && onBranch != null && field.startsWith('## ')) {
        onBranch(field);
        continue;
      }
      if (field.isEmpty) continue;
      if (field.length < 4 || field[2] != ' ') {
        throw GitError('Git 状态记录无效，请重新刷新。');
      }
      final x = field[0], y = field[1];
      var path = field.substring(3);
      // With -uall an opaque directory is a nested repo, not a file.
      if (expandUntracked && x == '?' && y == '?' && path.endsWith('/')) {
        continue;
      }
      while (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
      String? orig;
      if (x == 'R' || x == 'C' || y == 'R' || y == 'C') {
        orig = next();
      }
      if (path.isEmpty || orig == '') {
        throw GitError('Git 状态路径不完整，请重新刷新。');
      }
      if (statusLimit > 0 && entries.length == statusLimit) {
        return (entries: entries, didHitLimit: true);
      }
      entries.add(GitStatusEntry(x: x, y: y, path: path, origPath: orig));
    }
    return (entries: entries, didHitLimit: false);
  }
}
