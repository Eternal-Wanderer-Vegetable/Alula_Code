import 'package:flutter/material.dart';
import 'package:markdown/markdown.dart' as md;

import '../bridge/alula_core.dart';
import '../theme/workbench_typography.dart';
import 'editor_suggest.dart';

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
                  ..._documentationBlocks(context, documentation)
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

List<Widget> _documentationBlocks(BuildContext context, String markdown) {
  final doc = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  final blocks = doc.parseLines(markdown.split(RegExp(r'\r?\n')));
  return [
    for (final block in blocks)
      Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: _documentationBlock(context, block),
      ),
  ];
}

Widget _documentationBlock(BuildContext context, md.Node node) {
  final theme = Theme.of(context);
  if (node is md.Element) {
    switch (node.tag) {
      case 'pre':
        final code = node.textContent;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(3),
          ),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                code.endsWith('\n') ? code.substring(0, code.length - 1) : code,
                key: const ValueKey('suggest-documentation-code'),
                style: WorkbenchFonts.monospaceText(),
              ),
            ),
          ),
        );
      case 'ul':
      case 'ol':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, child)
                in (node.children ?? const <md.Node>[]).indexed)
              Text.rich(TextSpan(children: [
                TextSpan(text: node.tag == 'ol' ? '${index + 1}. ' : '• '),
                _documentationInline(context, child),
              ])),
          ],
        );
      case 'hr':
        return const Divider(height: 6);
    }
  }
  return Text.rich(_documentationInline(context, node));
}

InlineSpan _documentationInline(BuildContext context, md.Node node) {
  if (node is! md.Element) return TextSpan(text: node.textContent);
  final colorScheme = Theme.of(context).colorScheme;
  final style = switch (node.tag) {
    'h1' ||
    'h2' ||
    'h3' ||
    'h4' ||
    'h5' ||
    'h6' ||
    'strong' =>
      const TextStyle(fontWeight: FontWeight.bold),
    'em' || 'blockquote' => const TextStyle(fontStyle: FontStyle.italic),
    'del' => const TextStyle(decoration: TextDecoration.lineThrough),
    'code' => WorkbenchFonts.monospaceText().copyWith(
        backgroundColor: colorScheme.surfaceContainerHighest,
      ),
    'a' => TextStyle(color: colorScheme.primary),
    _ => null,
  };
  if (node.tag == 'br') return const TextSpan(text: '\n');
  if (node.tag == 'img') return TextSpan(text: node.attributes['alt']);
  final children = node.children;
  return TextSpan(
    style: style,
    text: children == null ? node.textContent : null,
    children:
        children?.map((child) => _documentationInline(context, child)).toList(),
  );
}
