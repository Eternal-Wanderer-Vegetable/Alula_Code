part of 'git_cli.dart';

class GitCommitInfo {
  GitCommitInfo._(this.root, this.id, this.parents, this.author, this.email,
      this.timestamp, this.message);
  final String root, id, author, email, message;
  final List<String> parents;
  final DateTime timestamp;
  String get subject => message.split('\n').first;
}

class GitCommitFile {
  GitCommitFile._(this.kind, this.before, this.after, this.added, this.removed,
      this.binary, this.submodule);
  final String kind;
  final GitFileVersion? before, after;
  final int added, removed;
  final bool binary, submodule;

  String get path => (after ?? before!).path;
  String get label =>
      kind == 'R' || kind == 'C' ? '${before!.path} → $path' : path;
}

class GitCommitChanges {
  GitCommitChanges._(this.info, this.parent, this.files);
  final GitCommitInfo info;
  final String? parent;
  final List<GitCommitFile> files;
  int get added => files.fold(0, (sum, f) => sum + f.added);
  int get removed => files.fold(0, (sum, f) => sum + f.removed);
}

typedef GitCommitSnapshot = ({String? left, String? right});

/// The graph supplies a complete object ID. Reads here never consult disk
/// paths, the working-tree index, or whichever branch happens to be active.
class GitCommitDetails {
  GitCommitDetails(GitCli repository) {
    _owner.open(repository);
  }

  final _owner = GitGraphHistory();
  GitCommitInfo? _info;
  GitCommitChanges? _changes;
  int _generation = 0;
  bool get closed => _owner._git == null;
  GitCli get _git => _owner._git ?? (throw GitError('提交选择已失效。'));

  void close() {
    _generation++;
    _info = null;
    _changes = null;
    _owner.close();
  }

  void _check(int generation) {
    if (closed || generation != _generation) throw GitError('提交选择已失效。');
  }

  Future<GitCommitInfo> read(String id) async {
    if (!GitGraphHistory._oid.hasMatch(id)) throw GitError('提交 ID 无效。');
    final git = _git;
    final generation = ++_generation;
    _info = null;
    _changes = null;
    final result = await git._git([
      'log',
      '-1',
      '--no-show-signature',
      '--no-color',
      '--encoding=UTF-8',
      '--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%B%x00',
      id,
      '--'
    ], current: () => generation == _generation);
    _check(generation);
    final raw = result.stdout as String;
    if (raw.length > 1024 * 1024) throw GitError('提交消息超出预览上限。');
    final fields = raw.split('\x00');
    if (fields.length != 7 ||
        fields[0] != id ||
        fields.last.trim().isNotEmpty) {
      throw GitError('无法读取提交对象。');
    }
    final seconds = int.tryParse(fields[4]);
    final parents = fields[1].isEmpty ? <String>[] : fields[1].split(' ');
    if (seconds == null ||
        parents.length > 128 ||
        !parents.every(GitGraphHistory._oid.hasMatch)) {
      throw GitError('提交元数据不完整。');
    }
    if (parents.isEmpty) {
      // In a shallow clone log treats the boundary as a root. Preserve the
      // real parent so an unavailable comparison never becomes a mass add.
      final object = await git._git(['cat-file', 'commit', id],
          current: () => generation == _generation);
      _check(generation);
      for (final header in (object.stdout as String).split('\n').skip(1)) {
        if (!header.startsWith('parent ')) break;
        final parent = header.substring(7);
        if (parents.length >= 128 || !GitGraphHistory._oid.hasMatch(parent)) {
          throw GitError('父提交无效。');
        }
        parents.add(parent);
      }
    }
    return _info = GitCommitInfo._(
        git.root,
        id,
        List.unmodifiable(parents),
        fields[2],
        fields[3],
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        fields[5].replaceFirst(RegExp(r'\r?\n$'), ''));
  }

  Future<GitCommitChanges> changes(GitCommitInfo info,
      {String? parent, num similarity = 50}) async {
    if (_info != info || info.root != _git.root) throw GitError('提交选择已失效。');
    parent ??= info.parents.firstOrNull;
    if (parent != null && !info.parents.contains(parent)) {
      throw GitError('父提交选择已失效。');
    }
    final generation = ++_generation;
    _changes = null;
    final files =
        await _diffFiles(info, parent, parent, similarity, generation);
    _check(generation);
    return _changes =
        GitCommitChanges._(info, parent, List.unmodifiable(files));
  }

