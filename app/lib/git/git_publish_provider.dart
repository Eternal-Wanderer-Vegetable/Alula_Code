/// An explicit hand-off for a repository without a configured remote.
abstract interface class GitPublishProvider {
  String get name;

  /// Recheck [current] before acting after a prompt. Return true to accept
  /// the handoff or false on user cancellation. Git state is checked separately.
  Future<bool> publishRepository({
    required String root,
    required String branch,
    required String head,
    required bool Function() current,
  });
}
