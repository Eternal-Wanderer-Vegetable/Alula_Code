part of 'git_cli.dart';

/// A read of a single remote branch. Git consults the configured credential
/// helpers first. A rejection ends this call, including a silent call. Only
/// a new invocation may try again. No result or credential is cached here.
extension GitHttps on GitCli {
  Future<String?> readHttpsBranch(
    String url,
    String branch, {
    required bool interactive,
  }) async {
    // Injected ProcessRunner callbacks do not implement the native transport,
    // cancellation or credential policy. Never fall back to one for HTTPS.
    if (runner != null) throw const GitRunFailure('unavailable');
    if (!_validHttpsTarget(url) || !_validRemoteBranch(branch)) {
      throw GitError('需要不含凭据的 HTTPS 仓库地址和明确的分支名称。');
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

// Reject ambiguous spellings before resolution. In particular, parsing a
// URL first could normalize away path traversal or an empty user-info field.
bool _validHttpsTarget(String url) {
  if (url.length > 4096 ||
      !RegExp(r'^https://(?:[a-zA-Z0-9.-]+|\[[0-9a-fA-F:]+\])(?::[0-9]{1,5})?/[a-zA-Z0-9._~/\-]+$')
          .hasMatch(url)) {
    return false;
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty || uri.port < 1 || uri.port > 65535) {
    return false;
  }
  final path = url.substring(url.indexOf('/', 'https://'.length) + 1);
  return path.split('/').every((s) => s.isNotEmpty && s != '.' && s != '..');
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
