part of 'git_cli.dart';

enum GitCompareAction {
  remote('git.graph.compareWithRemote', '与上游比较'),
  base('git.graph.compareWithMergeBase', '与合并基准分支比较'),
  ref('git.graph.compareRef', '与引用比较…');

  const GitCompareAction(this.command, this.title);
  final String command, title;
}

enum GitCompareMode {
  graph('提交图'),
  endpoints('两端'),
  ancestor('共同祖先');

  const GitCompareMode(this.label);
  final String label;
}

/// In the pinned graph, the file set is from a three-dot diff, while
/// the snapshots use the two endpoint IDs. Keep these choices explicit.
class GitComparison {
  const GitComparison._(this.action, this.mode, this.source, this.targetName,
      this.ancestor, this.changes);
  final GitCompareAction action;
  final GitCompareMode mode;
  final GitGraphRef source;
  final String targetName;
  final String? ancestor;
  final GitCommitChanges changes;
  String get left => changes.parent!;
  String get right => changes.info.id;
  String get sourceName => source.id.split('/').skip(2).join('/');
  String get title =>
      '${mode == GitCompareMode.ancestor ? '共同祖先 ($sourceName)' : sourceName} ↔ $targetName';
}

extension GitReferenceComparison on GitCommitDetails {
  Future<List<GitGraphRef>> comparisonRefs() => _owner.references();

  /// Query only immutable tips in bounded batches, never a revision
  /// supplied by the text input. Details are optional in the picker.
  Future<Map<String, String>> referenceDescriptions(
      List<GitGraphRef> refs) async {
    final generation = _generation;
    final ids = refs.map((r) => r.tip).toSet().toList();
    if (ids.length > 1024 || !ids.every(GitGraphHistory._oid.hasMatch)) {
      throw GitError('无效的引用选择。');
    }
    final result = <String, String>{};
    for (var start = 0; start < ids.length; start += 128) {
      final raw = await _git._git([
        'log',
        '--no-walk=unsorted',
        '--no-color',
        '--no-show-signature',
        '--encoding=UTF-8',
        '--format=%H%x00%aN%x00%s',
        ...ids.skip(start).take(128),
        '--'
      ], current: () => generation == _generation);
      _check(generation);
      for (final line in const LineSplitter().convert(raw.stdout as String)) {
        final fields = line.split('\x00');
        if (fields.length != 3 || !GitGraphHistory._oid.hasMatch(fields[0])) {
          continue;
        }
        final label = '${fields[1]} · ${fields[2]}';
        result[fields[0]] = label.length <= 160
            ? label
            : '${String.fromCharCodes(label.runes.take(160))}…';
      }
    }
    return result;
  }

  Future<({GitGraphRef source, String targetName, String? branch})>
      _resolveComparison(GitCommitInfo info, GitCompareAction action,
          String? ref, int generation, GitGraphRef? expectedTarget) async {
    final head = await _git._git(['symbolic-ref', '--quiet', 'HEAD'],
        allowedExitCode: 1, current: () => generation == _generation);
    _check(generation);
    final branch = head.exitCode == 0 ? (head.stdout as String).trim() : null;
    final catalog = await comparisonRefs();
    _check(generation);
    final names = {for (final item in catalog) item.id: item};
    final current = names[branch];
    String? name;
    switch (action) {
      case GitCompareAction.ref:
        name = ref;
      case GitCompareAction.remote:
        name = current?.upstream;
        if (name == null || name.isEmpty) throw GitError('当前分支没有跟踪分支。');
      case GitCompareAction.base:
        if (current == null) throw GitError('当前提交没有基准分支。');
        final short = current.id.substring('refs/heads/'.length);
        final config = await _git._git(
            ['config', '--get', 'branch.$short.vscode-merge-base'],
            allowedExitCode: 1, current: () => generation == _generation);
        _check(generation);
        final stored = (config.stdout as String).trim();
        name = stored.isEmpty
            ? names['refs/remotes/origin/HEAD']?.target
            : stored.startsWith('refs/remotes/')
                ? stored
                : 'refs/remotes/$stored';
        if (name == null || name.isEmpty || name == current.upstream) {
          throw GitError('当前分支没有独立的合并基准分支。');
        }
    }
    final source = names[name];
    if (source == null) throw GitError('比较引用不存在或已删除，请刷新后重试。');
    if (expectedTarget != null &&
        (names[expectedTarget.id] != expectedTarget ||
            expectedTarget.tip != info.id)) {
      throw GitError('目标引用已变化，请重新选择。');
    }
    final target = expectedTarget ??
        (current?.tip == info.id
            ? current
            : catalog.where((r) => r.tip == info.id).firstOrNull);
    return (
      source: source,
      branch: branch,
      targetName: target == null
          ? info.id.substring(0, 7)
          : target.id.split('/').skip(2).join('/')
    );
  }

  /// [info] is the selected graph item, not necessarily HEAD. The left
  /// endpoint always comes from the same physical repository.
  Future<GitComparison> compare(GitCommitInfo info, GitCompareAction action,
      {String? ref,
      String? expected,
      GitGraphRef? expectedTarget,
      GitCompareMode mode = GitCompareMode.graph,
      num similarity = 50}) async {
    if (info != _info || info.root != _git.root) throw GitError('提交选择已失效。');
    final generation = ++_generation;
    _changes = null;
    final pair =
        await _resolveComparison(info, action, ref, generation, expectedTarget);
    _check(generation);
    final source = pair.source;
    if (expected != null && source.tip != expected) {
      throw GitError('比较引用已移动，请重新选择。');
    }
    String? ancestor;
    if (mode != GitCompareMode.endpoints) {
      final common = await _git._git(['merge-base', source.tip, info.id],
          allowedExitCode: 1, current: () => generation == _generation);
      _check(generation);
      ancestor = (common.stdout as String).trim();
      if (common.exitCode != 0 || !GitGraphHistory._oid.hasMatch(ancestor)) {
        throw GitError('两个版本没有可用的共同祖先。');
      }
    }
    final left = mode == GitCompareMode.ancestor ? ancestor! : source.tip;
    final files = await _diffFiles(
        info, ancestor ?? source.tip, left, similarity, generation,
        graph: true);
    final latest =
        await _resolveComparison(info, action, ref, generation, expectedTarget);
    _check(generation);
    if (latest.source != source || latest.branch != pair.branch) {
      throw GitError('比较引用已变化，请重新选择。');
    }
    final changes = GitCommitChanges._(info, left, List.unmodifiable(files));
    _changes = changes;
    return GitComparison._(
        action, mode, source, pair.targetName, ancestor, changes);
  }
}
