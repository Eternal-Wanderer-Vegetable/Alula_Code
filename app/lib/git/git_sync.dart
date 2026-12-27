part of 'git_cli.dart';

enum GitSyncStep { pull, push }

/// The confirmation and both transfers refer to the same configured upstream.
class GitSyncPlan {
  const GitSyncPlan._(this.pull);
  final GitPullPlan pull;
  String get head => pull.head;
  String get localBranch => pull.localBranch;
  GitRemote get remote => pull.remote;
  String get branch => pull.branch;
  int get ahead => pull.ahead;
  int get behind => pull.behind;
  bool get readOnly => remote.isReadOnly;
}

class GitSyncResult {
  const GitSyncResult._(this.pullOutcome,
      {this.pushed = false, this.trackingVerified = false});
  final GitPullOutcome pullOutcome;
  final bool pushed;
  final bool trackingVerified;
}

extension GitSync on GitCli {
  Future<GitSyncPlan> planSync(GitRemoteCatalog catalog) async {
    final target = await planPull(catalog);
    if (!target.remote.isReadOnly && !catalog.supportsPush(target.remote)) {
      throw GitError('请检查同步所用的推送地址是否唯一、受支持且不含凭据。');
    }
    return GitSyncPlan._(target);
  }

  Future<GitSyncResult> sync(GitSyncPlan plan,
      {required bool Function() current,
      bool rebase = false,
      bool pullTags = true,
      bool autoStash = false,
      bool fetchOnPull = false,
      bool pruneOnFetch = false,
      bool replaceTagsWhenPull = false,
      bool followTags = false,
      Future<bool> Function(List<String> tags)? confirmReplaceTags,
      Future<bool> Function()? confirmRebased,
      void Function(GitSyncStep)? onStep}) async {
    const cancelled = GitSyncResult._(GitPullOutcome.cancelled);
    if (!current()) return cancelled;
    var phase = '同步拉取失败。';
    try {
      GitStatusData? completed;
      onStep?.call(GitSyncStep.pull);
      final outcome = await pull(plan.pull,
          current: current,
          rebase: rebase,
          pullTags: pullTags,
          autoStash: autoStash,
          fetchOnPull: fetchOnPull,
          pruneOnFetch: pruneOnFetch,
          replaceTagsWhenPull: replaceTagsWhenPull,
          confirmReplaceTags: confirmReplaceTags,
          confirmRebased: confirmRebased,
          onSuccess: (state) => completed = state);
      // The fixed sync command checks the original outgoing count. Even if
      // integration has caught up completely, follow-tags can still send tags.
      if (outcome != GitPullOutcome.success ||
          plan.readOnly ||
          plan.ahead == 0) {
        return GitSyncResult._(outcome);
      }
      if (!current()) return cancelled;
      phase = '拉取已完成，推送失败。';
      final after = completed;
      if (after == null ||
          after.branch != plan.localBranch ||
          after.tracking.upstream != '${plan.remote.name}/${plan.branch}') {
        throw GitError('上游已变化，未执行推送。');
      }
      onStep?.call(GitSyncStep.push);
      if (!current()) return cancelled;
      // Pin the integrated HEAD and explicit local:upstream pair, including
      // with follow-tags. An independent pushRemote cannot redirect sync.
      final target = await _planTransfer(plan.pull._catalog,
          publishing: false,
          afterPull: after,
          remote: plan.remote,
          branch: plan.branch,
          followTags: followTags);
      if (!current()) return cancelled;
      final verified = await push(target, current: current);
      return GitSyncResult._(outcome, pushed: true, trackingVerified: verified);
    } on GitPushInterrupted catch (error) {
      throw GitPushInterrupted._afterPull(error);
    } on GitError catch (error) {
      throw GitError('$phase${error.message}', diagnostic: error.diagnostic);
    } on GitRunFailure catch (error) {
      if (error.status == 'cancelled') return cancelled;
      throw GitError('$phase$error');
    } on GitUnavailable catch (error) {
      throw GitError('$phase${error.message}');
    }
  }
}
