part of 'git_cli.dart';

/// A reflog position is only a label. All content reads use immutable IDs.
class GitStashEntry {
  const GitStashEntry._(this.root, this.id, this.parents, this.index,
      this.branch, this.description, this.date);

  final String root, id, branch, description;
  final List<String> parents;
  final int index;
  final DateTime date;
  String get label => '#$index: $description';
  static const limit = 512;

  static List<GitStashEntry> _parse(String root, String raw) {
    if (raw.isEmpty) return const [];
    Never invalid() => throw GitError('储藏列表不完整，请刷新仓库。');
    if (raw.length > 4 * 1024 * 1024) throw GitError('储藏列表超过预览上限。');
    final fields = raw.split('\x00');
    if (fields.last.isNotEmpty ||
        fields.length % 5 != 1 ||
        fields.length > limit * 5 + 1) {
      invalid();
    }
    final result = <GitStashEntry>[];
    final pattern =
        RegExp(r'^(WIP\s+)?on\s+([^:]+):\s*(.*)$', caseSensitive: false);
    for (var i = 0; i < fields.length - 1; i += 5) {
      final id = fields[i], parents = fields[i + 1].split(' ');
      final index = i ~/ 5;
      final seconds = int.tryParse(fields[i + 4]);
      if (!GitGraphHistory._oid.hasMatch(id) ||
          !parents.every(GitGraphHistory._oid.hasMatch) ||
          parents.length < 2 ||
          parents.length > 3 ||
          fields[i + 2] != 'stash@{$index}' ||
          seconds == null ||
          seconds.abs() > 8640000000000) {
        invalid();
      }
      final subject = fields[i + 3].trim();
      final match = pattern.firstMatch(subject);
      final branch = match?[2]?.trim() ?? '';
      final description = match?[3]?.trim() ?? subject;
      result.add(GitStashEntry._(
          root,
          id,
          List.unmodifiable(parents),
          index,
          branch,
          match?[1] == null ? description : 'WIP ($description)',
          DateTime.fromMillisecondsSinceEpoch(seconds * 1000)));
    }
    return List.unmodifiable(result);
  }
}

extension GitStashInspection on GitCli {
  Future<List<GitStashEntry>> listStashes() async {
    if (await _stashTip() == null) return const [];
    // Read the stash reflog directly, so the existing read-only log policy
    // and cancellation apply. Do not dispatch the stash write operation.
    final result = await _git([
      'log',
      '-g',
      '--no-show-signature',
      '--no-color',
      '--encoding=UTF-8',
      '-n',
      '${GitStashEntry.limit}',
      '--format=%H%x00%P%x00%gd%x00%gs%x00%ct',
      '-z',
      'refs/stash',
      '--'
    ]);
    return GitStashEntry._parse(root, result.stdout as String);
  }

  Future<GitStashEntry> resolveStash(GitStashEntry selected) async {
    if (root != selected.root) throw GitError('储藏所属仓库已变化。');
    final entries = await listStashes();
    return entries.firstWhere(
        (row) =>
            row.id == selected.id &&
            row.description == selected.description &&
            row.branch == selected.branch,
        orElse: () => throw GitError('储藏已移除或列表已变化，请重新选择。'));
  }

  Future<({GitStashEntry entry, GitCommitChanges changes})> stashChanges(
      GitStashEntry selected) async {
    final entry = await resolveStash(selected);
    final reader = GitCommitDetails(this);
    try {
      final info = await reader.read(entry.id);
      if (info.parents.join(' ') != entry.parents.join(' ')) {
        throw GitError('储藏的父提交已变化，请重新选择。');
      }
      // First parent to worktree includes the staged changes. Parent two
      // holds the index and is not a second copy of each staged file.
      final tracked = await reader.changes(info);
      if (info.parents.length == 2) return (entry: entry, changes: tracked);
      final extra = await reader.read(info.parents[2]);
      if (extra.parents.isNotEmpty) throw GitError('未跟踪文件的快照无效。');
      final added = await reader.changes(extra);
      if (tracked.files.length + added.files.length > 4096) {
        throw GitError('储藏包含超过 4096 个文件。');
      }
      // Git can keep a staged deletion and an untracked replacement at
      // exactly the same path. Show the two versions in a single row.
      final deleted = {
        for (final f in tracked.files)
          if (f.kind == 'D') f.path: f
      };
      final merged = {for (final f in tracked.files) f.path: f};
      for (final file in added.files) {
        final old = deleted[file.path];
        if (old == null && merged.containsKey(file.path)) {
          throw GitError('储藏中存在重复文件路径。');
        }
        merged[file.path] = old == null
            ? file
            : GitCommitFile._(
                'M',
                old.before,
                file.after,
                file.added,
                old.removed,
                old.binary || file.binary,
                old.submodule || file.submodule);
      }
      final sorted = merged.values.toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      return (
        entry: entry,
        changes:
            GitCommitChanges._(info, tracked.parent, List.unmodifiable(sorted))
      );
    } finally {
      reader.close();
    }
  }
}

