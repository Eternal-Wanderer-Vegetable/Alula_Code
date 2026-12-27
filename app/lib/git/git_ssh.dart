part of 'git_cli.dart';

/// Read one branch through system Git and SSH. Leave host verification,
/// identity selection and agent access to the configured SSH client.
extension GitSsh on GitCli {
  Future<String?> readSshBranch(
    String url,
    String branch, {
    required bool interactive,
  }) async {
    if (!_validSshTarget(url)) {
      throw GitError('需要明确的 SSH 仓库地址，地址中不能包含口令。');
    }
    return _readRemoteBranch(url, branch, interactive);
  }
}

bool _validSshTarget(String url) {
  // A login name is common in SSH clone URLs. Never allow a password,
  // percent escapes or shell syntax. Reject traversal before normalization.
  if (url.length > 4096 ||
      !RegExp(r'^ssh://(?:[a-zA-Z0-9_][a-zA-Z0-9._-]*@)?(?:[a-zA-Z0-9.-]+|\[[0-9a-fA-F:]+\])(?::[1-9][0-9]{0,4})?/[a-zA-Z0-9._~/\-]+$')
          .hasMatch(url)) {
    return false;
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty || (uri.hasPort && uri.port > 65535)) {
    return false;
  }
  final path = url.substring(url.indexOf('/', 'ssh://'.length) + 1);
  return path.split('/').every((s) => s.isNotEmpty && s != '.' && s != '..');
}
