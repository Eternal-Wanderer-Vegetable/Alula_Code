import 'package:material_ui/material_ui.dart';

import 'git_cli.dart';
import 'git_output.dart';

Future<bool?> confirmStashSave(
        BuildContext context, GitStashMode mode, Iterable<String> paths) =>
    showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('git-stash-save-dialog'),
        scrollable: true,
        title: const Text('储藏前保存更改？'),
        content: Text([
          '以下文件有未保存的更改。直接储藏会保留编辑器中的修改。',
          if (mode == GitStashMode.staged) '保存不会重新暂存文件，仅储藏当前暂存的内容。',
          '',
          ...paths.map(gitDisplayName),
        ].join('\n')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          TextButton(
              key: const ValueKey('git-stash-keep'),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('直接储藏')),
          FilledButton(
              key: const ValueKey('git-stash-save'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('全部保存并储藏')),
        ],
      ),
    );

class GitStashDialog extends StatefulWidget {
  const GitStashDialog({super.key, required this.mode, required this.initial});
  final GitStashMode mode;
  final String initial;

  @override
  State<GitStashDialog> createState() => _GitStashDialogState();
}

class _GitStashDialogState extends State<GitStashDialog> {
  late final _message = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final problem = gitStashMessageError(_message.text);
    void accept() {
      if (_message.value.composing.isValid ||
          gitStashMessageError(_message.text) != null) {
        return;
      }
      Navigator.pop(context, _message.text);
    }

    return AlertDialog(
      scrollable: true,
      title: Text(widget.mode.label),
      content: SizedBox(
          width: 470,
          child: TextField(
            key: const ValueKey('git-stash-message'),
            autofocus: true,
            controller: _message,
            maxLength: 8192,
            decoration: InputDecoration(
              labelText: '储藏消息（可选）',
              helperText: '留空时由 Git 生成消息',
              errorText: problem,
              counterText: '',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => accept(),
          )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
            key: const ValueKey('git-stash-create'),
            onPressed: problem == null ? accept : null,
            child: const Text('储藏')),
      ],
    );
  }
}
