part of 'git_cli.dart';

typedef _MigrationState = ({String branch, String? head, String index});
typedef _MigrationSide = ({
  _MigrationState state,
  List<GitStatusEntry> entries,
  String signature,
});

/// The selected repository receives changes from a linked worktree.
/// The confirmation belongs to these exact roots, heads and indexes.
class GitWorktreeMigration {
  GitWorktreeMigration._(this.source, this.target, this._from, this._to);
  final GitCli source, target;
  final _MigrationSide _from, _to;
  List<GitStatusEntry> get entries => _from.entries;
  String get sourceName => _label(_from.state);
  String get targetName => _label(_to.state);

  static String _label(_MigrationState state) =>
      state.branch == 'HEAD' ? state.head! : state.branch;
  static bool _same(_MigrationSide a, _MigrationSide b) =>
      a.state == b.state && a.signature == b.signature;
}

String _migrationKey(String path) =>
    Platform.isWindows || Platform.isMacOS ? path.toLowerCase() : path;

Iterable<String> _migrationPaths(GitStatusEntry entry) sync* {
  yield entry.path;
  if (entry.origPath != null) yield entry.origPath!;
}

extension GitWorktreeMigrationCommands on GitCli {
  Future<_MigrationSide> _migrationSide() async {
    final state = await commitState();
    if (state.head == null) throw GitError('请在已有提交的工作树之间迁移。');
    final data = await readStatus();
    if (data.branch != state.branch ||
        data.head != state.head ||
        data.tracking.merging ||
        data.tracking.rebasing ||
        data.entries.any((e) => e.isConflict)) {
      throw GitError('分支已变化或仍有合并、变基或冲突，请先处理再迁移。');
    }
    if (data.entries.length > 4096) throw GitError('更改超过 4096 项，无法完整核对迁移范围。');
    final snapshot = <Object>[];
    for (final entry in data.entries) {
      for (final path in _migrationPaths(entry)) {
        if (path.isEmpty ||
            p.isAbsolute(path) ||
            p.split(path).any((s) => s == '..' || s.toLowerCase() == '.git')) {
          throw GitError('变更路径无效，已取消迁移。');
        }
        final stat = await FileStat.stat(p.join(root, path));
        snapshot.add([
          entry.x,
          entry.y,
          path,
          stat.size,
          stat.mode,
          stat.modified.microsecondsSinceEpoch,
          stat.changed.microsecondsSinceEpoch
        ]);
      }
    }
    return (
      state: state,
      entries: List<GitStatusEntry>.unmodifiable(data.entries),
      signature: jsonEncode(snapshot)
    );
  }

  // Include staged-only changes, both names of a rename, ignored collisions
  // and file/directory overlaps. Git's untracked summary alone misses these.
  Future<void> _checkMigrationPaths(
      _MigrationSide from, _MigrationSide to) async {
    final changed =
        to.entries.expand(_migrationPaths).map(_migrationKey).toSet();
    final parents = <String>{};
    for (final path in changed) {
      for (var i = path.indexOf('/'); i >= 0; i = path.indexOf('/', i + 1)) {
        parents.add(path.substring(0, i));
      }
    }
    final files = await _git(['ls-files', '-z']);
    final tracked =
        (files.stdout as String).split('\x00').map(_migrationKey).toSet();
    final conflicts = <String>{};
    for (final entry in from.entries) {
      for (final path in _migrationPaths(entry)) {
        final key = _migrationKey(path);
        if (changed.contains(key) ||
            parents.contains(key) ||
            entry.isUntracked && tracked.contains(key)) {
          conflicts.add(path);
          continue;
        }
        for (var i = path.indexOf('/'); i >= 0; i = path.indexOf('/', i + 1)) {
          final parent = path.substring(0, i);
          final kind = await FileSystemEntity.type(p.join(root, parent),
              followLinks: false);
          if (changed.contains(_migrationKey(parent)) ||
              kind != FileSystemEntityType.directory &&
                  kind != FileSystemEntityType.notFound) {
            conflicts.add(path);
            break;
          }
        }
        if (!tracked.contains(key) &&
            !conflicts.contains(path) &&
            await FileSystemEntity.type(p.join(root, path),
                    followLinks: false) !=
                FileSystemEntityType.notFound) {
          conflicts.add(path);
        }
      }
    }
    if (conflicts.isNotEmpty) {
      final more = conflicts.length > 5 ? '，另有 ${conflicts.length - 5} 项' : '';
      throw GitError(
          '迁移会覆盖目标中的文件或本地更改，请先处理 ${conflicts.take(5).join("、")}$more。');
    }
  }

