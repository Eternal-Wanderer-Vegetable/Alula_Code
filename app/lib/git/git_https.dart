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
    if (!_validHttpsTarget(url)) {
      throw GitError('需要不含凭据的 HTTPS 仓库地址。');
    }
    return _readRemoteBranch(url, branch, interactive);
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
