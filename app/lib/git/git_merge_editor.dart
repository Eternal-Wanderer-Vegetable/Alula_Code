part of 'git_cli.dart';

typedef _MergeObject = ({String mode, String id});
typedef _MergeIndex = ({
  _MergeObject? base,
  _MergeObject? ours,
  _MergeObject? theirs,
  String? head,
  String? incoming,
  bool rebasing,
});

/// The blob is authoritative. A commit is optional context for its label.
final class GitMergeStage {
  GitMergeStage._(
      this.stage, _MergeObject object, this.text, this.title, this.commit)
      : mode = object.mode,
        id = object.id;

  final int stage;
  final String mode, id, text, title;
  final String? commit;
}

final class GitMergeSnapshot {
  const GitMergeSnapshot._(this.root, this.path, this.resultText, this._index,
      this.base, this.ours, this.theirs);

  final String root, path, resultText;
  String get resultPath => p.normalize(p.join(root, path));
  final _MergeIndex _index;

  /// Both-added paths have no stage 1. Both input stages must exist.
  final GitMergeStage? base;
  final GitMergeStage ours, theirs;
  bool get rebasing => _index.rebasing;
  GitMergeStage get input1 => rebasing ? ours : theirs;
  GitMergeStage get input2 => rebasing ? theirs : ours;
}

extension GitMergeEditor on GitCli {
  static const _mergeLimit = 2000000;

  Future<GitMergeSnapshot> mergeSnapshot(String path) {
    return _readMergeInputs(path, (index, result) async {
      final ours = index.ours, theirs = index.theirs;
      if (ours == null || theirs == null) {
        throw GitError('当前路径缺少一侧的冲突版本，可能已解决、删除或改名。');
      }
      final text = await _mergeResultText(result);
      final stash = _isStashConflict(text);
      final base = index.base;
      return GitMergeSnapshot._(
        root,
        path,
        text,
        index,
        base == null ? null : await _mergeStage(1, base, 'Base', null),
        await _mergeStage(2, ours, 'Current', index.head),
        await _mergeStage(
            3, theirs, stash ? 'Stashed Changes' : 'Incoming', index.incoming),
      );
    });
  }

  /// Modify/delete conflicts have just one real input to compare with base.
  Future<({GitMergeStage base, GitMergeStage remaining})> mergeDeleteStages(
      String path) {
    return _readMergeInputs(path, (index, _) async {
      final base = index.base, ours = index.ours, theirs = index.theirs;
      if (base == null || (ours == null) == (theirs == null)) {
        throw GitError('当前路径不再是修改与删除冲突，请刷新仓库状态。');
      }
      return (
        base: await _mergeStage(1, base, 'Base', null),
        remaining: ours != null
            ? await _mergeStage(2, ours, 'Current', index.head)
            : await _mergeStage(3, theirs!, 'Incoming', index.incoming),
      );
    });
  }

  Future<T> _readMergeInputs<T>(
      String path, Future<T> Function(_MergeIndex, File) read) async {
    try {
      final file = await _mergeResult(path);
      final index = await _mergeIndex(path);
      final value = await read(index, file);
      await _mergeResult(path);
      if (index != await _mergeIndex(path)) {
        throw GitError('读取期间冲突版本已变化，请重新打开。');
      }
      return value;
    } on FileSystemException {
      throw GitError('无法读取合并结果文件，请刷新仓库状态。');
    } on FormatException {
      throw GitError('无法读取合并版本，需要 UTF-8 文本。');
    } on GitRunFailure catch (error) {
      throw GitError(error.toString());
    }
  }

  /// Result edits are expected. Only the index inputs, heads and result
  /// binding belong to this check. The editor owns the document version.
  Future<bool> isMergeSnapshotCurrent(GitMergeSnapshot snapshot) async {
    if (root != snapshot.root) return false;
    try {
      await _mergeResult(snapshot.path);
      return snapshot._index == await _mergeIndex(snapshot.path);
    } on Exception {
      return false;
    }
  }

