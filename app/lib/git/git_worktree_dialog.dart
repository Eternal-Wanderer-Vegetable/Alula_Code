import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'git_cli.dart';

class GitWorktreeDialog extends StatefulWidget {
  const GitWorktreeDialog(
      {super.key,
      required this.initialParent,
      required this.name,
      required this.source,
      required this.existing,
      required this.pickParent});

  final String initialParent, name, source;
  final List<GitWorktree> existing;
  final Future<String?> Function(String) pickParent;

  @override
  State<GitWorktreeDialog> createState() => _GitWorktreeDialogState();
}

class _GitWorktreeDialogState extends State<GitWorktreeDialog> {
  final _path = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _suggest(widget.initialParent);
  }

  void _suggest(String parent) {
    final original = p.join(parent, widget.name);
    var path = original;
    final registered =
        widget.existing.map((row) => p.canonicalize(row.path)).toSet();
    for (var counter = 1;
        registered.contains(p.canonicalize(path));
        counter++) {
      path = '$original-$counter';
    }
    _path.value = TextEditingValue(
        text: path,
        selection: TextSelection(
            baseOffset: path.length - p.basename(path).length,
            extentOffset: path.length));
  }

  Future<void> _browse() async {
    final result = await widget.pickParent(p.dirname(_path.text));
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      _error = null;
      _suggest(result);
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    final path = _path.text;
    try {
      await validateGitWorktreeDestination(path, widget.existing);
      if (mounted) Navigator.pop(context, p.normalize(path));
    } on GitError catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _busy = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('创建工作树'),
          content: SizedBox(
              width: 580,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.source,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 18),
                    TextField(
                        key: const ValueKey('git-worktree-path'),
                        controller: _path,
                        autofocus: true,
                        enabled: !_busy,
                        onSubmitted: (_) => _submit(),
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        decoration: InputDecoration(
                            labelText: '工作树路径',
                            errorText: _error,
                            errorMaxLines: 3,
                            helperText: '选择空目录或输入新目录的完整路径',
                            suffixIcon: IconButton(
                                tooltip: '选择父目录…',
                                onPressed: _busy ? null : _browse,
                                icon: const Icon(Icons.folder_open))))
                  ])),
          actions: [
            TextButton(
                key: const ValueKey('git-worktree-cancel'),
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            FilledButton(
                key: const ValueKey('git-worktree-create'),
                onPressed: _busy ? null : _submit,
                child: const Text('创建工作树')),
          ]);
}
