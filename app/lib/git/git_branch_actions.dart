import 'package:glob/glob.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../workbench/quick_input.dart';
import 'git_cli.dart';

/// Local branch rules annotate refs. branchProtectionPrompt controls commits
/// and does not turn a branch deletion into a different Git operation.
class GitBranchProtection {
  GitBranchProtection(Object? value) {
    final patterns = value is List
        ? value.whereType<String>()
        : <String>[
            if (value is String) value,
          ];
    for (final pattern
        in patterns.map((s) => s.trim()).where((s) => s.isNotEmpty)) {
      try {
        _rules.add(Glob(pattern, context: _context, caseSensitive: true));
      } on FormatException {
        // One malformed pattern should not hide the remaining rules.
      }
    }
  }

  static final _context = p.Context(style: p.Style.posix);
  final _rules = <Glob>[];
  bool matches(String name) => _rules.any((rule) => rule.matches(name));
}

Future<GitRefChoice?> pickGitBranchToDelete(BuildContext context,
    GitReferenceCatalog catalog, GitBranchProtection protection,
    {required bool alphabetical,
    required int shortLength,
    required bool details}) async {
  final upstream =
      catalog.rows.where(catalog.isCurrent).firstOrNull?.ref.upstream;
  GitRefChoice? selected;
  final items = <QuickItem>[
    for (final item
        in catalog.group(GitRefKind.local, alphabetical: alphabetical))
      if (!catalog.isCurrent(item) &&
          item.name != 'origin/HEAD' &&
          upstream != 'refs/remotes/${item.name}')
        QuickItem(
          label: item.name,
          description: [
            if (protection.matches(item.name)) '受保护',
            item.short(shortLength),
          ].join(' · '),
          detail: details ? item.summary?.subject : null,
          onRun: () async {
            selected = item;
          },
        ),
  ];
  await QuickInput.show(context,
      items: items, emptyMessage: '没有可删除的本地分支', hint: '选择要删除的本地分支');
  return selected;
}

Future<bool> confirmGitBranchDeletion(BuildContext context, GitRefChoice item,
    {required bool protected, required bool unmerged}) async {
  final step = unmerged ? 'unmerged' : 'delete';
  final target = '“${item.name}”';
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          key: ValueKey('git-branch-$step-confirm'),
          scrollable: true,
          title: Text(unmerged ? '删除未完全合并的分支？' : '永久删除本地分支？'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (protected) const Text('此分支受保护。'),
                Text(unmerged
                    ? '分支$target尚未完全合并。强制删除可能丢失仅存在于该分支的提交。'
                    : '确定要删除分支$target吗？此操作无法撤销。'),
                const SizedBox(height: 12),
                SelectableText(item.ref.tip),
              ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消')),
            FilledButton(
                key: ValueKey('git-branch-$step-accept'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(unmerged ? '强制删除分支' : '删除分支')),
          ],
        ),
      ) ??
      false;
}