  Future<GitWorktreeMigration> planWorktreeMigration(GitCli source) async {
    final rows = await listWorktrees();
    if (!p.equals(rows.first.path, root) ||
        p.equals(source.root, root) ||
        !rows
            .skip(1)
            .any((row) => !row.prunable && p.equals(row.path, source.root)) ||
        !await ownsWorktree(source)) {
      throw GitError('请从当前主仓库选择仍然存在的关联工作树。');
    }
    final from = await source._migrationSide();
    if (from.entries.isEmpty) throw GitError('所选工作树没有可迁移的本地修改。');
    final to = await _migrationSide();
    await _checkMigrationPaths(from, to);
    return GitWorktreeMigration._(source, this, from, to);
  }

  Future<void> migrateWorktreeChanges(GitWorktreeMigration plan,
      {required bool Function() current}) async {
    final source = plan.source;
    if (!identical(plan.target, this) || !current()) throw GitError('已取消迁移。');
    final fresh = await planWorktreeMigration(source);
    if (!current() ||
        !GitWorktreeMigration._same(plan._from, fresh._from) ||
        !GitWorktreeMigration._same(plan._to, fresh._to)) {
      throw GitError('源工作树或目标仓库已变化，请重新确认。');
    }
    final message = 'migration:${plan.sourceName}-${plan.targetName}';
    final id = await source.createStash(GitStashMode.includeUntracked,
        message: message,
        head: plan._from.state.head!,
        expected: plan._from.state,
        current: current);
    final recovery = '迁移储藏 ${id.substring(0, 12)}';
    GitStashEntry? selected;
    try {
      if (!current()) throw GitError('仓库已切换。');
      final rows = await listStashes();
      selected = rows
          .where((s) =>
              s.id == id &&
              s.description == message &&
              s.parents.first == plan._from.state.head)
          .firstOrNull;
      if (selected == null || !current()) throw GitError('无法核对迁移储藏。');
      if (!GitWorktreeMigration._same(plan._to, await _migrationSide()) ||
          !await ownsWorktree(source) ||
          (await source.status(expandUntracked: true)).isNotEmpty) {
        throw GitError('迁移时仓库已变化。');
      }
      await _checkMigrationPaths(plan._from, plan._to);
      // Apply by immutable object ID. Drop only after Git reports success.
      await applyStash(selected, pop: false, current: current);
    } catch (error) {
      var restored = false;
      try {
        if (selected != null && current() && await ownsWorktree(source)) {
          final state = await source._migrationSide();
          if (state.entries.isEmpty &&
              state.state.head == plan._from.state.head &&
              state.state.branch == plan._from.state.branch) {
            final entry =
                (await source.listStashes()).firstWhere((s) => s.id == id);
            await source._git(
                ['stash', 'apply', '--index', 'stash@{${entry.index}}'],
                retryStamp: id, current: current);
            restored = (await source.commitState()) == plan._from.state;
          }
        }
      } on Exception {
        // Never replay a partial apply or discard either side on failure.
      }
      final conflict = error is GitError && error.diagnostic == 'stashConflict';
      throw GitError(
          '${conflict ? "目标有合并冲突" : "迁移未完成"}。'
          '${restored ? "已恢复源工作树和原暂存区。" : "请检查来源，必要时从储藏恢复。"}'
          '请检查$recovery 和目标中可能已应用的文件。',
          diagnostic: conflict ? 'stashConflict' : null);
    }
    try {
      if (!current()) throw GitError('仓库已切换。');
      final removal = await planStashDrop(entry: selected);
      await dropStash(removal, current: current);
    } on Exception {
      throw GitError('目标已应用修改，但无法确认清理结果。请检查$recovery，不要重复迁移。');
    }
  }
}
