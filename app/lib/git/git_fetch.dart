part of 'git_cli.dart';

class GitFetchResult {
  const GitFetchResult._(this.name, this.message,
      {this.ok = false, this.cancelled = false, this.skipped = false});

  final String name;
  final String message;
  final bool ok;
  final bool cancelled;
  final bool skipped;
}

String? validateFetchBranch(String branch) {
  if (!_validRemoteBranch(branch) ||
      branch == 'HEAD' ||
      branch == '@' ||
      branch.startsWith('refs/') ||
      RegExp(r'[\x80-\x9f]').hasMatch(branch)) {
    return '请输入有效的远端分支短名称。';
  }
  return null;
}

extension GitFetch on GitCli {
  /// Serialize writes to one repository. A failed remote does not prevent a
  /// later remote from succeeding. A cancellation stops the whole selection.
  Future<List<GitFetchResult>> fetchRemotes(
      GitRemoteCatalog catalog, List<GitRemote> targets,
      {required bool Function() current,
      bool prune = false,
      String? branch}) async {
    final selected = List<GitRemote>.of(targets);
    if (catalog._root != root ||
        catalog._stamp == null ||
        selected.isEmpty ||
        selected.toSet().length != selected.length ||
        selected.any((e) => !catalog._targets.containsKey(e))) {
      throw GitError('远端列表已变化，请重新选择。');
    }
    if (branch != null) {
      if (selected.length != 1) throw GitError('获取指定分支时请选择一个远端。');
      final invalid = validateFetchBranch(branch);
      if (invalid != null) throw GitError(invalid);
    }

    final results = <GitFetchResult>[];
    var stopped = false;
    for (final remote in selected) {
      final name = remote.name;
      if (stopped || !current()) {
        stopped = true;
        results.add(GitFetchResult._(name, '获取已取消，未执行。',
            cancelled: true, skipped: true));
        continue;
      }
      final url = catalog._targets[remote];
      if (url == null) {
        results.add(GitFetchResult._(name, '请检查远端地址是否唯一、受支持且不含凭据。'));
        continue;
      }
      try {
        // The native guard checks the original URL against the same config
        // snapshot, then constructs its own destination under refs/remotes.
        await _writeRemote(
            catalog,
            [
              'fetch',
              '--no-recurse-submodules',
              '--refmap=',
              if (prune) '--prune',
              '--',
              name,
              url,
              if (branch != null) 'refs/heads/$branch',
            ],
            current);
        results.add(GitFetchResult._(name, '获取成功', ok: true));
      } catch (error) {
        stopped =
            !current() || error is GitRunFailure && error.status == 'cancelled';
        final reason = switch (error) {
          _ when stopped => '获取已取消。',
          GitError(diagnostic: 'unknownRevision') => '找不到指定的远端分支。',
          GitError(diagnostic: null) => '远端配置已变化或被锁定，请刷新后重试。',
          GitError(:final diagnostic) => gitDiagnostic(diagnostic),
          GitRunFailure() => error.toString(),
          _ => '获取失败。',
        };
        results.add(
            GitFetchResult._(name, '$reason部分引用可能已更新。', cancelled: stopped));
      }
    }
    return List.unmodifiable(results);
  }
}
