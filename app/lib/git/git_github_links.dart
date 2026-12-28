part of 'git_cli.dart';

enum GitHubLinkWarning { unpublished, ahead, behind, dirty }

typedef GitHubFileLink = ({
  Uri uri,
  String? head,
  String branch,
  GitHubLinkWarning? warning,
});

/// Parse only fetch addresses. A redacted display label or an arbitrary
/// user-supplied URL must never become the destination of an external open.
Map<String, String> _githubDestinations(GitRemoteCatalog catalog) {
  final result = <String, String>{};
  final format = RegExp(
      r'^(?:https://github\.com/|git@github\.com:)([a-z0-9][a-z0-9-]{0,38}/[a-z0-9._-]{1,100}?)(?:\.git)?$',
      caseSensitive: false);
  for (final entry in catalog.entries) {
    final value = format.firstMatch(catalog._targets[entry] ?? '')?[1];
    if (value != null && !const ['.', '..'].contains(value.split('/').last)) {
      result[entry.name] = value;
    }
  }
  return result;
}

String? _linkRemote(Iterable<String> names, String ref) {
  final matches = names.where((name) => ref.startsWith('$name/'));
  return matches.length == 1 ? matches.first : null;
}

extension GitHubLinks on GitCli {
  Future<GitHubFileLink> vscodeDevLink(
      {String? file,
      bool includeFile = true,
      int? startLine,
      int? endLine,
      bool ensurePublished = true}) async {
    final targets = _githubDestinations(await remotes());
    if (targets.isEmpty) throw GitError('没有可用于链接的 GitHub 远端。');
    var path = '';
    if (file != null) {
      if (!p.isAbsolute(file) || !p.isWithin(root, p.normalize(file))) {
        throw GitError('文件不属于此仓库。');
      }
      path = p.split(p.relative(p.normalize(file), from: root)).join('/');
    }
    final state = await readStatus(statusLimit: 10000);
    if (state.head == null) throw GitError('请先创建提交。');
    final tracking = state.tracking;
    final remote = _linkRemote(targets.keys, tracking.upstream ?? '');
    final destination = targets[remote] ?? targets.values.first;
    final revision = state.branch == 'HEAD' ? state.head! : state.branch;
    String encode(String value) =>
        value.split('/').map(Uri.encodeComponent).join('/');
    var link =
        'https://vscode.dev/github/$destination/blob/${encode(revision)}';
    if (includeFile && path.isNotEmpty) {
      link += '/${encode(path)}';
      if (startLine != null && startLine > 0) {
        link += '#L$startLine';
        if (endLine != null && endLine > startLine) link += '-L$endLine';
      }
    }
    GitHubLinkWarning? warning;
    if (ensurePublished && file != null) {
      if (tracking.upstream == null && state.branch != 'HEAD') {
        warning = GitHubLinkWarning.unpublished;
      } else if (tracking.ahead > 0) {
        warning = GitHubLinkWarning.ahead;
      } else if (tracking.behind > 0) {
        warning = GitHubLinkWarning.behind;
      } else if (state.didHitLimit ||
          state.entries.any((e) => e.path == path && !e.isIgnored)) {
        warning = GitHubLinkWarning.dirty;
      }
    }
    return (
      uri: Uri.parse(link),
      head: state.head,
      branch: state.branch,
      warning: warning
    );
  }

  Future<Uri> githubCommitLink(String id) async {
    if (!RegExp(r'^(?:[a-f0-9]{40}|[a-f0-9]{64})$').hasMatch(id)) {
      throw GitError('无效的提交 ID。');
    }
    final catalog = await remotes();
    final targets = _githubDestinations(catalog);
    final refs = await _git([
      'for-each-ref',
      '--count=1025',
      '--format=%(refname)',
      '--contains=$id',
      'refs/remotes/'
    ]);
    final lines = const LineSplitter().convert(refs.stdout as String);
    if (lines.length > 1024) throw GitError('远端引用过多，无法确认提交来源。');
    const prefix = 'refs/remotes/';
    final names = catalog.entries.map((remote) => remote.name);
    final containing = {
      for (final ref in lines)
        if (ref.startsWith(prefix))
          _linkRemote(names, ref.substring(prefix.length)),
    };
    for (final name in ['upstream', 'origin', ...targets.keys]) {
      if (containing.contains(name) && targets.containsKey(name)) {
        return Uri.https('github.com', '/${targets[name]}/commit/$id');
      }
    }
    throw GitError('没有包含此提交的 GitHub 远端。');
  }
}
