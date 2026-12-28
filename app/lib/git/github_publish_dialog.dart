import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'git_cli.dart';
import 'github_auth.dart';
import 'github_publish.dart';

class GitHubPublishDialog extends StatefulWidget {
  const GitHubPublishDialog(
      {super.key,
      required this.source,
      required this.api,
      required this.settings,
      required this.current,
      this.onPublished});
  final GitHubPublishSource source;
  final GitHubPublishApi api;
  final GitHubGitSettings settings;
  final bool Function() current;
  final VoidCallback? onPublished;

  @override
  State<GitHubPublishDialog> createState() => _GitHubPublishDialogState();
}

class _GitHubPublishDialogState extends State<GitHubPublishDialog> {
  late final _name =
      TextEditingController(text: p.basename(widget.source.git.root));
  late final _selected = widget.source.children.toSet();
  bool _private = true;
  GitHubPublication? _operation;
  String? _error, _progress;
  Uri? _link;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_progress != null || _link != null) return;
    setState(() {
      _error = null;
      _progress = '准备发布';
    });
    try {
      final op = _operation ??= GitHubPublication(
          widget.source, widget.api, widget.settings,
          name: githubPublishName(_name.text),
          private: _private,
          selected: _selected);
      final result = await op.run(
          current: () => mounted && widget.current(),
          progress: (s) {
            if (mounted) setState(() => _progress = s);
          });
      if (mounted) {
        widget.onPublished?.call();
        setState(() => _link = result);
      }
    } catch (error) {
      if (!mounted) return;
      final message = switch (error) {
        GitError e => e.message,
        GitHubAuthFailure e =>
          e == GitHubAuthFailure.unavailable ? '网络或服务错误，无法核实远端状态。' : e.message,
        GitHubCreationRejected() => 'GitHub 拒绝了名称或创建请求，请核对是否已重名。',
        _ => '无法完成发布，请核对文件、Git 设置和仓库状态。',
      };
      setState(() {
        _error = message;
        if (_operation?.attempted != true) _operation = null;
      });
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final enabled = _progress == null && _operation == null;
    final name = githubPublishName(_name.text);
    final op = _operation;
    final ready = name.isNotEmpty &&
        name.length <= 100 &&
        !const ['.', '..'].contains(name) &&
        !name.endsWith('.git') &&
        (!source.fresh || _selected.isNotEmpty);
    final link = _link;
    return PopScope(
        canPop: _progress == null,
        child: AlertDialog(
          title: Text(link == null ? '发布到 GitHub' : '已发布到 GitHub'),
          content: SizedBox(
              width: 530,
              child: SingleChildScrollView(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(source.git.root),
                  const SizedBox(height: 10),
                  if (link != null) ...[
                    SelectableText(link.toString()),
                    Text('已核实${op!.visibility}仓库、远端提交与 origin 上游。'),
                  ] else ...[
                    TextField(
                        key: const ValueKey('github-publish-name'),
                        controller: _name,
                        enabled: enabled,
                        autofocus: true,
                        maxLength: 100,
                        decoration: const InputDecoration(labelText: '仓库名称'),
                        onChanged: (_) => setState(() {
                              _error = null;
                            })),
                    Text(
                        '${widget.api.owner}/$name · ${widget.settings.ssh ? 'SSH' : 'HTTPS'}'),
                    SwitchListTile(
                        key: const ValueKey('github-publish-private'),
                        value: _private,
                        contentPadding: EdgeInsets.zero,
                        title: Text(_private ? '私有仓库' : '公开仓库'),
                        subtitle:
                            Text(_private ? '仅授权用户可见' : '所有人都能读取推送的内容和历史。'),
                        onChanged: enabled
                            ? (v) => setState(() => _private = v)
                            : null),
                    if (source.chooseFiles) ...[
                      const Text('选择首个提交的文件和文件夹。未选项会写入新的 .gitignore。'),
                      SizedBox(
                          height: 190,
                          child: ListView.builder(
                              primary: false,
                              itemCount: source.children.length,
                              itemBuilder: (_, i) {
                                final item = source.children[i];
                                return CheckboxListTile(
                                    key:
                                        ValueKey(('github-publish-file', item)),
                                    dense: true,
                                    title: Text(item),
                                    value: _selected.contains(item),
                                    onChanged: enabled
                                        ? (v) => setState(() {
                                              if (v == true) {
                                                _selected.add(item);
                                              } else {
                                                _selected.remove(item);
                                              }
                                            })
                                        : null);
                              })),
                    ] else if (source.fresh)
                      const Text('沿用已有 .gitignore，提交所有未忽略的磁盘文件。')
                    else
                      Text(
                          '仅推送分支 ${source.branch} 及其历史，当前提交 ${source.head!.substring(0, 8)}。未提交的更改不会上传。'),
                    const SizedBox(height: 8),
                    const Text('请先检查敏感内容。创建后将配置 origin 并推送，Git 可能另行提示认证。'),
                    if (_progress case final progress?) ...[
                      const LinearProgressIndicator(),
                      Text(progress),
                    ],
                    if (_error case final error?) ...[
                      Text(error,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                      if (op != null) SelectableText(op.residue),
                    ],
                  ],
                ],
              ))),
          actions: [
            TextButton(
                onPressed:
                    _progress == null ? () => Navigator.pop(context) : null,
                child: Text(op == null ? '取消' : '关闭')),
            if (link != null)
              FilledButton(
                  onPressed: () => Navigator.pop(context, link),
                  child: const Text('在 GitHub 上打开'))
            else if (op == null || op.canRetry)
              FilledButton(
                  key: const ValueKey('github-publish-confirm'),
                  onPressed: _progress == null && ready ? _run : null,
                  child: Text(op != null
                      ? '核对并重试'
                      : _private
                          ? '创建私有仓库并推送'
                          : '创建公开仓库并推送')),
          ],
        ));
  }
}
