import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'git_output.dart';

/// A compact SCM indicator; the Output tab lists all concurrent operations.
class GitProgress extends StatelessWidget {
  const GitProgress(
      {super.key, required this.output, this.compact = false, this.root});
  final GitOutput output;
  final bool compact;
  final String? root;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: output,
        builder: (context, _) {
          final active = output.running
              .where(
                  (op) => root == null || output.rootFor(op.repository) == root)
              .toList();
          if (active.isEmpty) return const SizedBox.shrink();
          return Column(mainAxisSize: MainAxisSize.min, children: [
            for (final op in compact ? active.take(1) : active)
              SizedBox(
                  height: 32,
                  child: Row(children: [
                    const SizedBox(width: 8),
                    const Icon(Icons.hourglass_top, size: 14),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(
                            '${op.command == 'sync' ? '正在同步更改' : '正在执行 git ${op.command}'}'
                            ' · ${op.repository}${compact && active.length > 1 ? " (+${active.length - 1})" : ""}',
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis)),
                    if (op.cancellable)
                      IconButton(
                        tooltip: op.command == 'fetch' ? '取消获取' : '取消 Git 查询',
                        icon: const Icon(Icons.close, size: 15),
                        visualDensity: VisualDensity.compact,
                        onPressed: op.cancel,
                      ),
                  ])),
          ]);
        },
      );
}

class GitOutputPanel extends StatelessWidget {
  const GitOutputPanel(
      {super.key,
      required this.output,
      required this.focus,
      required this.onExport,
      required this.onRefresh});
  final GitOutput output;
  final FocusNode focus;
  final Future<void> Function() onExport;
  final Future<void> Function(String repository) onRefresh;

  @override
  Widget build(BuildContext context) => Focus(
      focusNode: focus,
      key: const ValueKey('git-output-focus'),
      child: ListenableBuilder(
          listenable: output,
          builder: (context, _) {
            final rows = output.rows;
            return Column(children: [
              SizedBox(
                  height: 32,
                  child: Row(children: [
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            'Git  ·  ${rows.length}/${GitOutput.capacity}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600))),
                    IconButton(
                        key: const ValueKey('git-output-export'),
                        tooltip: '导出 Git 诊断 (JSON)',
                        onPressed: rows.isEmpty ? null : onExport,
                        icon: const Icon(Icons.save_alt, size: 16),
                        visualDensity: VisualDensity.compact),
                    IconButton(
                        key: const ValueKey('git-output-clear'),
                        tooltip: '清除 Git 输出',
                        onPressed: rows.isEmpty ? null : output.clear,
                        icon: const Icon(Icons.clear_all, size: 17),
                        visualDensity: VisualDensity.compact),
                  ])),
              const Divider(height: 1),
              if (output.running.isNotEmpty)
                Flexible(
                    flex: 1,
                    fit: FlexFit.loose,
                    child: SingleChildScrollView(
                        primary: false, child: GitProgress(output: output))),
              Expanded(
                  flex: 3,
                  child: rows.isEmpty
                      ? const Center(child: Text('暂无 Git 输出'))
                      : SelectionArea(
                          child: ListView.builder(
                              key: const ValueKey('git-output-history'),
                              reverse: true,
                              primary: false,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              itemCount: rows.length,
                              itemBuilder: (context, i) {
                                final row = rows[rows.length - 1 - i];
                                final retry = row.state == '失败' &&
                                    output.rootFor(row.repository) != null;
                                return Padding(
                                    key: ValueKey(
                                        'git-output-row-${row.sequence}'),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 2),
                                    child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                              child: Text(row.text,
                                                  style: WorkbenchFonts
                                                          .monospaceText(
                                                              fontSize: 12,
                                                              color: row.state ==
                                                                      '失败'
                                                                  ? Theme.of(
                                                                          context)
                                                                      .colorScheme
                                                                      .error
                                                                  : null)
                                                      .copyWith(height: 1.5))),
                                          if (retry)
                                            IconButton(
                                                tooltip:
                                                    '刷新 ${row.repository} 的状态',
                                                key: ValueKey(
                                                    'git-output-retry-${row.sequence}'),
                                                onPressed: () =>
                                                    onRefresh(row.repository),
                                                icon: const Icon(Icons.refresh,
                                                    size: 15),
                                                visualDensity:
                                                    VisualDensity.compact),
                                        ]));
                              }))),
            ]);
          }));
}
