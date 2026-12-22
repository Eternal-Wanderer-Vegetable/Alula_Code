import 'package:material_ui/material_ui.dart';

enum GitEmptyCommit { explicit, noChanges }

enum GitEmptyChoice { proceed, remember }

class GitEmptyCommitDialog extends StatelessWidget {
  const GitEmptyCommitDialog(
      {super.key, required this.mode, required this.staged});

  final GitEmptyCommit mode;
  final bool staged;

  @override
  Widget build(BuildContext context) {
    final direct = mode == GitEmptyCommit.explicit;
    Widget action(String id, String label, [GitEmptyChoice? value]) =>
        TextButton(
          key: ValueKey('git-empty-$id'),
          onPressed: () => Navigator.pop(context, value),
          child: Text(label),
        );
    return AlertDialog(
      title: Text(direct ? '确定要创建空提交吗？' : '没有可提交的更改。'),
      content:
          Text(staged ? '本次提交会包含已暂存的更改，未暂存的文件保持不变。' : '提交不会添加工作区文件，仍需填写提交说明。'),
      actions: [
        action('cancel', '取消'),
        if (direct) action('remember', '是，以后不再提示', GitEmptyChoice.remember),
        action('proceed', direct ? '是' : '创建空提交', GitEmptyChoice.proceed),
      ],
    );
  }
}

class GitEmptyMessageDialog extends StatefulWidget {
  const GitEmptyMessageDialog({super.key});

  @override
  State<GitEmptyMessageDialog> createState() => _GitEmptyMessageDialogState();
}

class _GitEmptyMessageDialogState extends State<GitEmptyMessageDialog> {
  String _message = '';

  void _accept(String value) {
    if (value.trim().isNotEmpty) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('请填写提交说明'),
        content: TextField(
          key: const ValueKey('git-empty-message'),
          autofocus: true,
          onChanged: (value) => setState(() => _message = value),
          onSubmitted: _accept,
        ),
        actions: [
          TextButton(
            key: const ValueKey('git-empty-message-cancel'),
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey('git-empty-message-accept'),
            onPressed: _message.trim().isEmpty ? null : () => _accept(_message),
            child: const Text('提交'),
          ),
        ],
      );
}
