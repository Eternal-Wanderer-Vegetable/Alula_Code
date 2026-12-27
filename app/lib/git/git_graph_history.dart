part of 'git_cli.dart';

const _graphReferenceArgs = [
  'for-each-ref',
  '--count=1025',
  '--format=%(refname)%00%(objectname)%00%(objecttype)%00%(*objectname)%00%(*objecttype)%00%(upstream)%00%(symref)',
  'refs/heads',
  'refs/remotes',
  'refs/tags'
];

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
  List<String> names,
  String? head,
  String? upstream,
  String? base,
  String? fork,
  String? upstreamTip,
  int skip,
  List<GitGraphCommit> rows,
  bool hasMore,
});

class GitGraphCatalogLimit extends GitError {
  GitGraphCatalogLimit() : super('提交图最多支持 1024 个引用。');
}

typedef GitGraphRef = ({String id, String tip, String upstream, String target});

// The ordered names matter even when all tips refer to one commit. Use
// scalar fields so record equality also guards against a rename mid-page.
typedef _GraphPosition = ({
  String? branch,
  String? head,
  String? upstream,
  String? base,
  String? upstreamTip,
  String names,
  String revisions,
});

/// One per graph view. Only the latest page is retained. A new selection
/// retires even a pending read of the same physical root (A -> B -> A).
class GitGraphHistory {
  static final _oid = RegExp(r'^(?:[a-f0-9]{40}|[a-f0-9]{64})$');
  static final _ref =
      RegExp(r'^refs/(heads|remotes|tags)/[^\x00-\x20~^:?*\\\[]+$');

  GitCli? _git;
  List<String> _refs = const [];
  List<String>? _filter;
  _GraphPosition? _lastPosition;
  int _limit = 50;
  GitGraphPage? _page;
  GitGraphPage? get page => _page;
  Future<GitGraphPage?>? _pending;

  void open(GitCli repository,
      {int pageSize = 50,
      List<String> refs = const ['HEAD'],
      List<String>? filter}) {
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
    if (filter != null &&
        (filter.length > GitGraphFilters.maxNames ||
            (filter.contains(GitGraphFilters.all) && filter.length != 1))) {
      throw GitError('无效的引用筛选。');
    }
    _refs = refs.toSet().toList();
    _filter = filter == null ? null : List.unmodifiable(filter);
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
    _filter = null;
    _lastPosition = null;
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

  /// Catalog reads use this graph's private command owner. Filter names
  /// are matched locally, never interpolated into a user-controlled command.
  Future<List<GitGraphRef>> references(
      {Map<String, String>? tagObjects}) async {
    final git = _git;
    if (git == null) return const [];
    final result = await git._git(_graphReferenceArgs, current: () => git == _git);
    if (_git != git) return const [];
    final refs = <GitGraphRef>[];
    final lines = const LineSplitter().convert(result.stdout as String);
    if (lines.length > 1024) throw GitGraphCatalogLimit();
    for (final line in lines) {
      final fields = line.split('\x00');
      if (fields.length != 7 || !_ref.hasMatch(fields.first)) {
        throw GitError('无法解析提交图引用。');
      }
      // Peel annotated tags, excluding tags pointing at blobs and trees.
      if (fields[2] != 'commit' && fields[4] != 'commit') continue;
      final tip = fields[2] == 'commit' ? fields[1] : fields[3];
      if (!_oid.hasMatch(tip)) throw GitError('无效的引用版本。');
      if (tagObjects != null &&
          fields.first.startsWith(GitRefKind.tags.prefix)) {
        if (!_oid.hasMatch(fields[1])) throw GitError('标签对象 ID 无效。');
        tagObjects[fields.first] = fields[1];
      }
      refs.add(
          (id: fields.first, tip: tip, upstream: fields[5], target: fields[6]));
    }
    return refs;
  }

  Future<_GraphPosition> _position(GitCli git) async {
    bool current() => _git == git;
    final branch = await git._git(['symbolic-ref', '--quiet', 'HEAD'],
        allowedExitCode: 1, current: current);
    if (!current()) throw GitError('已取消加载。');
    final name = branch.exitCode == 0 ? (branch.stdout as String).trim() : null;
    final filter = _filter;
    if (filter != null) {
      final catalog = await references();
      final byId = {for (final ref in catalog) ref.id: ref};
      final head = byId[name];
      final upstream = byId[head?.upstream];
      final origin = byId['refs/remotes/origin/HEAD'];
      final base = head == null ? null : byId[origin?.target];
      final all = filter.firstOrNull == GitGraphFilters.all;
      final chosen = filter.toSet();
      var names = byId.keys.where((id) => all || chosen.contains(id)).toList();
      if (!all && names.isEmpty && head != null) {
        names = {
          head.id,
          if (upstream != null) upstream.id,
          if (base != null) base.id
        }.toList();
      }
      if (names.isNotEmpty || all) {
        return (
          branch: name,
          head: head?.tip,
          upstream: upstream?.id,
          upstreamTip: upstream?.tip,
          base: base?.id,
          names: names.join('\n'),
          revisions: names.map((id) => byId[id]!.tip).toSet().join('\n'),
        );
      }
    }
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
      branch: name,
      head: _refs.first == 'HEAD' && !unborn ? ids.split('\n').first : null,
      upstream: null,
      upstreamTip: null,
      base: null,
      names: '',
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
        if (last != null && _lastPosition == position) {
          if (!last.hasMore) return null;
          skip = last.skip + last.rows.length;
        } else {
          _page = null;
        }
        final tips = position.revisions.isEmpty
            ? <String>[]
            : position.revisions.split('\n');
        final rows = <GitGraphCommit>[];
        String? fork = skip == 0 ? null : last?.fork;
        final head = position.head;
        final remote = position.upstreamTip;
        if (skip == 0 && head != null && remote != null && head != remote) {
          final ancestor = await git._git(['merge-base', head, remote],
              allowedExitCode: 1, current: () => git == _git);
          if (git != _git) return null;
          if (ancestor.exitCode == 0) {
            fork = (ancestor.stdout as String).trim();
            if (!_oid.hasMatch(fork)) throw GitError('无法解析共同祖先。');
          }
        }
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
            if (tips.length > 300) ...[
              // Only "All" can exceed the Windows argument budget.
              '--branches', '--remotes', '--tags'
            ] else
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
        _lastPosition = position;
        final names = position.names.isEmpty
            ? const <String>[]
            : List<String>.unmodifiable(position.names.split('\n'));
        final filter = _filter;
        if (filter != null &&
            filter.isNotEmpty &&
            filter.first != GitGraphFilters.all) {
          // Once removed from a selection, a branch recreated under the
          // same name must not silently rejoin it on a later page.
          _filter = names.where(filter.contains).toList();
        }
        return _page = (
          names: names,
          fork: fork,
          upstreamTip: position.upstreamTip,
          head: position.head,
          upstream: position.upstream,
          base: position.base,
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
