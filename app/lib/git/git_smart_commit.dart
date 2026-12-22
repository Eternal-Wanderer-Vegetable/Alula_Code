import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'git_cli.dart';
import 'git_index_batch.dart';
import 'git_output.dart';
import 'git_resource.dart';
import 'git_status_store.dart';

enum GitSmartChoice { once, always, never }

typedef GitCommitPolicy = ({
  bool smart,
  bool suggest,
  bool tracked,
  GitUntrackedMode mode,
});

GitCommitPolicy gitCommitPolicy(Object? Function(String) setting) {
  final mode = GitUntrackedMode.fromSetting(setting('git.untrackedChanges'));
  return (
    smart: setting('git.enableSmartCommit') == true,
    suggest: setting('git.suggestSmartCommit') != false,
    tracked: mode != GitUntrackedMode.mixed ||
        setting('git.smartCommitChanges') == 'tracked',
    mode: mode,
  );
}

bool canStageForCommit(GitStatusSnapshot status, GitCommitPolicy policy) =>
    status.unstaged || !policy.tracked && status.untracked;

List<String> commitPaths(GitStatusSnapshot status, GitCommitPolicy policy) {
  final targets = gitIndexTargets(
      policy.tracked ? 'git.stageAllTracked' : 'git.stageAll',
      status,
      policy.mode,
      null);
  return {
    for (final target in targets) ...target.entry.pathsForSide(staged: false),
  }.toList();
}

class GitSmartCommitDialog extends StatelessWidget {
  const GitSmartCommitDialog(
      {super.key, required this.paths, required this.tracked});
  final List<String> paths;
  final bool tracked;

  @override
  Widget build(BuildContext context) {
    Widget choice(GitSmartChoice value, String label) => TextButton(
        key: ValueKey('git-smart-${value.name}'),
        onPressed: () => Navigator.pop(context, value),
        child: Text(label));
    return AlertDialog(
      title: const Text('没有暂存的更改'),
      content: SingleChildScrollView(
          child: Text([
        '是否暂存并提交${tracked ? "已跟踪的" : "全部"}更改（${paths.length} 个路径）？',
        ...paths.take(10).map(gitDisplayName),
        if (paths.length > 10) '…',
        '“始终”和“从不”会更新用户设置。',
      ].join('\n'))),
      actions: [
        TextButton(
            key: const ValueKey('git-smart-cancel'),
            onPressed: () => Navigator.pop(context),
            child: const Text('取消')),
        choice(GitSmartChoice.never, '从不'),
        choice(GitSmartChoice.always, '始终'),
        choice(GitSmartChoice.once, '是'),
      ],
    );
  }
}

Future<bool> belongsToCommitRoot(String root, String relative) async {
  var parent = p.dirname(p.normalize(p.join(root, relative)));
  while (p.isWithin(root, parent)) {
    if (await FileSystemEntity.type(p.join(parent, '.git'),
            followLinks: false) !=
        FileSystemEntityType.notFound) {
      return false;
    }
    parent = p.dirname(parent);
  }
  return p.equals(root, parent);
}

// Capture metadata only for the lifetime of a confirmation. Do not read
// through a symlink or follow a directory pathspec into a second repository.
Future<Map<String, Object>> _versions(String root, List<String> paths) async {
  final result = <String, Object>{};
  for (final path in paths) {
    final file = p.join(root, path);
    final type = await FileSystemEntity.type(file, followLinks: false);
    if (type == FileSystemEntityType.link) {
      result[path] = await Link(file).target();
    } else if (type == FileSystemEntityType.notFound) {
      result[path] = type;
    } else if (type == FileSystemEntityType.file) {
      final stat = await FileStat.stat(file);
      result[path] = (stat.size, stat.modified, stat.changed, stat.mode);
    } else {
      throw GitError('无法自动暂存目录或嵌套仓库，请逐项核对。');
    }
  }
  return result;
}

/// Resolve the scope again after any modal choice. Use a single literal add
/// so the command never expands to paths that did not participate in it.
Future<bool> stageForCommit({
  required GitCli git,
  required GitStatusSnapshot before,
  required GitCommitPolicy policy,
  required bool explicitAll,
  required Future<GitStatusSnapshot?> Function() refresh,
  required Future<GitSmartChoice?> Function(List<String>) confirm,
  required Future<void> Function(bool) remember,
  required bool Function() current,
  required GitCommitPolicy Function() settings,
  Future<bool> Function()? approve,
}) async {
  final ask = !explicitAll && !policy.smart;
  if (ask && (!policy.suggest || before.staged)) return false;
  final changed = GitError('提交范围或文件已变化，请核对后重新提交。');
  if (before.root != git.root || before.conflicts || !current()) throw changed;
  final paths = commitPaths(before, policy);
  if (paths.isEmpty) {
    if (!before.staged) throw GitError('当前范围内没有可提交的更改。');
    return approve == null || await approve();
  }
  final index = await git.commitState();
  if (before.head != index.head || before.branch != index.branch) throw changed;
  var expected = policy;
  if (ask) {
    final versions = await _versions(git.root, paths);
    if (!current()) return false;
    final choice = await confirm(paths);
    if (!current() || choice == null) return false;
    if (settings() != policy) throw changed;
    if (choice == GitSmartChoice.never) {
      await remember(false);
      return false;
    }
    if (!mapEquals(versions, await _versions(git.root, paths))) throw changed;
    if (!current()) return false;
    if (choice == GitSmartChoice.always) {
      await remember(true);
      if (!current()) return false;
      expected = settings();
      if (expected.mode != policy.mode || expected.tracked != policy.tracked) {
        throw changed;
      }
    }
  }
  if (!current()) return false;
  // A cancelled verification prompt must not stage the candidate paths.
  if (approve != null) {
    final versions = await _versions(git.root, paths);
    if (!current() || !await approve() || !current()) return false;
    if (!mapEquals(versions, await _versions(git.root, paths))) throw changed;
  }
  // Git can still report a tracked file below a newly nested repository.
  final parents = <String>{};
  for (final path in paths) {
    if (!current()) return false;
    if (parents.add(p.dirname(path)) &&
        !await belongsToCommitRoot(git.root, path)) {
      throw GitError('提交路径属于其他仓库，请单独核对。');
    }
  }
  final live = await refresh();
  if (!current() || live == null) return false;
  Set<(String, String, String, String?)> entries(GitStatusSnapshot snapshot) =>
      {
        for (final e in snapshot.entries)
          if (e.hasStagedChanges || !e.isUntracked || !policy.tracked)
            (e.path, e.x, e.y, e.origPath),
      };
  bool matches() => current() && settings() == expected;
  if (live.root != git.root ||
      live.head != before.head ||
      live.branch != before.branch ||
      live.conflicts ||
      !setEquals(entries(before), entries(live)) ||
      await git.commitState() != index ||
      !matches()) {
    throw changed;
  }
  await git.stage(paths, current: matches);
  if (!matches()) return false;
  final allowed = {
    ...paths,
    for (final e in before.entries)
      if (e.hasStagedChanges) ...e.pathsForSide(staged: true),
  };
  final after = await refresh();
  if (!matches() ||
      after == null ||
      after.root != git.root ||
      after.head != before.head ||
      after.branch != before.branch ||
      !after.staged ||
      after.conflicts ||
      after.entries
          .any((e) => e.hasStagedChanges && !allowed.contains(e.path)) ||
      commitPaths(after, policy).isNotEmpty) {
    throw GitError('暂存后状态已变化，已停止提交，请核对暂存内容。');
  }
  return true;
}
