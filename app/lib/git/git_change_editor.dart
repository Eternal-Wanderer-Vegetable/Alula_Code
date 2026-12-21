import 'package:material_ui/material_ui.dart';

import 'git_change_preview.dart';
import 'git_cli.dart';
import 'git_diff_navigation.dart';
import 'git_diff_patch_view.dart';

/// Only the frontmost resource owns patch navigation. Git blobs are never
/// opened by their on-disk names, even when a new file occupies that name.
class GitChangeEditor extends StatelessWidget {
  const GitChangeEditor({
    super.key,
    required this.deck,
    required this.preview,
    required this.navigation,
    required this.onAvailability,
    required this.onSelect,
    required this.onClose,
    required this.openWorkingFile,
    this.onHunk,
    this.openIndex,
  });

  final GitChangeDeck deck;
  final GitChangePreview preview;
  final GitDiffPatchNavigationController navigation;
  final ValueChanged<bool> onAvailability;
  final ValueChanged<GitChangePreview> onSelect;
  final VoidCallback onClose;
  final VoidCallback openWorkingFile;
  final VoidCallback? openIndex;
  final ValueChanged<int>? onHunk;

  @override
  Widget build(BuildContext context) {
    final left = preview.left;
    final right = preview.right;
    Widget side(GitChangeSide input, String key) {
      final readonly = input.readOnly || key == 'left' || preview.binary;
      return TextButton.icon(
        key: ValueKey('git-change-$key'),
        style: TextButton.styleFrom(
            minimumSize: const Size(0, 26),
            padding: const EdgeInsets.symmetric(horizontal: 5)),
        icon:
            Icon(readonly ? Icons.lock_outline : Icons.edit_outlined, size: 13),
        label: Text(input.label, style: const TextStyle(fontSize: 11)),
        onPressed: key == 'right' && openIndex != null
            ? openIndex
            : readonly
                ? () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text('${preview.title} · ${input.label}（只读）'),
                        content: SizedBox(
                            width: 740,
                            height: 480,
                            child: SingleChildScrollView(
                                child: SelectableText(preview.binary
                                    ? GitCli.binaryDiff
                                    : input.text!))),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('关闭'))
                        ],
                      ),
                    )
                : openWorkingFile,
      );
    }

    Widget resource(GitChangeSide input, String key) => Tooltip(
          message: input.uri.toString(),
          child: side(input, key),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (deck.items.length > 1)
          PopupMenuButton<GitChangePreview>(
            tooltip: '已打开的 Git 资源',
            key: const ValueKey('git-change-history'),
            iconSize: 16,
            onSelected: onSelect,
            itemBuilder: (_) => [
              for (final item in deck.items)
                PopupMenuItem(value: item, child: Text(item.title))
            ],
          ),
        Expanded(
            child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(preview.title,
                    style: const TextStyle(fontSize: 11),
                    overflow: TextOverflow.ellipsis))),
        Flexible(
            child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  if (left != null) ...[
                    resource(left, 'left'),
                    const Icon(Icons.arrow_forward, size: 12),
                  ],
                  resource(right, 'right'),
                ]))),
        IconButton(
            tooltip: '关闭当前 Git 资源',
            onPressed: onClose,
            icon: const Icon(Icons.close, size: 14),
            visualDensity: VisualDensity.compact),
      ]),
      const Divider(height: 1),
      Expanded(
          child: preview.binary
              ? const Center(
                  child:
                      Text(GitCli.binaryDiff, key: ValueKey('git-diff-binary')))
              : left == null
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(8),
                      child: SelectableText(right.text!,
                          key: const ValueKey('git-change-single')))
                  : preview.patch!.isEmpty
                      ? const Center(child: Text('没有文本差异'))
                      : GitDiffPatchView(
                          patch: preview.patch!,
                          onHunk: onHunk,
                          unstage: preview.source.staged,
                          navigationController: navigation,
                          onNavigationAvailabilityChanged: onAvailability)),
    ]);
  }
}
