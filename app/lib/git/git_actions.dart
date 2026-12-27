import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'git_output.dart';
import 'git_post_commit.dart';
import 'git_smart_commit.dart';
import 'git_commit_hooks.dart';
import 'git_status_store.dart';

enum GitAction { commit, publish, sync }

/// Both surfaces derive from the same immutable status and only this root's
/// live operations. Displaying a command never grants the ability to run it.
class GitActions {
  GitActions(this.status, this.setting, GitOutput output, {this.remembered})
      : operations = {
          for (final op in output.running)
            if (output.rootFor(op.repository) == status.root &&
                (op.command != 'worktree' || op.writesWorktree)) op.command
        };

  final GitStatusSnapshot status;
  final GitPostCommit? remembered;
  final Object? Function(String) setting;
  final Set<String> operations;
  bool get detached => status.branch == 'HEAD';
  bool get committing => operations.contains('commit');
  bool get syncing =>
      operations.any(const {'sync', 'push', 'pull', 'publish'}.contains);
  bool get checkingOut => operations.contains('checkout');
  bool get busy => committing || syncing || checkingOut ||
      operations.contains('update-ref') || operations.contains('stash') ||
      operations.contains('worktree') ||
      operations.any(const {'merge', 'rebase', 'cherry-pick'}.contains);
  bool get continuing => status.tracking.merging || status.tracking.rebasing;
  bool get _newFiles =>
      status.untracked && setting('git.untrackedChanges') != 'hidden';

  String get branchLabel {
    final name =
        detached ? status.head?.substring(0, 8) ?? 'HEAD' : status.branch;
    final step = status.tracking.rebaseProgress;
    final suffix = step == null ? '' : ' $step';
    return name +
        (status.unstaged || _newFiles ? '*' : '') +
        (status.staged ? '+' : '') +
        (continuing ? '!' : '') +
        (status.tracking.rebasing ? '（正在变基$suffix）' : '');
  }

  bool get _suggestCommit {
    if (status.staged) return true;
    final smart = setting('git.enableSmartCommit') == true;
    if (!smart && setting('git.suggestSmartCommit') == false) return false;
    if (smart && setting('git.smartCommitChanges') == 'tracked') {
      return status.unstaged;
    }
    return status.unstaged ||
        _newFiles && setting('git.untrackedChanges') != 'separate';
  }

  bool get diverged => status.tracking.ahead > 0 || status.tracking.behind > 0;
  GitAction? get primary {
    if (setting('scm.showActionButton') == false) return null;
    final show = setting('git.showActionButton');
    bool visible(String key) => show is! Map || show[key] != false;
    final commit = visible('commit') ? GitAction.commit : null;
    if (commit != null && _suggestCommit) return commit;
    if (!detached && !continuing && !committing) {
      if (status.tracking.upstream == null) {
        if (visible('publish')) return GitAction.publish;
      } else if (diverged && visible('sync')) {
        return GitAction.sync;
      }
    }
    return commit;
  }

  bool get menu => primary == GitAction.commit &&
      status.tracking.operation == null && !detached;
  GitPostCommit get postCommitChoice => detached || status.tracking.operation != null
      ? GitPostCommit.none
      : remembered ?? GitPostCommit.fromSetting(setting('git.postCommitCommand'));
  String? get postCommit =>
      menu && postCommitChoice != GitPostCommit.none ? postCommitChoice.label : null;

  bool get canSync =>
      !busy && !detached && status.head != null &&
      status.tracking.upstream != null && !status.conflicts &&
      status.tracking.operation == null && !status.tracking.rebasePending;

  bool get canPublish =>
      !busy && !detached && status.head != null &&
      status.tracking.upstream == null && !status.conflicts &&
      status.tracking.operation == null && !status.tracking.rebasePending;

  bool get canCommit =>
      primary == GitAction.commit && canAcceptInput;

  bool get canAcceptInput => canStartCommit && (continuing || _suggestCommit);

  bool get canAmend => canStartCommit && status.head != null &&
      status.tracking.operation == null;

  bool get canCommitAll => canStartCommit &&
      (status.staged || canStageForCommit(status, gitCommitPolicy(setting)));

  bool get canStartCommit =>
      setting('git.showCommitInput') != false &&
      !busy &&
      !operations.contains('add') &&
      !operations.contains('reset') &&
      !status.conflicts &&
      !status.tracking.rebasePending &&
      (status.tracking.operation == null ||
          status.tracking.operationHead?.isNotEmpty == true);

