part of 'git_cli.dart';

class GitFetchResult {
  const GitFetchResult._(this.name, this.message,
      {this.ok = false,
      this.cancelled = false,
      this.skipped = false,
      this.authenticationFailed = false});

  final String name;
  final String message;
  final bool ok;
  final bool cancelled;
  final bool skipped;
  final bool authenticationFailed;
}

GitRemote? defaultFetchRemote(GitRemoteCatalog catalog, String? upstream) {
  final all = catalog.entries;
  if (all.length == 1) return all.single;
  final matching = all.where((r) => upstream?.startsWith('${r.name}/') == true);
  return matching.singleOrNull ??
      all.where((r) => r.name == 'origin').firstOrNull;
}

bool _fetchNeedsCredentials(Object error) =>
    error is GitError &&
    (error.diagnostic == 'authentication' ||
        error.diagnostic == 'interactionRequired');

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
  // Keep the comparison local to this attempt. An overflow or failed read
  // cannot establish equality, so the caller must still refresh in that case.
  Future<String?> _autoFetchReferences(bool Function() current) async {
    try {
      final result = await _git(_graphReferenceArgs,
          nonInteractive: true, current: current);
      final refs = result.stdout as String;
      return const LineSplitter().convert(refs).length > 1024 ? null : refs;
    } catch (_) {
      return null;
    }
  }

  /// One tick owned by the workbench scheduler. Avoid ordinary status refresh
  /// and Askpass setup, including for the preliminary catalog and branch reads.
  Future<GitAutoFetchOutcome> autoFetch({
    required bool all,
    required bool prune,
    required bool Function() current,
    void Function()? onReferencesChanged,
  }) async {
    if (!current()) return GitAutoFetchOutcome.cancelled;
    if (runner != null) return GitAutoFetchOutcome.failed;
    try {
      final catalog =
          await _readRemotes(current: current, nonInteractive: true);
      if (!current()) return GitAutoFetchOutcome.cancelled;
      var targets = catalog.entries;
      if (targets.isEmpty) return GitAutoFetchOutcome.noRemote;
      if (!all && targets.length > 1) {
        String? upstream;
        await _readPorcelain(
          current: current,
          nonInteractive: true,
          statusLimit: 1,
          expandUntracked: false,
          hideUntracked: true,
          ignoreSubmodules: true,
          similarityThreshold: 50,
          onBranch: (line) {
            // Git branch names cannot contain ".." or spaces.
            upstream = RegExp(r'^## [^ ]+\.\.\.([^ ]+)').firstMatch(line)?[1];
          },
        );
        if (!current()) return GitAutoFetchOutcome.cancelled;
        final remote = defaultFetchRemote(catalog, upstream);
        if (remote == null) return GitAutoFetchOutcome.failed;
        targets = [remote];
      }
      final before = onReferencesChanged == null
          ? null
          : await _autoFetchReferences(current);
      final results = await fetchRemotes(catalog, targets,
          current: current, prune: prune, nonInteractive: true);
      if (!current() || results.any((r) => r.cancelled)) {
        return GitAutoFetchOutcome.cancelled;
      }
      if (onReferencesChanged != null &&
          (before == null || before != await _autoFetchReferences(current))) {
        if (!current()) return GitAutoFetchOutcome.cancelled;
        onReferencesChanged();
      }
      if (results.any((r) => r.authenticationFailed)) {
        return GitAutoFetchOutcome.authenticationFailed;
      }
      return results.every((r) => r.ok)
          ? GitAutoFetchOutcome.success
          : GitAutoFetchOutcome.failed;
    } catch (error) {
      if (!current() || error is GitRunFailure && error.status == 'cancelled') {
        return GitAutoFetchOutcome.cancelled;
      }
      return _fetchNeedsCredentials(error)
          ? GitAutoFetchOutcome.authenticationFailed
          : GitAutoFetchOutcome.failed;
    }
  }

  /// Serialize writes to one repository. A failed remote does not prevent a
  /// later remote from succeeding. A cancellation stops the whole selection.
  Future<List<GitFetchResult>> fetchRemotes(
      GitRemoteCatalog catalog, List<GitRemote> targets,
      {required bool Function() current,
      bool prune = false,
      bool nonInteractive = false,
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
            current,
            nonInteractive: nonInteractive);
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
        results.add(GitFetchResult._(name, '$reason部分引用可能已更新。',
            cancelled: stopped,
            authenticationFailed: _fetchNeedsCredentials(error)));
      }
    }
    return List.unmodifiable(results);
  }
}