  Future<List<GitCommitFile>> _diffFiles(GitCommitInfo info, String? parent,
      String? snapshotLeft, num similarity, int generation,
      {bool graph = false}) async {
    final threshold = similarity > 0 && similarity <= 100 ? similarity : 50;
    final result = await _git._git([
      if (parent == null) ...[
        'log',
        '-1',
        '--root',
        '--format=',
        '--no-show-signature'
      ] else
        'diff',
      if (graph) '--diff-filter=ADMR',
      '--no-ext-diff',
      '--no-textconv',
      '--no-color',
      '--raw',
      '--numstat',
      '--no-abbrev',
      '-z',
      '--find-renames=$threshold%',
      if (parent != null) parent,
      info.id,
      '--',
    ], current: () => generation == _generation);
    _check(generation);
    return _parseFiles(result.stdout as String, info.id, snapshotLeft);
  }

  // --raw and --numstat are two consecutive blocks in the same order.
  // With -z, neither tabs nor newlines in file names require unquoting.
  static List<GitCommitFile> _parseFiles(
      String raw, String id, String? parent) {
    if (raw.isEmpty) return const [];
    Never invalid() => throw GitError('提交文件列表不完整。');
    if (raw.length > 4 * 1024 * 1024 || !raw.endsWith('\x00')) {
      throw GitError('提交文件列表过大或不完整。');
    }
    final tokens = raw.split('\x00');
    var cursor = 0;
    String take() {
      if (cursor >= tokens.length - 1 || tokens[cursor].isEmpty) invalid();
      return tokens[cursor++];
    }

    final names =
        <({String status, String old, String path, bool submodule})>[];
    while (tokens[cursor].startsWith(':')) {
      if (names.length >= 4096) throw GitError('提交包含超过 4096 个文件。');
      final header = take().split(' ');
      if (header.length != 5 ||
          header.last.isEmpty ||
          !GitGraphHistory._oid.hasMatch(header[2]) ||
          !GitGraphHistory._oid.hasMatch(header[3])) {
        invalid();
      }
      final status = header.last[0];
      if (!'ADMRCT'.contains(status) || (parent == null && status != 'A')) {
        invalid();
      }
      final old = take();
      final path = status == 'R' || status == 'C' ? take() : old;
      names.add((
        status: status,
        old: old,
        path: path,
        submodule: header[0] == ':160000' || header[1] == '160000'
      ));
    }
    final files = <GitCommitFile>[];
    for (final item in names) {
      final stats = take();
      final a = stats.indexOf('\t'), b = stats.indexOf('\t', a + 1);
      if (a <= 0 || b <= a + 1) invalid();
      final plus = stats.substring(0, a), minus = stats.substring(a + 1, b);
      final binary = plus == '-' && minus == '-';
      final added = binary ? 0 : int.tryParse(plus);
      final removed = binary ? 0 : int.tryParse(minus);
      if (added == null || removed == null || added < 0 || removed < 0) {
        invalid();
      }
      final name = stats.substring(b + 1);
      if (name.isEmpty) {
        if (take() != item.old || take() != item.path) invalid();
      } else if (name != item.path || item.old != item.path) {
        invalid();
      }
      files.add(GitCommitFile._(
          item.status,
          item.status == 'A'
              ? null
              : (commit: parent!, path: item.old, exists: true),
          item.status == 'D'
              ? null
              : (commit: id, path: item.path, exists: true),
          added,
          removed,
          binary,
          item.submodule));
    }
    if (cursor != tokens.length - 1) invalid();
    return files;
  }

  Future<GitCommitSnapshot> snapshot(
      GitCommitChanges changes, GitCommitFile file) async {
    if (_changes != changes || !changes.files.contains(file)) {
      throw GitError('文件选择已失效。');
    }
    if (file.submodule) throw GitError('子模块提交没有文件快照。');
    if (file.binary) throw GitError('二进制文件无法显示文本差异。');
    final generation = ++_generation;
    Future<String?> side(GitFileVersion? version) async {
      if (version == null) return null;
      final bytes = await _git.readFileVersion(version, maxBytes: 1000000);
      _check(generation);
      if (bytes.contains(0)) throw GitError('二进制文件无法显示文本差异。');
      try {
        return utf8.decode(bytes);
      } on FormatException {
        throw GitError('无法将此版本读取为 UTF-8 文本。');
      }
    }

    final left = await side(file.before);
    final right = await side(file.after);
    _check(generation);
    return (left: left, right: right);
  }
}
