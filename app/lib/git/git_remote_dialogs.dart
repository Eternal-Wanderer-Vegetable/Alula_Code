import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'git_cli.dart';

/// Shared by the SCM title and the context menu of a specific repository.
class GitRemoteCommands extends StatelessWidget {
  const GitRemoteCommands(
      {super.key,
      required this.repository,
      this.pullPush = false,
      this.allowForcePush = false});
  final bool pullPush, allowForcePush;
  static const syncEntries = [
    ('git.sync', '同步'),
    ('git.syncRebase', '同步（变基）'),
  ];
  static const pullEntries = [
    ('git.pull', '拉取'),
    ('git.pullRebase', '拉取（变基）'),
    ('git.pullFrom', '从…拉取'),
  ];
  static const pushEntries = [
    ('git.push', '推送'),
    ('git.pushTo', '推送到…'),
  ];
  static const forceEntries = [
    ('git.pushForce', '强制推送'),
    ('git.pushToForce', '强制推送到…'),
  ];
  static const fetchEntries = [
    ('git.fetch', '获取'),
    ('git.fetchPrune', '获取并清理失效引用'),
    ('git.fetchAll', '从所有远端获取'),
  ];

  final String repository;

  static const entries = [
    ('git.addRemote', '添加远端…'),
    ('git.removeRemote', '移除远端…'),
  ];

