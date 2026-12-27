import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'git_cli.dart';

/// Shared by the SCM title and the context menu of a specific repository.
class GitRemoteCommands extends StatelessWidget {
  const GitRemoteCommands({super.key, required this.repository});

  final String repository;

  static const entries = [
    ('git.addRemote', '添加远端…'),
    ('git.removeRemote', '移除远端…'),
  ];

  @override
  Widget build(BuildContext context) => SimpleDialog(
        title: Text('远端 · $repository',
            maxLines: 2, overflow: TextOverflow.ellipsis),
        children: [
          for (final (command, title) in entries)
            SimpleDialogOption(
              key: ValueKey(command),
              onPressed: () => Navigator.pop(context, command),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(command == 'git.addRemote' ? Icons.add : Icons.remove,
                    size: 18),
                const SizedBox(width: 12),
                Text(title),
              ]),
            ),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
        ],
      );
}

/// A separate route per input keeps the URL out of the name field's edit
/// history. The second step starts empty, even for the first remote.
class GitRemoteInput extends StatefulWidget {
  const GitRemoteInput({super.key, required this.repository, this.catalog});
  final String repository;
  final GitRemoteCatalog? catalog;

  @override
  State<GitRemoteInput> createState() => _GitRemoteInputState();
}

class _GitRemoteInputState extends State<GitRemoteInput> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  String? get _problem {
    final raw = _input.text;
    final catalog = widget.catalog;
    return catalog == null
        ? validateRemoteUrl(raw)
        : validateRemoteName(raw, catalog);
  }

  void _submit() {
    if (_input.value.composing.isValid && !_input.value.composing.isCollapsed ||
        _input.text.trim().isEmpty ||
        _problem != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    Navigator.pop(context, _input.text);
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.catalog == null;
    final raw = _input.text;
    final error = raw.isEmpty ? null : _problem;
    final suggested = !url && error == null ? sanitizeRemoteName(raw) : '';
    return AlertDialog(
      scrollable: true,
      title: Text('添加远端 · ${widget.repository}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
          width: 490,
          child: TextField(
            key: ValueKey(url ? 'git-remote-url' : 'git-remote-name'),
            autofocus: true,
            controller: _input,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            decoration: InputDecoration(
              labelText: url ? '仓库 URL 或本地绝对路径' : '远端名称',
              errorText: error,
              errorMaxLines: 3,
              helperMaxLines: 3,
              helperText: url
                  ? '请勿在地址中包含密码或令牌。添加后会获取远端引用。'
                  : suggested.isNotEmpty && suggested != raw
                      ? '将使用名称“$suggested”'
                      : '请输入远端名称',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          key: ValueKey(url ? 'git-remote-next' : 'git-remote-add'),
          onPressed: raw.trim().isEmpty || error != null ? null : _submit,
          child: Text(url ? '从 URL 添加远端' : '添加远端'),
        ),
      ],
    );
  }
}

/// As in git.removeRemote, choosing one item confirms the removal.
class GitRemotePicker extends StatefulWidget {
  const GitRemotePicker(
      {super.key, required this.repository, required this.catalog});
  final String repository;
  final GitRemoteCatalog catalog;
  @override
  State<GitRemotePicker> createState() => _GitRemotePickerState();
}

class _GitRemotePickerState extends State<GitRemotePicker> {
  final _scroll = ScrollController();
  int _selected = 0;
  String _search = '';
  static const _extent = 72.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(int delta, int count) {
    if (count == 0) return;
    setState(() => _selected = (_selected + delta) % count);
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = _extent * _selected;
    final bottom = top + _extent - position.viewportDimension;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > position.pixels) {
      _scroll.jumpTo(bottom.clamp(0, position.maxScrollExtent));
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = widget.catalog.entries
        .where((remote) =>
            remote.name.toLowerCase().contains(_search) ||
            remote.fetchUrl.toLowerCase().contains(_search))
        .toList();
    void choose(GitRemote remote) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, remote);
      }
    }

    return AlertDialog(
      title: Text('选择要移除的远端 · ${widget.repository}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('选中后将移除该远端及其跟踪引用。'),
              Focus(
                onKeyEvent: (_, event) {
                  if (event is KeyUpEvent) return KeyEventResult.ignored;
                  final key = event.logicalKey;
                  if (key != LogicalKeyboardKey.arrowDown &&
                      key != LogicalKeyboardKey.arrowUp) {
                    return KeyEventResult.ignored;
                  }
                  _move(key == LogicalKeyboardKey.arrowDown ? 1 : -1,
                      matches.length);
                  return KeyEventResult.handled;
                },
                child: TextField(
                  key: const ValueKey('git-remote-search'),
                  autofocus: true,
                  decoration: const InputDecoration(
                      hintText: '筛选名称或地址', prefixIcon: Icon(Icons.search)),
                  onChanged: (value) {
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    setState(() {
                      _search = value.trim().toLowerCase();
                      _selected = 0;
                    });
                  },
                  onSubmitted: (_) {
                    if (matches.isNotEmpty) choose(matches[_selected]);
                  },
                ),
              ),
              const SizedBox(height: 8),
              if (matches.isEmpty)
                const Text('没有匹配的远端')
              else
                Flexible(
                    child: SizedBox(
                        height: _extent * matches.length.clamp(1, 5),
                        child: ListView.builder(
                          controller: _scroll,
                          itemCount: matches.length,
                          itemExtent: _extent,
                          itemBuilder: (context, i) {
                            final item = matches[i];
                            return ListTile(
                              key: ValueKey('git-remote-${item.name}'),
                              selected: _selected == i,
                              selectedTileColor: Theme.of(context)
                                  .colorScheme
                                  .secondaryContainer,
                              leading: const Icon(Icons.cloud_outlined),
                              title: Text(item.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(item.fetchUrl,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              onTap: () => choose(item),
                            );
                          },
                        ))),
            ],
          )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消'))
      ],
    );
  }
}
