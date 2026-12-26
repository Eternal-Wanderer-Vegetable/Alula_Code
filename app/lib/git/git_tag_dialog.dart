import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../workbench/quick_input.dart';
import 'git_cli.dart';

typedef GitTagDraft = ({String name, String message});

class GitTagDialog extends StatefulWidget {
  const GitTagDialog({super.key, required this.catalog, required this.tip});
  final GitReferenceCatalog catalog;
  final String tip;

  @override
  State<GitTagDialog> createState() => _GitTagDialogState();
}

class _GitTagDialogState extends State<GitTagDialog> {
  final _name = TextEditingController(), _message = TextEditingController();
  bool _submitted = false;

  @override
  void dispose() {
    _name.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = normalizeGitTag(_name.text);
    final problem = gitTagNameError(name, widget.catalog);
    final message = _message.text;
    final tooLong = utf8.encode(message).length > 8192;
    void accept() {
      if (_name.value.composing.isValid || _message.value.composing.isValid) {
        return;
      }
      if (problem != null || tooLong) {
        setState(() => _submitted = true);
        return;
      }
      Navigator.pop<GitTagDraft>(context, (name: name, message: message));
    }

    return AlertDialog(
      scrollable: true,
      title: const Text('创建标签'),
      content: SizedBox(
          width: 490,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText('目标提交 · ${widget.tip}'),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('git-tag-name'),
                  autofocus: true,
                  controller: _name,
                  maxLength: 4096,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: '标签名称',
                    errorText: _submitted || name.isNotEmpty ? problem : null,
                    helperText: name != _name.text ? '将创建标签“$name”' : null,
                    counterText: '',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('git-tag-message'),
                  controller: _message,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 8192,
                  decoration: InputDecoration(
                    labelText: '说明（可选）',
                    helperText: message.isEmpty ? '留空创建轻量标签' : '将创建附注标签',
                    errorText: tooLong ? '说明最多为 8192 个 UTF-8 字节。' : null,
                    counterText: '',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
            key: const ValueKey('git-tag-create'),
            onPressed: accept,
            child: const Text('创建标签')),
      ],
    );
  }
}

Future<GitRefChoice?> pickGitTagToDelete(
    BuildContext context, GitReferenceCatalog catalog,
    {required int shortLength, required bool details}) async {
  GitRefChoice? selected;
  final tags = catalog.group(GitRefKind.tags, alphabetical: true);
  await QuickInput.show(context,
      hint: '选择要删除的标签',
      emptyMessage: '此仓库没有标签',
      items: [
        for (final item in tags)
          QuickItem(
              label: item.name,
              description: item.short(shortLength),
              detail: details ? item.summary?.subject : null,
              onRun: () async {
                selected = item;
              }),
      ]);
  return selected;
}

Future<bool> confirmGitTagDeletion(
        BuildContext context, GitRefChoice item) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('删除本地标签？'),
        content: Text('将从此仓库永久删除标签“${item.name}”。\n目标提交 · ${item.ref.tip}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              key: const ValueKey('git-tag-delete-accept'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除标签')),
        ],
      ),
    ) ??
    false;
