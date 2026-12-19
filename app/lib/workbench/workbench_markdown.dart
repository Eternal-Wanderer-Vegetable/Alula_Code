import 'package:material_ui/material_ui.dart';
import 'package:markdown/markdown.dart' as md;

import '../theme/workbench_typography.dart';

List<Widget> workbenchMarkdownBlocks(
  BuildContext context,
  String markdown, {
  bool wrapCode = false,
  VoidCallback? Function(String)? openLink,
}) {
  final doc = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  return [
    for (final node in doc.parseLines(markdown.split(RegExp(r'\r?\n'))))
      Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: _block(context, node, wrapCode, openLink),
      ),
  ];
}

Widget workbenchCodeBlock(
  BuildContext context,
  String code, {
  Key? key,
  required bool wrap,
}) {
  final text = Text(
    code.endsWith('\n') ? code.substring(0, code.length - 1) : code,
    key: key,
    style: WorkbenchFonts.monospaceText(),
    softWrap: wrap,
  );
  return DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(3),
    ),
    child: Padding(
      padding: const EdgeInsets.all(5),
      child: wrap
          ? text
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: text,
            ),
    ),
  );
}

Widget _block(
  BuildContext context,
  md.Node node,
  bool wrapCode,
  VoidCallback? Function(String)? openLink,
) {
  if (node is md.Element) {
    switch (node.tag) {
      case 'pre':
        return workbenchCodeBlock(
          context,
          node.textContent,
          key: ValueKey(wrapCode
              ? 'hover-documentation-code'
              : 'suggest-documentation-code'),
          wrap: wrapCode,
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
                _inline(context, child, openLink),
              ])),
          ],
        );
      case 'hr':
        return const Divider(height: 6);
    }
  }
  return Text.rich(_inline(context, node, openLink));
}

InlineSpan _inline(
  BuildContext context,
  md.Node node,
  VoidCallback? Function(String)? openLink,
) {
  if (node is! md.Element) return TextSpan(text: node.textContent);
  final colorScheme = Theme.of(context).colorScheme;
  final href = node.attributes['href'];
  final activate =
      node.tag == 'a' && href != null ? openLink?.call(href) : null;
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
    'a' when openLink == null || activate != null =>
      TextStyle(color: colorScheme.primary),
    _ => null,
  };
  if (node.tag == 'br') return const TextSpan(text: '\n');
  if (node.tag == 'img') return TextSpan(text: node.attributes['alt']);
  final children = node.children;
  final span = TextSpan(
    style: style,
    text: children == null ? node.textContent : null,
    children: children
        ?.map((child) =>
            _inline(context, child, node.tag == 'a' ? null : openLink))
        .toList(),
  );
  if (activate == null) return span;
  return WidgetSpan(
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
    child: Semantics(
      link: true,
      child: InkWell(
        key: ValueKey('hover-link-$href'),
        onTap: activate,
        child: Text.rich(span),
      ),
    ),
  );
}
