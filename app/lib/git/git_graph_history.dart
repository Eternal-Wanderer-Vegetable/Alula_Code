part of 'git_cli.dart';

/// Repository-wide, in Git's topological order. Parents may be on later
/// pages. A shallow boundary has no visible parents, just like git log.
typedef GitGraphCommit = ({
  String id,
  List<String> parents,
  List<String> refs,
  String author,
  int timestamp,
  String subject,
});

typedef GitGraphPage = ({
  String root,
  String? branch,
  List<String> tips,
  int skip,
  List<GitGraphCommit> rows,
  bool hasMore,
});

typedef _GraphPosition = ({String? branch, String revisions});

/// One per graph view. Only the latest page is retained. A new selection
/// retires even a pending read of the same physical root (A -> B -> A).
class GitGraphHistory {
  static final _oid = RegExp(r'^(?:[a-f0-9]{40}|[a-f0-9]{64})$');
  static final _ref =
      RegExp(r'^refs/(heads|remotes|tags)/[^\x00-\x20~^:?*\\\[]+$');

  GitCli? _git;
  List<String> _refs = const [];
  int _limit = 50;
  GitGraphPage? _page;
  GitGraphPage? get page => _page;
  Future<GitGraphPage?>? _pending;

  void open(GitCli repository,
      {int pageSize = 50, List<String> refs = const ['HEAD']}) {
    close();
    // Keep command lines bounded on Windows. Only names and complete
    // object IDs are accepted, never user-supplied revision expressions.
    if (refs.isEmpty || refs.length > 64) throw GitError('请选择 1 到 64 个引用。');
    var budget = 24000;
    for (final ref in refs) {
      budget -= ref.length + 12;
      if (budget < 0 ||
          !(ref == 'HEAD' ||
              _oid.hasMatch(ref) ||
              (_ref.hasMatch(ref) &&
                  !ref.contains('..') &&
                  !ref.contains('@{')))) {
        throw GitError('无效的提交历史引用。');
      }
    }
    _refs = refs.toSet().toList();
    _limit = pageSize.clamp(1, 1000);
    // A private command owner lets close cancel reads without interrupting
    // unrelated status, timeline or write operations in the same root.
    _git = GitCli(
        root: repository.root,
        runner: repository.runner,
        resolveInstallation: repository.resolveInstallation,
        commands: repository.runner == null
            ? AlulaGitRunner(AlulaCore.load())
            : null);
  }

  /// Read details only when a hover is actually displayed. Never retain a
  /// page of commit bodies, diffs or statistics in the list.
  Future<String?> describe(String id) async {
    final git = _git;
    if (git == null || !_oid.hasMatch(id)) return null;
    final result = await git._git([
      'log',
      '-1',
      '--no-show-signature',
      '--no-color',
      '--no-ext-diff',
      '--no-textconv',
      '--encoding=UTF-8',
      '--format=%B%x00',
      '--diff-merges=first-parent',
      '--shortstat',
      id,
      '--',
    ], current: () => git == _git);
    if (git != _git) return null;
    final parts = (result.stdout as String).split('\x00');
    if (parts.length != 2) return null;
    final message = parts.first.trimRight();
    final summary = parts.last.trim();
    return [
      message.length <= 2048 ? message : '${message.substring(0, 2048)}…',
      if (summary.isNotEmpty) summary,
    ].join('\n\n');
  }

  void close() {
    _git?._commands?.close();
    _git = null;
    _page = null;
    _refs = const [];
    _pending = null;
  }

  /// Concurrent scroll requests share one page. A zero skip replaces the
  /// previous sequence. Null means exhausted or retired, never a read error.
  Future<GitGraphPage?> next() {
    final git = _git;
    if (git == null) return Future.value();
    return _pending ??= _read(git).whenComplete(() {
      if (git == _git) _pending = null;
    });
  }

