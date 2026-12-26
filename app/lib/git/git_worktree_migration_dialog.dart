import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'git_cli.dart';

Future<String?> pickGitMigrationSource(BuildContext context,
    {required String target,
    required List<GitWorktree> rows,
    required List<String> open}) {
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('git-migrate-source'),
      title: Text('选择要迁入 ${p.basename(target)} 的来源工作树'),
      content: SizedBox(
        width: 560,
        height: (rows.length * 80.0).clamp(80.0, 400.0),
        child: ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            final enabled = !row.prunable && open.contains(row.path);
            final hint = row.prunable ? '路径已失效' : '请先打开此仓库或开启工作树探测';
            return ListTile(
              key: Key('git-migrate-${row.path}'),
              enabled: enabled,
              title: Text(
                  '${p.basename(row.path)} · ${row.branch ?? "分离的 HEAD"}',
                  overflow: TextOverflow.ellipsis),
              subtitle: Text(enabled ? row.path : hint,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: enabled ? () => Navigator.pop(context, row.path) : null,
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

Future<bool?> confirmGitWorktreeMigration(
    BuildContext context, GitWorktreeMigration plan) {
  final rows = plan.entries;
  final staged = rows.where((e) => e.hasStagedChanges).length;
  final untracked = rows.where((e) => e.isUntracked).length;
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      key: const Key('git-migrate-confirm'),
      title: const Text('将本地修改迁入当前仓库？'),
      content: SizedBox(
          width: 550,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('来源  ${plan.sourceName}\n${plan.source.root}'),
                const SizedBox(height: 12),
                Text('目标  ${plan.targetName}\n${plan.target.root}'),
                const Divider(height: 26),
                Text('共 ${rows.length} 项，含 $staged 项暂存更改、$untracked 项未跟踪文件。'),
                for (final entry in rows.take(5))
                  Text('${entry.code}  ${entry.path}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                if (rows.length > 5) Text('另有 ${rows.length - 5} 项'),
                const SizedBox(height: 14),
                const Text(
                    '迁移会清除来源的本地修改。目标默认只接收工作区内容，部分暂存的中间版本会丢失。忽略文件留在原处。此操作无法撤销。'),
              ],
            ),
          )),
      actions: [
        TextButton(
            key: const Key('git-migrate-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消')),
        FilledButton(
            key: const Key('git-migrate-proceed'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('继续迁移')),
      ],
    ),
  );
}
