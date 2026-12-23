part of 'git_cli.dart';

typedef GitBlameRaw = ({String head, String index, String incremental});

/// Each active read owns its cancellation tickets. No index mutation, files
/// from the working directory, or uncommitted buffer bytes go to blame.
class GitBlameReader {
  GitBlameReader(GitCli repository)
      : _git = GitCli(
            root: repository.root,
            resolveInstallation: repository.resolveInstallation,
            runner: repository.runner,
            commands: repository.runner == null
                ? AlulaGitRunner(AlulaCore.load())
                : null);

  final GitCli _git;
  bool _closed = false;
  static const maxSize = 512 * 1024;

  void close() {
    if (_closed) return;
    _closed = true;
    _git._commands?.close();
  }

  Future<GitBlameRaw?> read({
    required String commit,
    required String path,
    required bool ignoreWhitespace,
    String? indexPath,
  }) async {
    bool valid(String name) =>
        !p.isAbsolute(name) &&
        !name.contains('\x00') &&
        p
            .split(name)
            .every((s) => !{'.', '..', '.git'}.contains(s.toLowerCase())) &&
        name.isNotEmpty;
    if (_closed ||
        !GitGraphHistory._oid.hasMatch(commit) ||
        !valid(path) ||
        (indexPath != null && !valid(indexPath))) {
      return null;
    }
    Future<String> blob(String id, String name) async {
      final bytes = await _git.readFileVersion(
          (commit: id, path: name, exists: true),
          maxBytes: maxSize);
      if (_closed || bytes.length > maxSize || bytes.contains(0)) {
        throw const FormatException();
      }
      return utf8.decode(bytes).replaceAll('\r\n', '\n');
    }

    final head = await blob(commit, path);
    if (head.isEmpty || '\n'.allMatches(head).length >= 8192) return null;
    final index = indexPath == null ? head : await blob('', indexPath);
    final result = await _git._git([
      'blame',
      '--root',
      '--incremental',
      '--encoding=UTF-8',
      if (ignoreWhitespace) '-w',
      commit,
      '--',
      path,
    ], current: () => !_closed);
    final incremental = result.stdout as String;
    if (_closed || incremental.length > 2000000) return null;
    return (head: head, index: index, incremental: incremental);
  }
}