  Future<_GraphPosition> _position(GitCli git) async {
    bool current() => _git == git;
    final branch = await git._git(['symbolic-ref', '--quiet', 'HEAD'],
        allowedExitCode: 1, current: current);
    final result = await git._git([
      'rev-parse',
      '--revs-only',
      '--end-of-options',
      for (final ref in _refs) '$ref^{commit}',
    ], current: current);
    final ids = (result.stdout as String).trim();
    final unborn = ids.isEmpty && _refs.length == 1 && _refs.first == 'HEAD';
    if (!unborn &&
        (ids.split('\n').length != _refs.length ||
            !ids.split('\n').every(_oid.hasMatch))) {
      if (current()) _page = null;
      throw GitError('引用已变化，请重新选择提交历史。');
    }
    return (
      branch: branch.exitCode == 0 ? (branch.stdout as String).trim() : null,
      revisions: ids
    );
  }

  Future<GitGraphPage?> _read(GitCli git) async {
    try {
      var position = await _position(git);
      for (var attempt = 0; attempt < 2; attempt++) {
        if (git != _git) return null;
        final last = _page;
        var skip = 0;
        if (last != null &&
            last.branch == position.branch &&
            last.tips.join('\n') == position.revisions) {
          if (!last.hasMore) return null;
          skip = last.skip + last.rows.length;
        } else {
          _page = null;
        }
        final tips = position.revisions.isEmpty
            ? <String>[]
            : position.revisions.split('\n');
        final rows = <GitGraphCommit>[];
        if (tips.isNotEmpty) {
          final result = await git._git([
            'log',
            '--no-show-signature',
            '--no-color',
            '--encoding=UTF-8',
            '--topo-order',
            '--decorate=full',
            '-z',
            '--format=%H%x00%P%x00%aN%x00%at%x00%D%x00%B',
            '--skip=$skip',
            '--max-count=${_limit + 1}',
            ...tips,
            '--',
          ], current: () => git == _git);
          if (git != _git) return null;
          final after = await _position(git);
          if (git != _git) return null;
          if (position != after) {
            _page = null;
            position = after;
            continue;
          }
          _parse(result.stdout as String, rows);
        }
        return _page = (
          root: git.root,
          branch: position.branch,
          tips: List<String>.unmodifiable(tips),
          skip: skip,
          rows: List<GitGraphCommit>.unmodifiable(rows.take(_limit)),
          hasMore: rows.length > _limit
        );
      }
      throw GitError('提交历史持续变化，请刷新后重试。');
    } catch (_) {
      if (git != _git) return null;
      rethrow;
    }
  }

  void _parse(String raw, List<GitGraphCommit> rows) {
    final fields = raw.split('\x00');
    if (raw.isEmpty ||
        fields.last.isNotEmpty ||
        (fields.length - 1) % 6 != 0 ||
        fields.length > 6 * (_limit + 1) + 1) {
      throw GitError('提交历史数据不完整。');
    }
    for (var i = 0; i < fields.length - 1; i += 6) {
      final parents =
          fields[i + 1].isEmpty ? <String>[] : fields[i + 1].split(' ');
      final time = int.tryParse(fields[i + 3]);
      if (!_oid.hasMatch(fields[i]) ||
          !parents.every(_oid.hasMatch) ||
          time == null) {
        throw GitError('无法解析提交历史。');
      }
      final message = fields[i + 5];
      final newline = message.indexOf('\n');
      rows.add((
        id: fields[i],
        parents: List<String>.unmodifiable(parents),
        author: fields[i + 2],
        timestamp: time * 1000,
        refs: _decorations(fields[i + 4]),
        subject: newline < 0
            ? message
            : message.substring(0, newline).replaceFirst(RegExp(r'\r$'), '')
      ));
    }
  }

  static List<String> _decorations(String value) {
    final refs = <String>[];
    for (var name in value.split(', ')) {
      if (name.startsWith('HEAD -> refs/heads/')) name = name.substring(8);
      if (name.startsWith('tag: refs/tags/')) name = name.substring(5);
      if (name != 'refs/remotes/origin/HEAD' && _ref.hasMatch(name)) {
        refs.add(name);
      }
    }
    // Full namespaces sort heads before remotes before tags.
    refs.sort();
    return List.unmodifiable(refs);
  }
}
