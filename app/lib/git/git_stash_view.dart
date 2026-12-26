import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../workbench/quick_input.dart';
import 'git_cli.dart';

String _details(GitStashEntry entry, DateTime now) {
  final age = now.difference(entry.date);
  final time = age.inDays > 0
      ? '${age.inDays} 天前'
      : age.inHours > 0
          ? '${age.inHours} 小时前'
          : age.inMinutes > 0
              ? '${age.inMinutes} 分钟前'
              : '刚刚';
  return [time, if (entry.branch.isNotEmpty) entry.branch].join(' • ');
}

const _empty = '此仓库没有储藏。';

Future<GitStashEntry?> pickGitStash(
    BuildContext context, List<GitStashEntry> entries,
    {String hint = '选择要查看的储藏'}) async {
  GitStashEntry? selected;
  final now = DateTime.now();
  await QuickInput.show(context,
      hint: entries.length < GitStashEntry.limit
          ? hint
          : '$hint（最近 ${GitStashEntry.limit} 条）',
      emptyMessage: entries.isEmpty ? _empty : '没有匹配的储藏。',
      items: [
        for (final entry in entries)
          QuickItem(
              label: entry.label,
              description: _details(entry, now),
              detail: entry.id.substring(0, 12),
              onRun: () async {
                selected = entry;
              }),
      ]);
  return selected;
}

Future<bool> confirmGitStashDrop(
    BuildContext context, GitStashDeletion plan) async {
  final target = plan.entry;
  return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  key: const ValueKey('git-stash-drop-dialog'),
                  title: Text(target == null ? '清空此仓库的全部储藏？' : '删除这条储藏？'),
                  content: SizedBox(
                      width: 520,
                      child: SingleChildScrollView(
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(plan.root,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 12),
                            Text('共 ${plan.count} 条储藏'),
                            if (target != null) ...[
                              Text(target.label,
                                  maxLines: 4, overflow: TextOverflow.ellipsis),
                              Text(target.id),
                            ],
                            const SizedBox(height: 16),
                            Text(target == null
                                ? '全部储藏都将被删除，Git 清理后可能无法恢复。'
                                : '这条储藏将被删除，Git 清理后可能无法恢复。'),
                          ]))),
                  actions: [
                    TextButton(
                        key: const ValueKey('git-stash-drop-cancel'),
                        autofocus: true,
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('取消')),
                    FilledButton(
                        key: const ValueKey('git-stash-drop-confirm'),
                        style: FilledButton.styleFrom(
                            backgroundColor:
                                Theme.of(context).colorScheme.error,
                            foregroundColor:
                                Theme.of(context).colorScheme.onError),
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(target == null ? '清空全部储藏' : '删除储藏')),
                  ])) ??
      false;
}

class GitStashBrowser extends StatefulWidget {
  const GitStashBrowser(
      {super.key,
      required this.entries,
      required this.refresh,
      required this.drop,
      required this.restore,
      required this.copy});
  final List<GitStashEntry> entries;
  final Future<List<GitStashEntry>> Function() refresh;
  final Future<void> Function(GitStashEntry, bool branch) copy;
  final Future<void> Function(GitStashEntry, bool pop) restore;
  final Future<void> Function(GitStashEntry) drop;

  @override
  State<GitStashBrowser> createState() => _GitStashBrowserState();
}

class _GitStashBrowserState extends State<GitStashBrowser> {
  late List<GitStashEntry> _entries = widget.entries;
  bool _loading = false;
  String? _error;

  Future<void> _refresh(
      {GitStashEntry? item, bool pop = false, bool drop = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (item != null) {
        if (drop) {
          await widget.drop(item);
        } else {
          await widget.restore(item, pop);
        }
      }
      if (!mounted) return;
      final next = await widget.refresh();
      if (mounted) setState(() => _entries = next);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is GitError ? error.message : '无法刷新储藏。');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return AlertDialog(
      key: const ValueKey('git-stash-browser'),
      title: Row(children: [
        Expanded(
            child: Text(_entries.length < GitStashEntry.limit
                ? '储藏'
                : '最近 ${GitStashEntry.limit} 条储藏')),
        IconButton(
            key: const ValueKey('git-stash-refresh'),
            tooltip: '刷新储藏',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh)),
      ]),
      content: SizedBox(
          width: 600,
          height: 360,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null || _entries.isEmpty
                  ? Center(child: Text(_error ?? _empty))
                  : ListView.builder(
                      itemCount: _entries.length,
                      itemBuilder: (context, index) {
                        final entry = _entries[index];
                        return ListTile(
                          key: ValueKey('git-stash-row-$index'),
                          leading: const Icon(Icons.archive_outlined),
                          title: Text(entry.label,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Tooltip(
                              message: '${entry.date} · ${entry.id}',
                              child: Text(
                                  '${_details(entry, now)} · ${entry.id.substring(0, 12)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)),
                          onTap: () => Navigator.pop(context, entry),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            for (final pop in [false, true])
                              IconButton(
                                  key: ValueKey(
                                      'git-stash-${pop ? "pop" : "apply"}-$index'),
                                  tooltip: pop ? '弹出储藏' : '应用储藏（Alt 弹出）',
                                  icon: Icon(
                                      pop
                                          ? Icons.outbox_outlined
                                          : Icons.restore,
                                      size: 18),
                                  onPressed: () => _refresh(
                                      item: entry,
                                      pop: pop ||
                                          HardwareKeyboard
                                              .instance.isAltPressed)),
                            IconButton(
                                key: ValueKey('git-stash-copy-name-$index'),
                                tooltip: '复制储藏名称',
                                icon: const Icon(Icons.copy, size: 18),
                                onPressed: () => widget.copy(entry, false)),
                            IconButton(
                                key: ValueKey('git-stash-copy-branch-$index'),
                                tooltip: '复制分支名称',
                                icon: const Icon(Icons.call_split, size: 18),
                                onPressed: entry.branch.isEmpty
                                    ? null
                                    : () => widget.copy(entry, true)),
                            IconButton(
                                key: ValueKey('git-stash-drop-$index'),
                                tooltip: '删除储藏…',
                                icon:
                                    const Icon(Icons.delete_outline, size: 18),
                                onPressed: () =>
                                    _refresh(item: entry, drop: true)),
                          ]),
                        );
                      })),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('关闭'))
      ],
    );
  }
}
