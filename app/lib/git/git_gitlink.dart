part of 'git_cli.dart';

enum GitlinkUpdateIssue {
  uninitialized('子模块未初始化，请先在外部 Git 中初始化后再试。'),
  dirty('子模块存在本地修改，请先保存并处理子仓更改。'),
  missing('子模块本地缺少父仓索引指向的目标提交，请先在外部 Git 中取得该提交。'),
  current('子模块已位于父仓索引指向的提交。'),
  changed('子模块、父仓索引或本地修改已变化，请刷新后重新确认。'),
  unavailable('无法安全核对子模块，请检查路径、登记和仓库状态。');

  const GitlinkUpdateIssue(this.message);
  final String message;
}

class GitlinkUpdateFailure extends GitError {
  GitlinkUpdateFailure(this.issue) : super(issue.message);
  final GitlinkUpdateIssue issue;
}

/// A local, initialized and clean child at a different commit. The native
/// precondition never becomes part of a diagnostic or a retry command.
class GitlinkUpdatePlan {
  const GitlinkUpdatePlan._(
      this._root, this.path, this.target, this.current, this._stamp);
  final String _root;
  final String path;
  final String target;
  final String current;
  final String _stamp;
}

extension GitlinkAccess on GitCli {
  static void _checkGitlinkPath(String path) {
    if (path.length > 4096 ||
        utf8.encode(path).length > 4096 ||
        RegExp(r'[\\\x00\r\n]|^[a-zA-Z]:').hasMatch(path) ||
        path.split('/').any((s) =>
            s.isEmpty ||
            s == '.' ||
            s == '..' ||
            s.toLowerCase() == '.git' ||
            (Platform.isWindows &&
                (s.contains(':') || s.endsWith('.') || s.endsWith(' '))))) {
      throw GitlinkUpdateFailure(GitlinkUpdateIssue.unavailable);
    }
  }

  /// The virtual .diff document is the parent's actual patch. In particular,
  /// the working side compares against the index even when HEAD also changed.
  Future<String> gitlinkPatch(String path, {required bool staged}) async {
    _checkGitlinkPath(path);
    final result = await _git([
      '--literal-pathspecs',
      'diff',
      '--no-color',
      '--no-ext-diff',
      '--no-textconv',
      '--no-renames',
      '--patch-with-raw',
      '-z',
      '--full-index',
      '--submodule=short',
      '--ignore-submodules=none',
      if (staged) '--cached',
      '--',
      path,
    ]);
    // Read modes and the patch in one snapshot. A stale selection might now
    // refer to an ordinary file, even one containing "Subproject commit".
    final raw = result.stdout as String;
    if (raw.isEmpty) return '';
    if (raw.split('\x00') case [final header, final actual, '', final patch]) {
      if (actual == path &&
          (header.startsWith(':160000 160000 ') ||
              header.startsWith(':000000 160000 ') ||
              header.startsWith(':160000 000000 '))) {
        return patch;
      }
    }
    throw GitError('子模块路径或类型已变化，请刷新后重新选择。');
  }

  Future<GitlinkUpdatePlan> inspectGitlinkUpdate(String path) async {
    _checkGitlinkPath(path);
    String? receipt;
    final ProcessResult result;
    try {
      result = await _git(
          ['--literal-pathspecs', 'submodule', 'status', '--', path],
          onReceipt: (stamp) => receipt = stamp);
    } on GitRunFailure catch (error) {
      if (error.status == 'cancelled') rethrow;
      throw GitlinkUpdateFailure(GitlinkUpdateIssue.unavailable);
    }
    final status = (result.stdout as String).trim();
    if (status != 'ready') {
      throw GitlinkUpdateFailure(switch (status) {
        'current' => GitlinkUpdateIssue.current,
        'uninitialized' => GitlinkUpdateIssue.uninitialized,
        'dirty' => GitlinkUpdateIssue.dirty,
        'missing' => GitlinkUpdateIssue.missing,
        _ => GitlinkUpdateIssue.unavailable,
      });
    }
    final stamp = receipt;
    if (stamp?.split(':')
        case ['gitlink-update', final target, final head, final digest]) {
      if (GitGraphHistory._oid.hasMatch(target) &&
          GitGraphHistory._oid.hasMatch(head) &&
          target.length == head.length &&
          target != head &&
          RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
        return GitlinkUpdatePlan._(root, path, target, head, stamp!);
      }
    }
    throw GitlinkUpdateFailure(GitlinkUpdateIssue.unavailable);
  }

  Future<void> updateGitlink(GitlinkUpdatePlan plan,
      {required bool Function() current}) async {
    if (!p.equals(root, plan._root) || !current()) {
      throw GitlinkUpdateFailure(GitlinkUpdateIssue.changed);
    }
    try {
      await _git(
          ['--literal-pathspecs', 'submodule', 'update', '--', plan.path],
          retryStamp: plan._stamp, current: current);
    } on GitRunFailure catch (error) {
      if (error.status == 'writeChanged') {
        throw GitlinkUpdateFailure(GitlinkUpdateIssue.changed);
      }
      rethrow;
    }
  }
}