extension GitStashRestore on GitCli {
  Future<void> applyStash(GitStashEntry selected,
      {required bool pop, required bool Function() current}) async {
    if (!current()) throw GitError('已切换仓库，请重新选择。');
    final entry = await resolveStash(selected);
    if (!current()) throw GitError('已切换仓库，请重新选择。');
    try {
      // A native pop owns removal. Never follow a failed apply with drop.
      await _git(['stash', pop ? 'pop' : 'apply', 'stash@{${entry.index}}'],
          retryStamp: entry.id, current: current);
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '储藏或仓库已变化，请刷新后重新选择。'
          : '无法确认恢复结果，请检查工作树、索引和储藏列表。');
    } on GitError {
      if (!current()) rethrow;
      bool conflicted, retained;
      try {
        conflicted =
            (await status(expandUntracked: true)).any((e) => e.isConflict);
        retained = (await listStashes()).any((e) => e.id == entry.id);
      } on Exception {
        throw GitError('恢复未完成，请检查工作树、索引和储藏列表。');
      }
      final state = retained ? '储藏仍保留。' : '请核对储藏列表。';
      if (conflicted) {
        throw GitError('恢复储藏时发生冲突。$state请在源代码管理中解决冲突。',
            diagnostic: 'stashConflict');
      }
      throw GitError('恢复未完成。$state请检查本地修改和同名未跟踪文件。');
    }
  }
}

class GitStashDeletion {
  GitStashDeletion._(this.root, this.entry, this._ids);
  final String root;
  final GitStashEntry? entry;
  final List<String> _ids;
  int get count => _ids.length;
  static const limit = 4096;
}

extension GitStashRemoval on GitCli {
  Future<GitStashDeletion> planStashDrop({GitStashEntry? entry}) async {
    final target = entry == null ? null : await resolveStash(entry);
    final tip = await _stashTip();
    if (tip == null && target == null) {
      return GitStashDeletion._(root, null, const []);
    }
    // The browser is capped at 512 rows. Never infer a destructive count
    // from that preview or from the tip alone.
    final history = await _git([
      'log',
      '-g',
      '--no-show-signature',
      '--no-color',
      '--format=%H',
      '-n',
      '${GitStashDeletion.limit + 1}',
      'refs/stash',
      '--'
    ]);
    final ids = const LineSplitter().convert(history.stdout as String);
    if (ids.length > GitStashDeletion.limit) {
      throw GitError('储藏超过 ${GitStashDeletion.limit} 条，无法安全核对全部记录。');
    }
    if (ids.isEmpty ||
        ids.first != tip ||
        !ids.every(GitGraphHistory._oid.hasMatch) ||
        target != null &&
            (target.index >= ids.length || ids[target.index] != target.id)) {
      throw GitError('储藏列表已变化，请重新确认。');
    }
    return GitStashDeletion._(root, target, List.unmodifiable(ids));
  }

  Future<void> dropStash(GitStashDeletion plan,
      {required bool Function() current}) async {
    if (plan.root != root || plan.count == 0 || !current()) {
      throw GitError('储藏或仓库已变化，请重新确认。');
    }
    final target = plan.entry;
    final action = target == null ? 'clear' : 'stash@{${target.index}}';
    try {
      // The native runner re-reads the ordered list immediately before
      // dispatch. A lock error must never replay an old confirmation.
      await _git(['stash', if (target != null) 'drop', action],
          current: current, retryStamp: [action, ...plan._ids].join('\n'));
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '储藏列表已变化，已停止删除，请重新确认。'
          : '无法确认删除结果，请刷新并核对储藏列表。');
    } on GitError {
      throw GitError('删除储藏失败，请检查仓库锁与权限，刷新后重新确认。');
    }
  }
}
