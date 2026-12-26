part of 'git_cli.dart';

enum GitRefKind {
  local('分支', 'refs/heads/'),
  remote('远程分支', 'refs/remotes/'),
  tags('标签', 'refs/tags/');

  const GitRefKind(this.label, this.prefix);
  final String label, prefix;

  static List<GitRefKind> checkout(Object? setting, {bool detached = false}) {
    final Iterable<Object?> keys = setting is List && setting.isNotEmpty
        ? setting
        : setting is String && setting.isNotEmpty && setting != 'all'
            ? [setting]
            : values.map((k) => k.name);
    return {
      for (final key in keys)
        for (final kind in values)
          if (key == kind.name && (!detached || kind != tags)) kind,
    }.toList();
  }
}

typedef GitRefSummary = ({int seconds, String author, String subject});

/// A visible label or a commit hash alone cannot identify a branch or tag.
class GitRefChoice {
  GitRefChoice._(this.root, this.ref, this.summary, this.objectId)
      : kind = GitRefKind.values.firstWhere((k) => ref.id.startsWith(k.prefix));
  final String root;
  final GitGraphRef ref;
  // An annotated tag has its own identity even if the commit stays put.
  final String objectId;
  final GitRefKind kind;
  final GitRefSummary? summary;
  String get name => ref.id.substring(kind.prefix.length);
  String short(int length) =>
      ref.tip.substring(0, length.clamp(1, ref.tip.length));
}

typedef _GitRefHead = ({String? symbolic, String? tip});

class GitReferenceCatalog {
  GitReferenceCatalog._(this.root, this._head, this.rows);
  final String root;
  final _GitRefHead _head;
  final List<GitRefChoice> rows;
  String? get head => _head.tip;
  String? get branch => _head.symbolic?.substring('refs/heads/'.length);
  bool isCurrent(GitRefChoice item) =>
      item.root == root &&
      item.ref.id == _head.symbolic &&
      item.ref.tip == head;

  List<GitRefChoice> group(GitRefKind kind,
      {bool alphabetical = false, bool folders = false}) {
    final result = rows.where((item) => item.kind == kind).toList();
    result.sort((a, b) {
      if (folders) {
        final left = a.name.split('/'), right = b.name.split('/');
        for (var i = 0; i < left.length - 1 && i < right.length - 1; i++) {
          final order = left[i].compareTo(right[i]);
          if (order != 0) return order;
        }
        if (left.length != right.length) {
          return right.length.compareTo(left.length);
        }
      }
      if (!alphabetical) {
        final time =
            (b.summary?.seconds ?? 0).compareTo(a.summary?.seconds ?? 0);
        if (time != 0) return time;
      }
      return a.name.compareTo(b.name);
    });
    return result;
  }
}

extension GitRepositoryReferences on GitCommitDetails {
  Future<_GitRefHead> _readRefHead(int generation) async {
    final result = await _git._git(['symbolic-ref', '--quiet', 'HEAD'],
        allowedExitCode: 1, current: () => generation == _generation);
    _check(generation);
    final id = result.exitCode == 0 ? (result.stdout as String).trim() : null;
    if (id != null && !id.startsWith('refs/heads/')) throw GitError('当前分支无效。');
    final head = await _git._headRevision();
    _check(generation);
    return (symbolic: id, tip: head);
  }

  Future<GitReferenceCatalog> referenceCatalog() async {
    final generation = ++_generation;
    final head = await _readRefHead(generation);
    final objects = <String, String>{};
    final refs = await _owner.references(tagObjects: objects);
    _check(generation);
    final ids = refs.map((r) => r.tip).toSet().toList();
    final details = <String, GitRefSummary>{};
    // The graph caps the catalog at 1,024 refs. Query each immutable tip once.
    for (var start = 0; start < ids.length; start += 128) {
      final result = await _git._git([
        'log',
        '--no-walk=unsorted',
        '--no-color',
        '--no-show-signature',
        '--encoding=UTF-8',
        '--format=%H%x00%ct%x00%<(100,trunc)%aN%x00%<(160,trunc)%s',
        ...ids.skip(start).take(128),
        '--',
      ], current: () => generation == _generation);
      _check(generation);
      for (final line
          in const LineSplitter().convert(result.stdout as String)) {
        final fields = line.split('\x00');
        if (fields.length != 4 || !GitGraphHistory._oid.hasMatch(fields[0])) {
          continue;
        }
        details[fields[0]] = (
          seconds: int.tryParse(fields[1]) ?? 0,
          author: fields[2].trimRight(),
          subject: fields[3].trimRight()
        );
      }
    }
    final catalog = GitReferenceCatalog._(
        _git.root,
        head,
        List.unmodifiable([
          for (final ref in refs)
            if (ref.target.isEmpty)
              GitRefChoice._(
                  _git.root, ref, details[ref.tip], objects[ref.id] ?? ref.tip),
        ]));
    await validateReferences(catalog, catalog.rows);
    return catalog;
  }

  Future<void> validateReferences(
      GitReferenceCatalog catalog, Iterable<GitRefChoice> choices) async {
    final generation = _generation;
    final selected = choices.toList();
    final snapshots = catalog.rows.toSet();
    if (_git.root != catalog.root ||
        selected.any((item) => !snapshots.contains(item))) {
      throw GitError('引用不属于当前仓库列表。');
    }
    final objects = <String, String>{};
    final refs = {
      for (final entry in await _owner.references(tagObjects: objects))
        entry.id: entry
    };
    _check(generation);
    if (await _readRefHead(generation) != catalog._head ||
        selected.any((item) =>
            refs[item.ref.id] != item.ref ||
            (item.kind == GitRefKind.tags &&
                objects[item.ref.id] != item.objectId))) {
      throw GitError('引用或当前分支已变化，请重新打开列表。');
    }
  }
}