  @override
  Widget build(BuildContext context) => SimpleDialog(
        title: Text('${pullPush ? '拉取、推送' : '远端'} · $repository',
            maxLines: 2, overflow: TextOverflow.ellipsis),
        children: [
          for (final (command, title) in pullPush
              ? [
                  ...syncEntries,
                  ...pullEntries,
                  for (var i = 0; i < pushEntries.length; i++) ...[
                    pushEntries[i],
                    if (allowForcePush) forceEntries[i],
                  ],
                  ...fetchEntries
                ]
              : entries)
            SimpleDialogOption(
              key: ValueKey(command),
              onPressed: () => Navigator.pop(context, command),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                    command.startsWith('git.sync')
                        ? Icons.sync
                        : command.startsWith('git.push')
                            ? Icons.cloud_upload_outlined
                            : pullPush
                                ? Icons.cloud_download_outlined
                                : command == 'git.addRemote'
                                    ? Icons.add
                                    : Icons.remove,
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

/// Resolve only a local ref recorded by Git. A missing or malformed argument
/// must never expand a request for one ref into a fetch of the entire remote.
typedef GitFetchPlan = ({List<GitRemote> targets, String? branch});

Future<GitFetchPlan?> selectGitFetch(BuildContext context, String command,
    GitCli git, String repository, GitRemoteCatalog catalog,
    {required bool Function() current, String? ref}) async {
  final all = catalog.entries;
  if (all.isEmpty) {
    if (command == 'git.fetchRef' && ref == null) return null;
    throw GitError('此仓库没有远端。');
  }
  if (command == 'git.fetchAll' ||
      all.length == 1 && command != 'git.fetchRef') {
    return (targets: all, branch: null);
  }
  final upstream = ref == null
      ? (await git.readStatus(hideUntracked: true, statusLimit: 1))
          .tracking
          .upstream
      : null;
  if (!current() || !context.mounted) return null;
  final prefix = GitRefKind.remote.prefix;
  final id = ref ?? (upstream == null ? null : '$prefix$upstream');
  final matches = all.where((r) => id?.startsWith('$prefix${r.name}/') == true);
  final preferred = matches.length == 1 ? matches.first : null;
  if (command == 'git.fetchRef') {
    if (id == null) return null;
    if (preferred == null) throw GitError('找不到对应的远程分支。');
    final history = GitGraphHistory()..open(git);
    try {
      final known = await history.references();
      if (!known.any((r) => r.id == id && r.target.isEmpty)) {
        throw GitError('未找到指定的远程分支，请先获取远端引用。');
      }
      return (
        targets: [preferred],
        branch: id.substring(prefix.length + preferred.name.length + 1)
      );
    } finally {
      history.close();
    }
  }
  if (command == 'git.fetchPrune') {
    final remote = defaultFetchRemote(catalog, upstream);
    if (remote == null) throw GitError('无法确定默认远端，请先设置上游分支。');
    return (targets: [remote], branch: null);
  }
  final selection = await showDialog<List<GitRemote>>(
    context: context,
    builder: (_) => GitRemotePicker(
        repository: repository,
        catalog: catalog,
        fetch: true,
        preferred: preferred),
  );
  return selection == null ? null : (targets: selection, branch: null);
}

/// Removal always requires a single choice. Fetch can also target all remotes.
class GitRemotePicker extends StatefulWidget {
  const GitRemotePicker(
      {super.key,
      required this.repository,
      required this.catalog,
      this.fetch = false,
      this.pull = false,
      this.push = false,
      this.publish = false,
      this.deleteTag = false,
      this.preferred});
  final bool fetch, pull, push, publish, deleteTag;
  final GitRemote? preferred;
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
    final order = [
      if (widget.preferred != null) widget.preferred!,
      for (final r in widget.catalog.entries)
        if (r != widget.preferred &&
            (!widget.pull || widget.catalog.supportsPull(r)) &&
            (!widget.push || widget.catalog.supportsPush(r)))
          r,
    ];
    final matches = order
        .where((remote) =>
            remote.name.toLowerCase().contains(_search) ||
            (widget.push ? remote.pushUrl : remote.fetchUrl)
                .toLowerCase()
                .contains(_search))
        .toList();
    final includeAll = widget.fetch && '从所有远端获取'.contains(_search);
    final count = matches.length + (includeAll ? 1 : 0);
    void choose(int index) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(
            context,
            index == matches.length
                ? widget.catalog.entries
                : <GitRemote>[matches[index]]);
      }
    }

    return AlertDialog(
      title: Text(
          '${widget.deleteTag ? '选择要从中删除标签的远端' : widget.publish ? '发布分支' : widget.push ? '选择要推送到的远端' : widget.pull ? '选择要拉取的远端' : widget.fetch ? '选择要获取的远端' : '选择要移除的远端'} · ${widget.repository}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis),
      content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!widget.push && !widget.pull && !widget.fetch)
                const Text('选中后将移除该远端及其跟踪引用。'),
              Focus(
                onKeyEvent: (_, event) {
                  if (event is KeyUpEvent) return KeyEventResult.ignored;
                  final key = event.logicalKey;
                  if (key != LogicalKeyboardKey.arrowDown &&
                      key != LogicalKeyboardKey.arrowUp) {
                    return KeyEventResult.ignored;
                  }
                  _move(key == LogicalKeyboardKey.arrowDown ? 1 : -1, count);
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
                    if (_selected < count) choose(_selected);
                  },
                ),
              ),
              const SizedBox(height: 8),
              if (count == 0)
                const Text('没有匹配的远端')
              else
                Flexible(
                    child: SizedBox(
                        height: _extent * count.clamp(1, 5),
                        child: ListView.builder(
                          controller: _scroll,
                          itemCount: count,
                          itemExtent: _extent,
                          itemBuilder: (context, i) {
                            if (i == matches.length) {
                              return Column(children: [
                                const Divider(height: 8),
                                ListTile(
                                  key: const ValueKey('git-fetch-all'),
                                  selected: _selected == i,
                                  selectedTileColor: Theme.of(context)
                                      .colorScheme
                                      .secondaryContainer,
                                  leading:
                                      const Icon(Icons.cloud_download_outlined),
                                  title: const Text('从所有远端获取'),
                                  onTap: () => choose(i),
                                )
                              ]);
                            }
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
                              subtitle: Text(
                                  widget.push ? item.pushUrl : item.fetchUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              onTap: () => choose(i),
                            );
                          },
                        ))),
            ],
          )),
      actions: [
        if (widget.push && !widget.deleteTag)
          TextButton(
              key: const ValueKey('git-push-add-remote'),
              onPressed: () => Navigator.pop(context, <GitRemote>[]),
              child: const Text('添加新远端…')),
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消'))
      ],
    );
  }
}
