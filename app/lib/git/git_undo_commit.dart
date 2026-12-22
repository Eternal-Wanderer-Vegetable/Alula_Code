part of 'git_cli.dart';

/// One command owns the snapshot only until it completes or is cancelled.
typedef GitUndoTarget = ({
  String head,
  String ref,
  String branch,
  String index,
  List<String> parents,
  String message,
});

extension GitUndoCommit on GitCli {
  Future<String> _undoRef() async {
    final result =
        await _git(['symbolic-ref', '--quiet', 'HEAD'], allowedExitCode: 1);
    if (result.exitCode == 1) return 'HEAD';
    final ref = (result.stdout as String).replaceFirst(RegExp(r'\r?\n$'), '');
    if (!ref.startsWith('refs/heads/')) throw GitError('请先切换到本地分支。');
    return ref;
  }

  Future<GitUndoTarget> undoTarget(String expected, String branch) async {
    final state = await commitState();
    if (state.head != expected || state.branch != branch) {
      throw GitError('分支或上次提交已变化，请核对后重新撤销。');
    }
    final ref = await _undoRef();
    final result = await _git([
      'log',
      '-1',
      '--no-show-signature',
      '--encoding=UTF-8',
      '--format=%H%x00%P%x00%B',
      '-z',
      expected,
      '--'
    ]);
    final parts = (result.stdout as String).split('\x00');
    if (parts.length != 4 || parts.first != expected || parts.last.isNotEmpty) {
      throw GitError('无法读取上次提交，请刷新后重试。');
    }
    final parents = parts[1].isEmpty ? <String>[] : parts[1].split(' ');
    if (parents.isEmpty) {
      // A shallow boundary also appears parentless in log. It must never
      // authorize deleting the branch that points at an existing history.
      final raw = await _git(['cat-file', 'commit', expected]);
      final header = (raw.stdout as String).split('\n\n').first;
      if (!header.startsWith('tree ') ||
          header.contains('\nparent ') ||
          ref == 'HEAD') {
        throw GitError('无法安全撤销浅克隆边界或分离状态下的首个提交。');
      }
    }
    return (
      head: expected,
      branch: branch,
      ref: ref,
      index: state.index,
      parents: parents,
      message:
          parts[2].replaceAll('\r\n', '\n').replaceFirst(RegExp(r'\n$'), '')
    );
  }

  Future<void> undoCommit(GitUndoTarget target,
      {required bool Function() current}) async {
    final rootCommit = target.parents.isEmpty;
    final paths = <String>[];
    if (rootCommit) {
      // Unstage exactly the reviewed entries in one literal invocation. Do
      // not pass a directory to the single-file write guard or split a reset.
      var units = 0;
      for (final entry in target.index.split('\x00')) {
        if (entry.isEmpty) continue;
        final tab = entry.indexOf('\t');
        final path = entry.substring(tab + 1);
        units += path.length + 3;
        if (tab < 0 ||
            !entry.substring(0, tab).endsWith(' 0') ||
            path.isEmpty ||
            path.contains('\uFFFD') ||
            p.isAbsolute(path) ||
            path.split('/').any((s) => s.isEmpty || s == '.' || s == '..') ||
            units > 24000) {
          throw GitError('无法一次安全取消暂存全部路径，已保留首个提交。');
        }
        var parent = root;
        final parts = path.split('/');
        for (var i = 0; i < parts.length; i++) {
          if (!current()) throw GitError('撤销已取消。');
          parent = p.join(parent, parts[i]);
          final type = await FileSystemEntity.type(parent, followLinks: false);
          if (type == FileSystemEntityType.notFound) break;
          if (i < parts.length - 1
              ? type != FileSystemEntityType.directory
              : type != FileSystemEntityType.file &&
                  type != FileSystemEntityType.link) {
            throw GitError('首个提交包含目录或路径已变化，请先核对。');
          }
        }
        paths.add(path);
      }
      final staged = await _git(
          ['diff', '--cached', '--quiet', '--no-ext-diff', target.head, '--'],
          allowedExitCode: 1);
      if (staged.exitCode != 0) {
        throw GitError('首个提交后另有暂存内容，已停止撤销。');
      }
      final metadata = await _linkedMetadata();
      final dir = metadata.firstOrNull ?? p.join(root, '.git');
      if (await FileSystemEntity.type(p.join(dir, 'index.lock'),
              followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw GitError('索引被锁定，请等待其他 Git 操作结束。');
      }
    }
    final state = await commitState();
    if (state.head != target.head ||
        state.branch != target.branch ||
        state.index != target.index ||
        await _undoRef() != target.ref ||
        !current()) {
      throw GitError('撤销期间 HEAD、索引或输入已变化，请核对后重试。');
    }
    // Give Git the exact old value, even after the last UI-side check.
    if (!rootCommit) {
      await _git([
        'update-ref',
        '-m',
        'reset: moving to HEAD~',
        target.ref,
        '${target.head}^1',
        target.head
      ], current: current);
      return;
    }
    await _git(['update-ref', '-d', target.ref, target.head], current: current);
    if (target.index.isEmpty) return;
    // The ref is already gone. Finish only in the same unborn branch and
    // never overwrite the worktree or clear an index modified since review.
    try {
      final after = await commitState();
      if (after.head != null ||
          after.branch != target.branch ||
          after.index != target.index ||
          await _undoRef() != target.ref) {
        throw GitError('仓库已变化。');
      }
      await unstage(paths);
    } catch (_) {
      throw GitError('首个提交引用已删除，未能确认取消暂存。请核对 HEAD 和索引。');
    }
  }
}
