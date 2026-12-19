import 'package:material_ui/material_ui.dart';

import '../bridge/alula_core.dart';
import '../theme/workbench_typography.dart';
import 'editor_suggest.dart';
import 'workbench_markdown.dart';

CompletionDetails suggestionDetails(
  SuggestCandidate candidate,
  CompletionDetails? resolved,
) {
  final documentation = candidate.metadata['documentation'];
  final original = switch (documentation) {
    final String text => (text: text, markdown: false),
    {'kind': final String kind, 'value': final String text} => (
        text: text,
        markdown: kind == 'markdown'
      ),
    _ => (text: null, markdown: false),
  };
  final resolvedDocs = resolved?.documentation;
  return CompletionDetails(
    detail: resolved?.detail ?? candidate.detail,
    documentation: resolvedDocs ?? original.text,
    markdown: resolvedDocs == null ? original.markdown : resolved!.markdown,
  );
}

class SuggestDocumentationPane extends StatelessWidget {
  const SuggestDocumentationPane({
    super.key,
    required this.item,
    required this.details,
    required this.loading,
    required this.onClose,
  });

  final SuggestCandidate item;
  final CompletionDetails details;
  final bool loading;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final documentation = details.documentation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 28,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    decoration:
                        item.deprecated ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              ExcludeFocus(
                child: IconButton(
                  key: const ValueKey('suggest-documentation-close'),
                  tooltip: '关闭补全文档',
                  padding: EdgeInsets.zero,
                  iconSize: 16,
                  onPressed: onClose,
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            key: ObjectKey(item),
            padding: const EdgeInsets.fromLTRB(2, 2, 10, 5),
            children: [
              if (item.deprecated)
                Text('已弃用', style: theme.textTheme.labelSmall),
              if (details.detail case final detail? when detail.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(detail, style: WorkbenchFonts.monospaceText()),
                ),
              if (documentation != null && documentation.isNotEmpty)
                if (details.markdown)
                  ...workbenchMarkdownBlocks(context, documentation)
                else
                  Text(documentation),
              if (loading)
                const Text('正在读取补全文档…')
              else if ((documentation == null || documentation.isEmpty) &&
                  (details.detail == null || details.detail!.isEmpty))
                const Text('暂无补全文档'),
            ],
          ),
        ),
      ],
    );
  }
}
