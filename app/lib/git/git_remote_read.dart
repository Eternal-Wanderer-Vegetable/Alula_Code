part of 'git_cli.dart';

extension _RemoteRead on GitCli {
  Future<String?> _readRemoteBranch(
    String url,
    String branch,
    bool interactive,
  ) async {
    // Only the native transport enforces the prompt and cancellation policy.
    if (runner != null) throw const GitRunFailure('unavailable');
    if (!_validRemoteBranch(branch)) {
      throw GitError('需要明确的远端分支名称。');
    }
    final ref = 'refs/heads/$branch';
    final result = await _git(['ls-remote', '--heads', '--', url, ref],
        nonInteractive: !interactive);
    final text = result.stdout as String;
    if (text.isEmpty) return null;
    final fields = text.split('\t');
    if (fields.length != 2 ||
        fields.last != '$ref\n' ||
        !RegExp(r'^(?:[0-9a-f]{40}|[0-9a-f]{64})$').hasMatch(fields.first)) {
      throw GitError('无法确认远端分支的读取结果。');
    }
    return fields.first;
  }
}

bool _validRemoteBranch(String branch) =>
    branch.isNotEmpty &&
    branch.length <= 1024 &&
    !branch.startsWith('-') &&
    !branch.contains('..') &&
    !branch.contains('@{') &&
    !branch.endsWith('.') &&
    !RegExp(r'[\x00-\x20\x7f~^:?*\[\\]').hasMatch(branch) &&
    branch.split('/').every(
        (s) => s.isNotEmpty && !s.startsWith('.') && !s.endsWith('.lock'));
