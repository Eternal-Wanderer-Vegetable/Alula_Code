import 'package:material_ui/material_ui.dart';

/// A per-open-repository override. Loading the complete status must not edit
/// the user's settings or change the status limit for another provider.
class GitLimitSession {
  bool warned = false;
  bool expanded = false;
  bool loading = false;
  int? notification;

  static int configured(Object? value) {
    if (value is! num || !value.isFinite || value < 0) return 10000;
    if (value == 0) return 0;
    return value.clamp(1, 0x7fffffff).toInt();
  }
}

class GitStatusLimitBar extends StatelessWidget {
  const GitStatusLimitBar({
    super.key,
    required this.limit,
    required this.limited,
    required this.onToggle,
  });

  final int limit;
  final bool limited;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final label = limited ? '仅显示前 $limit 条更改' : '已临时取消显示上限';
    final detail = limited
        ? '其他更改未显示，文件变化不会自动刷新。可查看差异和逐项暂存，批量操作和提交前请加载全部。'
        : '已临时取消当前仓库的条数限制。可以恢复 git.statusLimit 配置的上限。';
    return Tooltip(
      message: detail,
      child: Container(
        key: const ValueKey('git-status-limit'),
        padding: const EdgeInsets.only(left: 8, right: 4),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Row(children: [
          Icon(limited ? Icons.warning_amber_rounded : Icons.info_outline,
              size: 15),
          const SizedBox(width: 5),
          Expanded(
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11))),
          TextButton(
            key: const ValueKey('git-status-toggle-limit'),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 28),
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            onPressed: onToggle,
            child: Text(limited ? '加载全部' : '恢复上限',
                style: const TextStyle(fontSize: 11)),
          ),
        ]),
      ),
    );
  }
}
