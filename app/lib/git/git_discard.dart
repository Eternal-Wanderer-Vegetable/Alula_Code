import 'package:material_ui/material_ui.dart';

import '../bridge/alula_core.dart';
import 'git_changes_list.dart';
import 'git_cli.dart';
import 'git_index_batch.dart';
import 'git_status_store.dart';

/// Only working-tree rows are admitted. Each check is short lived and scoped
/// to a single prompt. Never turn a failed discard into a staging retry.
Future<List<GitBatchFailure>?> discardGitFiles({
  required GitCli git,
  required List<GitFileTarget> targets,
  required GitStatusSnapshot before,
  required GitStatusSnapshot live,
  required bool Function() current,
  required bool Function(String) dirty,
  required Future<bool> Function(Widget) confirm,
}) async {
  if (git.root != live.root ||
      before.root != live.root ||
      before.branch != live.branch ||
      before.head != live.head) {
    throw GitError('仓库或分支已变化，请核对后重新操作。');
  }
  final rows = {
    for (final e in live.entries)
      if (e.hasUnstagedChanges) e.path: e
  };
  final receipts = <GitFileTarget, String>{};
  final failures = <GitBatchFailure>[];
  for (final target in targets) {
    if (!current()) return null;
    final e = target.entry;
    final check = rows[e.path];
    try {
      if (check == null ||
          check.x != e.x ||
          check.y != e.y ||
          check.origPath != e.origPath ||
          !const {'M', 'D', 'T'}.contains(e.y)) {
        throw GitError('无法确认工作区更改，请刷新后单独核对。');
      }
      receipts[target] = await git.inspectDiscard(e.path, deleted: e.y == 'D');
    } catch (error) {
      failures.add((target: target, error: error));
    }
  }
  if (!current()) return null;
  if (receipts.isEmpty) return failures;
  final files = receipts.keys.toList();
  final unsaved = {
    for (final t in files)
      if (dirty(t.entry.path)) t.entry.path
  };
  if (!await confirm(GitDiscardDialog(
      files: files, unsaved: unsaved, skipped: failures.length))) {
    return null;
  }
  for (final t in files) {
    if (!current()) return null;
    try {
      await git.discardTracked(t.entry.path, receipts[t]!, current);
    } on GitRunFailure catch (e) {
      failures.add((
        target: t,
        error: GitError(e.status == 'writeChanged'
            ? '磁盘或索引已变化，或目标为只读。请重新核对。'
            : '无法替换文件，请检查占用、权限及磁盘状态。')
      ));
    } catch (error) {
      failures.add((target: t, error: error));
    }
  }
  return failures;
}

class GitDiscardDialog extends StatelessWidget {
  const GitDiscardDialog(
      {super.key,
      required this.files,
      required this.unsaved,
      required this.skipped});
  final List<GitFileTarget> files;
  final Set<String> unsaved;
  final int skipped;

  @override
  Widget build(BuildContext context) {
    final count = files.length;
    final restore = files.every((t) => t.entry.y == 'D');
    final subject =
        count == 1 ? '“${files.single.entry.path}”' : '全部 $count 个文件';
    final message = restore ? '确定要还原$subject吗？' : '确定要放弃$subject的更改吗？';
    final action = restore ? '还原' : '放弃';
    return AlertDialog(
        key: const ValueKey('git-discard-dialog'),
        title: Text(message),
        content: SizedBox(
            width: 480,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(restore
                      ? '将从暂存区恢复已删除的文件。'
                      : '此操作无法撤销。磁盘上的工作区更改将被暂存区内容替换。'),
                  const Text('保留已暂存的更改和编辑器中未保存的内容。'),
                  if (skipped > 0) Text('另有 $skipped 项无法确认，将跳过并列出原因。'),
                  const SizedBox(height: 8),
                  Flexible(
                      child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: count,
                          itemBuilder: (_, i) {
                            final e = files[i].entry;
                            return Text(
                                '${e.y == "D" ? "还原" : "放弃"}  ${e.path}${unsaved.contains(e.path) ? "（有未保存的编辑）" : ""}');
                          })),
                ])),
        actions: [
          TextButton(
              key: const ValueKey('git-discard-cancel'),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              key: const ValueKey('git-discard-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(count == 1 ? '$action文件' : '$action全部 $count 个文件'))
        ]);
  }
}