  String get syncCounts {
    final t = status.tracking;
    return [
      if (t.behind > 0) '${t.behind}↓',
      if (t.ahead > 0) '${t.ahead}↑',
    ].join(' ');
  }

  String get syncHint {
    final t = status.tracking;
    if (t.behind > 0 && t.ahead > 0) {
      return '与 ${t.upstream} 同步，拉取 ${t.behind} 个提交，推送 ${t.ahead} 个提交';
    }
    if (t.behind > 0) return '从 ${t.upstream} 拉取 ${t.behind} 个提交';
    if (t.ahead > 0) return '向 ${t.upstream} 推送 ${t.ahead} 个提交';
    return '同步更改';
  }

  IconData get branchIcon {
    if (checkingOut) return Icons.hourglass_top;
    if (detached) return Icons.commit;
    if (continuing) return Icons.warning_amber;
    if (status.staged) return Icons.playlist_add_check;
    if (status.unstaged || _newFiles) return Icons.edit_outlined;
    return Icons.call_split;
  }

  String get progress {
    if (operations.contains('stash')) return '正在储藏更改…';
    if (operations.contains('merge')) return '正在执行合并操作…';
    if (operations.contains('rebase')) return '正在执行变基操作…';
    if (operations.contains('cherry-pick')) return '正在执行拣选操作…';
    if (checkingOut) return '正在签出更改…';
    if (committing) return continuing ? '正在继续…' : '正在提交更改…';
    return status.tracking.upstream == null ? '正在发布分支…' : '正在同步更改…';
  }

  String get title => switch (primary) {
        GitAction.publish => '发布分支',
        GitAction.sync => '同步更改 $syncCounts',
        GitAction.commit => continuing ? '继续' : postCommit ?? '提交',
        null => '',
      };

  String get hint {
    if (busy) return progress;
    if (status.tracking.rebasePending) return '变基状态不完整，请核对仓库后刷新';
    if (primary == GitAction.publish) {
      if (status.head == null) return '请先提交更改再发布分支';
      return canPublish ? '发布分支“${status.branch}”' : '请先完成当前 Git 操作再发布';
    }
    if (primary == GitAction.sync) return canSync ? syncHint : '$syncHint（暂不可用）';
    if (postCommit != null) return canCommit ? postCommit! : '$postCommit（暂不可用）';
    if (continuing) {
      final label = status.tracking.rebasing ? '继续变基' : '继续合并';
      if (status.conflicts) return '$label前请解决冲突';
      return canStartCommit ? label : '$label（暂不可用）';
    }
    if (status.conflicts) return '提交前请解决冲突';
    if (status.tracking.cherryPicking && !canStartCommit) {
      return '提交拣选结果（暂不可用）';
    }
    if (!status.staged) {
      if (!canAcceptInput) return '没有暂存的更改';
      final policy = gitCommitPolicy(setting);
      if (!policy.smart) return '选择是否暂存并提交更改';
      return policy.tracked ? '提交已跟踪的更改' : '提交全部更改';
    }
    return detached ? '提交更改' : '在“${status.branch}”上提交更改';
  }
}

enum GitAmend {
  normal('git.commitAmend', '提交（修改上次提交）'),
  staged('git.commitStagedAmend', '提交暂存的更改（修改上次提交）'),
  all('git.commitAllAmend', '提交全部更改（修改上次提交）'),
  skip('git.commitAmendNoVerify', '修改上次提交（跳过验证）', noVerify: true),
  stagedSkip('git.commitStagedAmendNoVerify', '用暂存的更改修改上次提交（跳过验证）', noVerify: true),
  allSkip('git.commitAllAmendNoVerify', '用全部更改修改上次提交（跳过验证）', noVerify: true);

  const GitAmend(this.id, this.title, {this.noVerify = false});
  final String id;
  final String title;
  final bool noVerify;

  bool get includeAll => this == all || this == allSkip;
  bool get smart => this == normal || this == skip;
}

class GitActionButton extends StatelessWidget {
  const GitActionButton(
      {super.key, required this.actions, required this.commit, required this.commitStaged, required this.commitAll,
      required this.noVerify, required this.amend, required this.undoCommit,
      this.publish, this.sync, this.commitWith});

