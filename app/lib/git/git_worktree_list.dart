import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'git_cli.dart';

enum GitWorktreeAction {
  open('openWorktree', '在当前窗口打开工作树'),
  newWindow('openWorktreeInNewWindow', '在新窗口打开工作树'),
  remove('deleteWorktree', '移除此工作树…'),
  path('worktreeCopyPath', '复制路径'),
  branch('worktreeCopyBranchName', '复制分支名称'),
  hash('worktreeCopyCommitHash', '复制提交哈希');

  const GitWorktreeAction(this.id, this.title);
  final String id, title;
}

typedef GitWorktreeChoice = ({String path, GitWorktreeAction action});

class GitWorktreeList extends StatelessWidget {
  const GitWorktreeList({super.key, required this.rows, required this.root});
  final List<GitWorktree> rows;
  final String root;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('git-worktree-list'),
      title: Text('工作树 · ${p.basename(root)}'),
      content: SizedBox(
        width: 580,
        height: (rows.length * 76.0).clamp(76.0, 410.0),
        child: ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final row = rows[i];
            final path = row.path;
            final head = row.head;
            final hash =
                head == null || RegExp(r'^0+$').hasMatch(head) ? null : head;
            final available = !row.prunable && head != null;
            void choose(GitWorktreeAction action) {
              Navigator.of(context)
                  .pop<GitWorktreeChoice>((path: path, action: action));
            }

            return ListTile(
              key: Key('git-worktree-$path'),
              selected: p.equals(path, root),
              onTap: available ? () => choose(GitWorktreeAction.open) : null,
              title: Tooltip(
                  message: path,
                  child: Text('${p.basename(path)}${i == 0 ? "（主工作树）" : ""}',
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
              subtitle: Text(
                  [
                    row.branch ?? (head == null ? '裸仓库' : '分离的 HEAD'),
                    if (hash != null) hash.substring(0, 8),
                    if (row.locked) '已锁定',
                    if (row.prunable) '路径已失效',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  key: Key('git-worktree-new-$path'),
                  tooltip: GitWorktreeAction.newWindow.title,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  onPressed: available
                      ? () => choose(GitWorktreeAction.newWindow)
                      : null,
                ),
                if (i != 0)
                  IconButton(
                    key: Key('git-worktree-remove-$path'),
                    tooltip: row.locked
                        ? '已锁定的工作树无法移除'
                        : GitWorktreeAction.remove.title,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: available && !row.locked
                        ? () => choose(GitWorktreeAction.remove)
                        : null,
                  ),
                PopupMenuButton<GitWorktreeAction>(
                  key: Key('git-worktree-copy-$path'),
                  tooltip: '复制工作树信息',
                  icon: const Icon(Icons.content_copy, size: 18),
                  onSelected: choose,
                  itemBuilder: (_) => [
                    for (final action in const [
                      GitWorktreeAction.path,
                      GitWorktreeAction.branch,
                      GitWorktreeAction.hash,
                    ])
                      PopupMenuItem(
                          value: action,
                          enabled: action == GitWorktreeAction.path ||
                              available &&
                                  (action == GitWorktreeAction.branch
                                      ? row.branch != null
                                      : hash != null),
                          child: Text(action.title)),
                  ],
                ),
              ]),
            );
          },
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}
