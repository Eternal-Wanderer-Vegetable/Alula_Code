import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_cli.dart';

/// One clean tracked file. The native receipt pins the repository, the index,
/// the file's identity and its exact bytes across the confirmation dialog.
final class GitDeletePlan {
  GitDeletePlan._(this._git, this.path, this._receipt);
  final GitCli _git;
  final String path;
  final String _receipt;
  bool _submitted = false;

  static Future<GitDeletePlan> prepare(GitCli git, String path) async {
    if (path.isEmpty ||
        p.isAbsolute(path) ||
        path.split('/').any((s) =>
            s.isEmpty || s == '.' || s == '..' || s.toLowerCase() == '.git') ||
        RegExp(r'[\\\x00\r\n]').hasMatch(path)) {
      throw GitError('请选择仓库内的单个普通文件。');
    }
    final absolute = p.joinAll([git.root, ...path.split('/')]);
    if (await FileSystemEntity.type(absolute, followLinks: false) !=
            FileSystemEntityType.file ||
        await git.worktreeRoot(reportUnsafe: true) != git.root) {
      throw GitError('文件或仓库已变化，请刷新后重试。');
    }
    final status = await git.status(expandUntracked: true);
    if (status.any((e) => e.path == path || e.origPath == path)) {
      throw GitError('Git 删除仅适用于已提交且没有未提交更改的文件。');
    }
    final receipt = await git.inspectDelete(path);
    return GitDeletePlan._(git, path, receipt);
  }

  Future<void> execute({required bool Function() current}) async {
    if (_submitted || !current()) throw GitError('删除操作已失效，请刷新后重试。');
    _submitted = true;
    await _git.removeTracked(path, _receipt, current);
  }
}