  final GitActions actions;
  final void Function({bool signOff}) commit;
  final void Function({bool signOff}) commitStaged;
  final void Function({bool signOff}) commitAll;
  final ValueChanged<GitNoVerifyCommit> noVerify;
  final ValueChanged<GitAmend> amend;
  final VoidCallback undoCommit;
  final VoidCallback? publish;
  final VoidCallback? sync;
  final ValueChanged<GitPostCommit>? commitWith;

  @override
  Widget build(BuildContext context) {
    final action = actions.primary;
    if (action == null) return const SizedBox.shrink();
    final enabled = actions.canCommit;
    final showHistory = switch (actions.setting('git.showActionButton')) {
      {'commit': false} => false,
      _ => true,
    };
    final canAmend = actions.canAmend;
    void choose(GitPostCommit choice) {
      if (commitWith != null) {
        commitWith!(choice);
      } else if (choice == GitPostCommit.none) {
        commit();
      }
    }
    return Row(children: [
      Expanded(
          child: Tooltip(
              message: actions.hint,
              child: FilledButton.icon(
                key: ValueKey('${action.name}-button'),
                onPressed: switch (action) {
                  GitAction.publish => actions.canPublish ? publish : null,
                  GitAction.sync => actions.canSync ? sync : null,
                  GitAction.commit => enabled && (actions.postCommit == null || commitWith != null)
                      ? () => choose(actions.postCommitChoice)
                      : null,
                },
                icon: Icon(
                    actions.busy
                        ? Icons.hourglass_top
                        : switch (action) {
                            GitAction.commit => switch (actions.postCommitChoice) {
                              GitPostCommit.none => Icons.check,
                              GitPostCommit.push => Icons.arrow_upward,
                              GitPostCommit.sync => Icons.sync,
                            },
                            GitAction.publish => Icons.cloud_upload_outlined,
                            GitAction.sync => Icons.sync,
                          },
                    size: 14),
                label: Text(actions.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    textStyle: const TextStyle(fontSize: 12)),
              ))),
      if (actions.menu || !actions.detached && actions.status.head != null &&
          actions.status.tracking.operation == null && showHistory)
        PopupMenuButton<String>(
          key: const ValueKey('git-commit-menu'),
          enabled: enabled || actions.canCommitAll || canAmend,
          tooltip: '更多提交操作',
          icon: const Icon(Icons.arrow_drop_down),
          onSelected: (value) {
            if (value == 'git.undoCommit') undoCommit();
            if (value == 'commit') choose(GitPostCommit.none);
            if (value == 'git.push') choose(GitPostCommit.push);
            if (value == 'git.sync') choose(GitPostCommit.sync);
            if (value == 'commitStaged') commitStaged();
            if (value == 'commitAll') commitAll();
            if (value == 'commitSigned') commit(signOff: true);
            if (value == 'commitStagedSigned') commitStaged(signOff: true);
            if (value == 'commitAllSigned') commitAll(signOff: true);
            for (final variant in GitAmend.values) {
              if (value == variant.id) amend(variant);
            }
            for (final variant in GitNoVerifyCommit.values) {
              if (value == variant.id) noVerify(variant);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'commit', enabled: enabled, child: const Text('提交')),
            PopupMenuItem(value: 'commitStaged', enabled: enabled && actions.status.staged,
                child: const Text('提交暂存的更改')),
            PopupMenuItem(value: 'commitAll', enabled: actions.canCommitAll,
                child: const Text('提交全部更改')),
            PopupMenuItem(value: 'git.undoCommit', enabled: canAmend, child: const Text('撤销上次提交')),
            for (final variant in GitAmend.values)
              if (!variant.noVerify || actions.setting('git.allowNoVerifyCommit') == true)
                PopupMenuItem(value: variant.id, enabled: canAmend, child: Text(variant.title)),
            const PopupMenuDivider(),
            for (final choice in [GitPostCommit.push, GitPostCommit.sync])
              PopupMenuItem(value: choice.command,
                  key: ValueKey('git-commit-${choice.name}'),
                  enabled: enabled && actions.menu && commitWith != null,
                  child: Text(choice.label)),
            const PopupMenuDivider(),
            PopupMenuItem(value: 'commitSigned', enabled: enabled,
                child: const Text('提交并添加尾注')),
            PopupMenuItem(value: 'commitStagedSigned', enabled: enabled && actions.status.staged,
                child: const Text('提交暂存的更改并添加尾注')),
            PopupMenuItem(value: 'commitAllSigned', enabled: actions.canCommitAll,
                child: const Text('提交全部更改并添加尾注')),
            if (actions.setting('git.allowNoVerifyCommit') == true) ...[
              const PopupMenuDivider(),
              for (final variant in GitNoVerifyCommit.values)
                PopupMenuItem(value: variant.id,
                    enabled: variant.all ? actions.canCommitAll
                        : enabled && (!variant.stagedOnly || actions.status.staged),
                    child: Text(variant.title)),
            ],
          ],
        ),
    ]);
  }
}

