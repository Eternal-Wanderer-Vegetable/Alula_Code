import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'git_cli.dart';

Future<GitWorktree?> pickGitWorktreeRemoval(
  BuildContext context, {
  required List<GitWorktree> rows,
  required int shortLength,
  required Map<String, String> subjects,
  required bool Function(String) inUse,
}) {
  return showDialog<GitWorktree>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('git-delete-picker'),
      title: const Text('选择要移除的工作树'),
      content: SizedBox(
        width: 560,
        height: (rows.length * 80.0).clamp(80.0, 410.0),
        child: ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            final hash = row.head;
            final reason = index == 0
                ? '主工作树'
                : row.locked
                    ? '已锁定'
                    : row.prunable || hash == null
                        ? '路径已失效'
                        : inUse(row.path)
                            ? '当前窗口正在使用'
                            : null;
            final label = [
              p.basename(row.path),
              if (reason != null) reason,
              row.branch ?? '分离的 HEAD',
              if (hash != null)
                hash.substring(0, shortLength.clamp(1, hash.length)),
              if (subjects[hash] case final subject?) subject,
            ].join(' · ');
            return ListTile(
              key: Key('git-delete-${row.path}'),
              title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Tooltip(
                  message: row.path,
                  child: Text(row.path,
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
              enabled: reason == null,
              onTap: reason != null ? null : () => Navigator.pop(context, row),
            );
          },
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
      ],
    ),
  );
}

Future<bool?> confirmGitWorktreeRemoval(
    BuildContext context, GitWorktreeRemoval plan) {
  final row = plan.row;
  final changes = plan.changes;
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      key: const Key('git-delete-confirm'),
      title: Text(plan.dirty ? '强制移除有本地更改的工作树？' : '移除此工作树？'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(row.path),
              const SizedBox(height: 10),
              Text(row.branch == null
                  ? '分离的 HEAD  ${row.head}。请确保需要保留的提交已关联分支。'
                  : '将保留分支 ${row.branch}。'),
              if (plan.dirty) ...[
                const Divider(height: 24),
                Text('以下 ${changes.length} 项本地更改或未跟踪文件将永久丢失。请先提交或储藏要保留的内容。'),
                for (final change in changes.take(5))
                  Text(change, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (changes.length > 5) Text('另有 ${changes.length - 5} 项'),
              ],
              const SizedBox(height: 14),
              const Text('将删除整个工作树目录及其登记。请先关闭其他窗口中使用此目录的文件。此操作无法撤销。'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('git-delete-cancel'),
          autofocus: true,
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('git-delete-accept'),
          style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError),
          onPressed: () => Navigator.pop(context, true),
          child: Text(plan.dirty ? '强制移除并丢弃更改' : '移除工作树'),
        ),
      ],
    ),
  );
}
