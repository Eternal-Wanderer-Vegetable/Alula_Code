import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'git_changes_list.dart';
import 'git_cli.dart';
import 'git_resource.dart';
import 'git_status_store.dart';

const gitIndexCommands = {
  'git.clean': '放弃更改',
  'git.cleanAll': '放弃所有更改',
  'git.cleanAllUntracked': '删除所有未跟踪的文件',
  'git.cleanAllTracked': '放弃所有已跟踪的更改',
  'git.stage': '暂存更改',
  'git.unstage': '取消暂存更改',
  'git.stageAll': '暂存所有更改',
  'git.stageAllTracked': '暂存所有已跟踪的更改',
  'git.stageAllUntracked': '暂存所有未跟踪的更改',
  'git.stageAllMerge': '暂存所有已解决的冲突',
  'git.unstageAll': '取消暂存所有更改',
};

/// Resolve the selected side before deduplicating. MM has two sides and a
/// staged deletion can share its path with a separate untracked resource.
List<GitFileTarget> gitIndexTargets(String command, GitStatusSnapshot snapshot,
    GitUntrackedMode mode, GitFileSelection? selection) {
  final selected = command == 'git.clean' ||
      command == 'git.stage' ||
      command == 'git.unstage';
  if (selected && (selection == null || selection.root != snapshot.root)) {
    return [];
  }
  final available = selected ? snapshot.entries.toSet() : null;
  final resources = selected
      ? selection!.targets
      : [
          for (final e in snapshot.entries)
            for (final group in e.groups(mode)) (entry: e, group: group),
        ];
  final paths = <String>{};
  final result = <GitFileTarget>[];
  for (final target in resources) {
    final (:entry, :group) = target;
    if (entry.isIgnored ||
        available != null &&
            (!available.contains(entry) ||
                !entry.groups(mode).contains(group))) {
      continue;
    }
    final tracked = group == GitChangeGroup.workingTree && !entry.isUntracked;
    final include = switch (command) {
      'git.stage' => group != GitChangeGroup.staged,
      'git.unstage' || 'git.unstageAll' => group == GitChangeGroup.staged,
      'git.stageAll' =>
        tracked || (mode == GitUntrackedMode.mixed && entry.isUntracked),
      'git.clean' => tracked || entry.isUntracked,
      'git.cleanAll' =>
        tracked || (mode == GitUntrackedMode.mixed && entry.isUntracked),
      'git.cleanAllUntracked' => entry.isUntracked,
      'git.cleanAllTracked' || 'git.stageAllTracked' => tracked,
      'git.stageAllUntracked' => entry.isUntracked,
      'git.stageAllMerge' => group == GitChangeGroup.merge,
      _ => false,
    };
    if (include && paths.add(entry.path)) result.add(target);
  }
  return result;
}

// Only automatically mark a text conflict resolved when both sides
// supplied a file. Deletion choices and ambiguous input need individual review.
Future<bool> gitConflictResolved(String root, GitStatusEntry entry) async {
  if (entry.code != 'UU' && entry.code != 'AA') return false;
  final file = File(p.join(root, entry.path));
  const limit = 4 * 1024 * 1024;
  try {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.length() > limit) {
      return false;
    }
    final data = BytesBuilder(copy: false);
    await for (final chunk in file.openRead(0, limit + 1)) {
      data.add(chunk);
    }
    final bytes = data.takeBytes();
    if (bytes.length > limit || bytes.contains(0)) return false;
    return !RegExp(r'^<{7}\s|^={7}\r?$|^>{7}\s', multiLine: true)
        .hasMatch(utf8.decode(bytes));
  } on FormatException {
    return false;
  } on FileSystemException {
    return false;
  }
}

class _IndexRows {
  _IndexRows(GitStatusSnapshot snapshot, GitUntrackedMode mode) {
    for (final entry in snapshot.entries) {
      for (final group in entry.groups(mode)) {
        rows[(entry.path, group)] = entry;
      }
      paths.add(entry.path);
      for (final parent in _parents(entry.path)) {
        directories.add(parent);
      }
    }
  }
  final rows = <(String, GitChangeGroup), GitStatusEntry>{};
  final paths = <String>{};
  final directories = <String>{};

  Iterable<String> _parents(String path) sync* {
    for (var i = path.indexOf('/'); i >= 0; i = path.indexOf('/', i + 1)) {
      yield path.substring(0, i);
    }
  }

  bool matches(GitFileTarget target) {
    final e = target.entry;
    final live = rows[(e.path, target.group)];
    return live != null &&
        live.x == e.x &&
        live.y == e.y &&
        live.origPath == e.origPath &&
        e.pathsForSide(staged: target.group == GitChangeGroup.staged).every(
            (path) =>
                !directories.contains(path) &&
                !_parents(path).any(paths.contains));
  }
}

typedef GitBatchFailure = ({GitFileTarget target, Object error});

/// One bounded snapshot per read. Keep writes serial so a failed path never
/// causes a retry of a successful sibling or expands to a whole-tree command.
Future<List<GitBatchFailure>> applyGitBatch({
  required GitCli git,
  required List<GitFileTarget> targets,
  required GitStatusSnapshot before,
  required GitStatusSnapshot live,
  required GitUntrackedMode mode,
  required bool Function() current,
}) async {
  if (git.root != live.root ||
      before.root != live.root ||
      before.branch != live.branch ||
      before.head != live.head) {
    throw GitError('仓库或分支已变化，请核对后重新操作。');
  }
  final rows = _IndexRows(live, mode);
  final failures = <GitBatchFailure>[];
  for (final target in targets) {
    if (!current()) break;
    final e = target.entry;
    try {
      if (!rows.matches(target)) throw GitError('文件状态已变化');
      if (target.group == GitChangeGroup.merge &&
          !await gitConflictResolved(git.root, e)) {
        throw GitError('请单独核对冲突内容或删除选择');
      }
      if (target.group == GitChangeGroup.staged) {
        await git.unstage(e.pathsForSide(staged: true));
      } else {
        final type = await FileSystemEntity.type(p.join(git.root, e.path),
            followLinks: false);
        if ((type == FileSystemEntityType.notFound) != (e.y == 'D')) {
          throw GitError('文件已移走或重新出现');
        }
        if (!current()) break;
        await git.stage(e.pathsForSide(staged: false));
      }
    } catch (error) {
      failures.add((target: target, error: error));
    }
  }
  return failures;
}

void verifyGitBatch(List<GitFileTarget> targets, List<GitBatchFailure> failures,
    GitStatusSnapshot after, GitUntrackedMode mode) {
  final failed = failures.map((f) => f.target).toSet();
  final rows = _IndexRows(after, mode);
  for (final target in targets) {
    if (failed.contains(target)) continue;
    if (rows.rows.containsKey((target.entry.path, target.group))) {
      failures.add((target: target, error: GitError('刷新后仍有更改，请重新核对')));
    }
  }
}
