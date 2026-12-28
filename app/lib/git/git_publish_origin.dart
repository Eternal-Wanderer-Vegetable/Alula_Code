part of 'git_cli.dart';

extension GitPublishOrigin on GitCli {
  /// An empty repository needs no initial fetch. Compare both transports
  /// using the original configuration, not the redacted picker labels.
  Future<GitRemoteCatalog> ensurePublishOrigin(String url,
      {required bool Function() current, bool create = true}) async {
    var catalog = await remotes();
    if (create && catalog.entries.every((r) => r.name != 'origin')) {
      final error = validateRemoteUrl(url);
      if (error != null) throw GitError(error);
      await _writeRemote(
          catalog, ['remote', 'add', '--', 'origin', url], current);
      catalog = await remotes();
    }
    final remote =
        catalog.entries.where((r) => r.name == 'origin').singleOrNull;
    if (remote == null ||
        catalog._targets[remote] != url ||
        catalog._pushTargets[remote] != url ||
        !current()) {
      throw GitError('origin 地址不匹配，未覆盖配置或推送。');
    }
    return catalog;
  }
}