  /// Called only after the editor has confirmed and saved the result.
  /// The raw saved bytes include the BOM and the actual line endings.
  Future<({String stagedId, int remainingConflicts})> completeMerge(
    GitMergeSnapshot snapshot, {
    required List<int> savedBytes,
    required bool Function() current,
  }) async {
    if (snapshot.root != root || !current()) {
      throw GitError('合并结果所属的仓库已变化，请重新打开。');
    }
    if (savedBytes.length > _mergeLimit) throw GitError('合并结果超过大小限制。');
    final saved = List<int>.of(savedBytes, growable: false);
    final path = snapshot.path;
    try {
      _mergeText(saved);
      final plan = await _readMergeInputs(path, (index, file) async {
        if (index != snapshot._index) {
          throw GitError('冲突已解决或输入版本已变化，请刷新仓库状态。');
        }
        await _checkMergeBytes(file, saved);
        // Let Git apply the same attributes and clean filters as add.
        // The native receipt pins the disk and index to this one add.
        String? receipt;
        final result = await _git(['hash-object', '--', path],
            current: current, onReceipt: (value) => receipt = value);
        final id = (result.stdout as String).trim();
        if (!GitGraphHistory._oid.hasMatch(id) ||
            receipt == null ||
            receipt!.isEmpty) {
          throw GitError('无法确认合并结果的暂存版本，已停止操作。');
        }
        return (id: id, receipt: receipt!);
      });
      await _checkMergeBytes(await _mergeResult(path), saved);
      await stage([path], retryStamp: plan.receipt, current: current);

      // Accepting ours may leave no status row at all. Require the exact
      // stage-zero blob even when Git reports a clean working tree.
      final rows = await status(hideUntracked: true);
      final after = await _mergeIndex(path);
      final staged = await _git(
          ['rev-parse', '--verify', '--quiet', ':0:$path'],
          allowedExitCode: 1);
      await _checkMergeBytes(await _mergeResult(path), saved);
      if (!current() ||
          staged.exitCode != 0 ||
          (staged.stdout as String).trim() != plan.id ||
          after.base != null ||
          after.ours != null ||
          after.theirs != null ||
          after.head != snapshot._index.head ||
          after.incoming != snapshot._index.incoming ||
          after.rebasing != snapshot.rebasing ||
          rows.any((row) =>
              row.path == path && (row.isConflict || row.hasUnstagedChanges))) {
        throw GitError('无法确认合并结果已正确暂存，请刷新并检查索引。');
      }
      return (
        stagedId: plan.id,
        remainingConflicts: rows.where((row) => row.isConflict).length
      );
    } on GitRunFailure catch (error) {
      throw GitError(error.status == 'writeChanged'
          ? '合并结果或索引已变化，请刷新仓库状态。'
          : error.toString());
    } on FileSystemException {
      throw GitError('无法核实已保存的合并结果，请刷新仓库状态。');
    } on FormatException {
      throw GitError('无法核实合并结果的编码或仓库状态。');
    }
  }

  Future<void> _checkMergeBytes(File file, List<int> expected) async {
    final actual = await _mergeResultBytes(file);
    Never changed() => throw GitError('磁盘上的合并结果已变化，请检查文件和索引。');
    if (actual.length != expected.length) changed();
    for (var i = 0; i < expected.length; i++) {
      if (actual[i] != expected[i]) changed();
    }
  }

