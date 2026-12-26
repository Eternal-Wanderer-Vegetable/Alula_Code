part of 'git_cli.dart';

enum GitStashMode {
  tracked('git.stash', '储藏更改'),
  includeUntracked('git.stashIncludeUntracked', '储藏更改（包括未跟踪的文件）'),
  staged('git.stashStaged', '仅储藏暂存的更改');

  const GitStashMode(this.command, this.label);
  final String command;
  final String label;

  bool includes(GitStatusEntry entry) =>
      entry.hasStagedChanges ||
      this != staged && entry.hasUnstagedChanges ||
      this == includeUntracked && entry.isUntracked;

  void validate(List<GitStatusEntry> entries) {
    if (entries.any((e) => e.isConflict)) {
      throw GitError('请先解决冲突，再储藏更改。');
    }
    if (!entries.any(includes)) {
      throw GitError(this == staged ? '没有可储藏的暂存更改。' : '没有可储藏的更改。');
    }
  }
}

bool gitSupportsStagedStash(String? version) {
  final parts =
      RegExp(r'^(\d+)\.(\d+)(?:\.(\d+))?([.+-].*)?$').firstMatch(version ?? '');
  if (parts == null) return false;
  final major = int.tryParse(parts[1]!) ?? 0;
  final minor = int.tryParse(parts[2]!) ?? 0;
  if (major != 2) return major > 2;
  if (minor != 35) return minor > 35;
  return (int.tryParse(parts[3] ?? '') ?? 0) > 0 ||
      !RegExp(r'^(-|\.rc)').hasMatch(parts[4] ?? '');
}

String gitStashPrefill(
        {required bool useCommitInput,
        required String input,
        required String? template}) =>
    useCommitInput && input != template ? input : '';

String? gitStashMessageError(String message) =>
    message.contains('\x00') || utf8.encode(message).length > 8192
        ? '储藏消息不能包含空字符，且最多为 8192 个 UTF-8 字节。'
        : null;

extension GitStashCreation on GitCli {
  Future<String?> _stashTip() async {
    final result = await _git(
        ['rev-parse', '--verify', '--quiet', 'refs/stash'],
        allowedExitCode: 1);
    if (result.exitCode == 1) return null;
    final id = (result.stdout as String).trim();
    if (!GitGraphHistory._oid.hasMatch(id)) {
      throw GitError('无法核对储藏记录，请刷新仓库。');
    }
    return id;
  }

  Future<String> createStash(GitStashMode mode,
      {String message = '',
      required String head,
      required bool Function() current,
      ({String branch, String? head, String index})? expected}) async {
    final problem = gitStashMessageError(message);
    if (problem != null) throw GitError(problem);
    if (!current()) throw GitError('已取消储藏。');
    mode.validate(
        await status(expandUntracked: mode == GitStashMode.includeUntracked));
    final before = await _stashTip();
    if (!current() ||
        (expected != null
            ? expected.head != head || await commitState() != expected
            : await _headRevision() != head)) {
      throw GitError('分支、HEAD 或暂存内容已变化，请重新检查后再储藏。');
    }
    try {
      await _git([
        'stash',
        'push',
        if (mode == GitStashMode.includeUntracked) '-u',
        if (mode == GitStashMode.staged) '-S',
        if (message.isNotEmpty) ...['-m', message],
      ], current: current);
    } catch (_) {
      // Git can write refs/stash and then fail to reverse a staged patch.
      // Never replay the operation or silently discard the recovery point.
      if (current()) {
        final after = await _stashTip();
        if (after != null && after != before) {
          throw GitError('已写入储藏，但工作树清理未完成。请先核对储藏记录和原修改，勿重复储藏。');
        }
      }
      rethrow;
    }
    final after = await _stashTip();
    if (after == null || after == before) {
      throw GitError('未发现新的储藏记录，请检查当前更改。');
    }
    return after;
  }
}