class GitStatusItems extends StatelessWidget {
  const GitStatusItems(
      {super.key,
      required this.actions,
      this.checkout,
      this.onPublish,
      this.onSync,
      this.publishers = const [],
      required this.branchFocus,
      required this.syncFocus});
  final GitActions actions;
  final VoidCallback? checkout;
  final VoidCallback? onPublish;
  final VoidCallback? onSync;
  final List<String> publishers;
  final FocusNode branchFocus;
  final FocusNode syncFocus;

  @override
  Widget build(BuildContext context) {
    final a = actions;
    final t = a.status.tracking;
    final named = !a.detached && a.status.head != null;
    final showSync = a.setting('git.enableStatusBarSync') != false &&
        (t.hasRemotes ? named : publishers.isNotEmpty);
    if (!showSync && syncFocus.hasPrimaryFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && branchFocus.context?.mounted == true) {
          branchFocus.requestFocus();
        }
      });
    }
    final branch = a.branchLabel;
    final publish = t.upstream == null;
    final action = a.canPublish ? onPublish : a.canSync ? onSync : null;
    final counts = named && t.upstream != null && a.diverged
        ? '${t.behind}↓ ${t.ahead}↑'
        : '';
    final sync = !publish ? a.syncHint : t.hasRemotes ? '发布分支'
        : publishers.length == 1 ? '发布到 ${publishers.single}' : '发布到…';
    final hint = a.busy ? a.progress : action == null ? '$sync（暂不可用）' : sync;
    return Row(children: [
      Expanded(
          flex: 3,
          child: _GitItem(
              node: branchFocus,
              id: 'git-status-branch',
              action: a.busy ? null : checkout,
              icon: a.branchIcon,
              text: branch,
              hint:
                  '${a.status.root} · $branch · ${a.busy ? a.progress : checkout == null ? "签出分支或标记（暂不可用）" : "检出分支或标签…"}')),
      if (showSync)
        Flexible(
            flex: 2,
            child: _GitItem(
                node: syncFocus,
                id: 'git-status-sync',
                action: action,
                icon: a.busy
                    ? Icons.hourglass_top
                    : publish
                        ? Icons.cloud_upload_outlined
                        : Icons.sync,
                text: counts,
                hint: '${a.status.root} · $hint')),
    ]);
  }
}

/// Branch opens a chooser. Unavailable commands remain readable.
class _GitItem extends StatelessWidget {
  const _GitItem(
      {this.action, required this.node,
      required this.id,
      required this.icon,
      required this.text,
      required this.hint});
  final VoidCallback? action;
  final FocusNode node;
  final String id;
  final IconData icon;
  final String text;
  final String hint;

  @override
  Widget build(BuildContext context) => Focus(
      focusNode: node,
      skipTraversal: true,
      onKeyEvent: (_,event) {
        if (action != null && event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey==LogicalKeyboardKey.space)) {
          action!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
          onTap: action,
          enabled: action != null,
          label: hint,
          excludeSemantics: true,
          child: Tooltip(
              key: ValueKey(id),
              message: hint,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque, onTap: action,
                child: ListenableBuilder(
                  listenable: node,
                  builder: (context, _) => DecoratedBox(
                      decoration: BoxDecoration(
                          border: Border.all(
                              color: node.hasFocus
                                  ? DefaultTextStyle.of(context).style.color ??
                                      Colors.white
                                  : Colors.transparent)),
                      child: LayoutBuilder(
                          builder: (context, constraints) =>
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                if (constraints.maxWidth >= 18)
                                  Icon(icon, size: 14),
                                if (text.isNotEmpty)
                                  Flexible(
                                      child: Text(' $text',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style:
                                              const TextStyle(fontSize: 12))),
                              ]))))))));
}
