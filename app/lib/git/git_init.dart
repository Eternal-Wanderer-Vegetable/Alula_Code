part of 'git_cli.dart';

String? _initialBranch(String input, String separator, String? version) {
  // Git before 2.28 does not accept -b. An empty setting also leaves branch
  // selection to Git (including init.defaultBranch).
  if (input.isEmpty) return null;
  final match = RegExp(r'^(\d+)\.(\d+)\b').firstMatch(version ?? '');
  final major = int.tryParse(match?[1] ?? '') ?? 0;
  final minor = int.tryParse(match?[2] ?? '') ?? 0;
  if (major < 2 || major == 2 && minor < 28) return null;
  GitError invalid() => GitError('默认分支名称无效，请检查 git.defaultBranchName。',
      diagnostic: 'invalidBranch');
  if (input.length > 1024 || separator.length > 1024) throw invalid();
  final name = normalizeGitBranchName(input, separator);
  if (!_remoteName(name) || utf8.encode(name).length > 1024) throw invalid();
  return name;
}

extension GitInit on GitCli {
  /// The native supervisor exclusively owns the creation check and write.
  /// Ordinary rev-parse probes alone cannot rule out a damaged or bare repo.
  Future<GitStatusData> initRepository({
    String defaultBranchName = 'main',
    String branchWhitespaceChar = '-',
    int statusLimit = 10000,
    required bool Function() current,
  }) async {
    if (!current()) throw GitError('已取消初始化。', diagnostic: 'cancelled');
    if (runner != null ||
        !p.isAbsolute(root) ||
        root.contains('\x00') ||
        p.split(root).any((s) => s == '.' || s == '..')) {
      throw GitError('请选择有效的本地目录。', diagnostic: 'writeChanged');
    }
    RangeError.checkValueInInterval(statusLimit, 0, 0x7fffffff, 'statusLimit');
    final String? branch;
    try {
      final installation =
          await (resolveInstallation?.call() ?? _discovery.resolve());
      branch = _initialBranch(
          defaultBranchName, branchWhitespaceChar, installation.version);
      await _git([
        'init',
        if (branch != null) ...['-b', branch]
      ], current: current, nonInteractive: true);
    } on GitRunFailure catch (error) {
      throw GitError(error.toString(), diagnostic: error.status);
    } on GitUnavailable catch (error) {
      throw GitError(error.message, diagnostic: 'unavailable');
    } on GitError catch (error) {
      if (!current() && error.diagnostic == null) {
        throw GitError('已取消初始化。', diagnostic: 'cancelled');
      }
      rethrow;
    }

    // Never repeat init (or clean up .git) when the creation succeeded and
    // only a subsequent read failed, e.g. a status output limit or a switch.
    GitError unverified() => GitError('Git 仓库已创建，但未能核对初始状态，请刷新仓库，勿重复初始化。',
        diagnostic: 'initReadFailed');
    try {
      if (!current()) throw unverified();
      final actual = await worktreeRoot();
      if (!current() || actual == null || !p.equals(actual, root)) {
        throw unverified();
      }
      final state = await readStatus(statusLimit: statusLimit);
      if (!current() ||
          state.head != null ||
          state.branch.isEmpty ||
          state.branch == 'HEAD' ||
          branch != null && state.branch != branch ||
          state.tracking.operation != null ||
          state.entries.any((e) => !e.isUntracked)) {
        throw unverified();
      }
      return state;
    } on GitRunFailure {
      throw unverified();
    } on GitError {
      throw unverified();
    } on GitUnavailable {
      throw unverified();
    } on FileSystemException {
      throw unverified();
    } on FormatException {
      throw unverified();
    }
  }
}