  Future<File> _mergeResult(String path) async {
    final absolute = p.normalize(p.join(root, path));
    if (!p.isWithin(root, absolute) ||
        p.isAbsolute(path) ||
        path.contains('\x00') ||
        (Platform.isWindows && (path.contains(r'\') || path.contains(':'))) ||
        path.split('/').any((s) =>
            s.isEmpty || s == '.' || s == '..' || s.toLowerCase() == '.git')) {
      throw GitError('无效的合并路径。');
    }
    final file = File(absolute);
    final physical = await Directory(root).resolveSymbolicLinks();
    final top = await worktreeRoot();
    if (top == null ||
        !p.equals(top, physical) ||
        await FileSystemEntity.type(absolute, followLinks: false) !=
            FileSystemEntityType.file ||
        !p.equals(await file.resolveSymbolicLinks(), p.join(physical, path))) {
      throw GitError('合并结果文件已移动、删除或不是普通文件。');
    }
    return file;
  }

  Future<_MergeIndex> _mergeIndex(String path) async {
    final dir = (await _linkedMetadata()).firstOrNull ?? p.join(root, '.git');
    final rebasing = await Directory(p.join(dir, 'rebase-merge')).exists() ||
        await Directory(p.join(dir, 'rebase-apply')).exists();
    final head = await _headRevision();
    final ref = rebasing
        ? 'REBASE_HEAD'
        : await File(p.join(dir, 'MERGE_HEAD')).exists()
            ? 'MERGE_HEAD'
            : 'CHERRY_PICK_HEAD';
    final incoming =
        await File(p.join(dir, ref)).exists() ? await _mergeCommit(ref) : null;
    final result = await _git(
        ['--literal-pathspecs', 'ls-files', '-u', '-z', '--', path],
        binaryOutput: true);
    final raw = utf8.decode(result.stdout as List<int>);
    Never invalid() => throw GitError('未合并的索引条目无效，请刷新仓库状态。');
    final rows = raw.split('\x00');
    if (rows.length > 4 || rows.last.isNotEmpty) invalid();
    final stages = <int, _MergeObject>{};
    for (final row in rows.take(rows.length - 1)) {
      final tab = row.indexOf('\t');
      if (tab < 0 || row.substring(tab + 1) != path) invalid();
      final fields = row.substring(0, tab).split(' ');
      if (fields.length != 3 ||
          !const {'100644', '100755'}.contains(fields[0]) ||
          !GitGraphHistory._oid.hasMatch(fields[1]) ||
          !const {'1', '2', '3'}.contains(fields[2])) {
        invalid();
      }
      final stage = int.parse(fields[2]);
      if (stages.containsKey(stage)) invalid();
      stages[stage] = (mode: fields[0], id: fields[1]);
    }
    return (
      base: stages[1],
      ours: stages[2],
      theirs: stages[3],
      head: head,
      incoming: incoming,
      rebasing: rebasing
    );
  }

  Future<String?> _mergeCommit(String ref) async {
    final result = await _git(['rev-parse', '--verify', '--quiet', ref],
        allowedExitCode: 1);
    final id = (result.stdout as String).trim();
    return GitGraphHistory._oid.hasMatch(id) ? id : null;
  }

  Future<GitMergeStage> _mergeStage(
      int stage, _MergeObject object, String title, String? commit) async {
    final size = await _git(['cat-file', '-s', object.id]);
    final length = int.parse((size.stdout as String).trim());
    if (length > _mergeLimit) throw GitError('合并版本超过预览大小限制。');
    final result =
        await _git(['cat-file', 'blob', object.id], binaryOutput: true);
    final bytes = result.stdout as List<int>;
    if (bytes.length != length) throw GitError('合并版本不完整，请重新打开。');
    return GitMergeStage._(stage, object, _mergeText(bytes), title, commit);
  }

  String _mergeText(List<int> bytes) {
    if (bytes.contains(0)) throw GitError('无法对二进制文件进行文本合并。');
    return utf8.decode(bytes);
  }

  Future<String> _mergeResultText(File file) async =>
      _mergeText(await _mergeResultBytes(file));

  Future<List<int>> _mergeResultBytes(File file) async {
    final handle = await file.open();
    try {
      final bytes = await handle.read(_mergeLimit + 1);
      if (bytes.length > _mergeLimit) throw GitError('合并结果超过预览大小限制。');
      if (bytes.length != await handle.length()) throw GitError('读取期间合并结果已变化。');
      return bytes;
    } finally {
      await handle.close();
    }
  }

  bool _isStashConflict(String text) {
    var inside = false;
    for (final line in LineSplitter.split(text)) {
      if (inside && line.startsWith('>>>>>>>')) {
        return line.substring(7).trim() == 'Stashed changes';
      }
      if (line.startsWith('<<<<<<<')) inside = true;
    }
    return false;
  }
}
