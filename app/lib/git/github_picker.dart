import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'git_cli.dart';
import 'github_auth.dart';
import 'github_repositories.dart';

class GitHubRepositoryPicker extends StatefulWidget {
  const GitHubRepositoryPicker(
      {super.key,
      required this.provider,
      required this.login,
      required this.settings,
      required this.current});
  final GitHubAccountProvider provider;
  final String login;
  final GitHubGitSettings settings;
  final bool Function() current;

  @override
  State<GitHubRepositoryPicker> createState() => _GitHubRepositoryPickerState();
}

class _GitHubRepositoryPickerState extends State<GitHubRepositoryPicker> {
  GitHubRepositorySearch? _search;
  Timer? _timer;
  String _query = '';
  int _revision = 0;
  int _running = 0;
  bool _waiting = false;
  bool _busy = true;
  bool _checking = false;
  bool _done = false;
  String? _message;
  List<GitHubRepository> _items = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  bool get _current =>
      mounted &&
      !_done &&
      ModalRoute.of(context)?.isActive == true &&
      widget.current();

  Future<void> _connect() async {
    try {
      final session = await widget.provider.authorize(widget.login);
      if (!_current || session.login != widget.login) {
        session.close();
        if (mounted && !_done) _failed(GitHubAuthFailure.expired);
        return;
      }
      _search = GitHubRepositorySearch(session);
      await _load();
    } on Object catch (error) {
      _failed(error);
    }
  }

  void _failed(Object error) {
    if (!mounted || _done) return;
    if (error == GitHubAuthFailure.expired) {
      _search?.session.close();
      _search = null;
    }
    setState(() {
      _message =
          error is GitHubAuthFailure ? error.message : '无法读取此 GitHub 仓库。';
      _items = const [];
      _busy = false;
      _checking = false;
    });
  }

  void _changed(String value) {
    if (_checking || _done) return;
    _timer?.cancel();
    _waiting = false;
    _revision++;
    setState(() {
      _query = value;
      _items = const [];
      _message = null;
      _busy = true;
    });
    _timer = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load() async {
    if (!_current) return;
    if (_running >= 2) {
      _waiting = true;
      return;
    }
    _running++;
    final revision = _revision;
    try {
      final items = await _search!.find(_query);
      if (!_current || revision != _revision) return;
      setState(() {
        _items = items;
        _message = items.isEmpty ? '未找到远程仓库。' : null;
        _busy = false;
      });
    } on Object catch (error) {
      if (revision == _revision) _failed(error);
    } finally {
      _running--;
      if (_waiting && _current) {
        _waiting = false;
        unawaited(_load());
      }
    }
  }

  Future<void> _choose(GitHubRepository repo) async {
    if (_busy || !_current || !_items.contains(repo)) return;
    setState(() {
      _busy = true;
      _checking = true;
    });
    try {
      final address = await _search!.verify(repo, widget.settings);
      if (!mounted || !_current) return;
      final source = GitCloneSource.parse(address);
      _done = true;
      Navigator.pop(context, source);
    } on Object catch (error) {
      _failed(error);
    }
  }

  @override
  void dispose() {
    _done = true;
    _timer?.cancel();
    _search?.session.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final protocol = widget.settings.ssh ? 'SSH' : 'HTTPS';
    return AlertDialog(
      title: Text('从 GitHub 克隆 · $protocol'),
      content: SizedBox(
        width: 540,
        height: 370,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const ValueKey('github-search'),
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            readOnly: _checking || _search == null,
            decoration: InputDecoration(
                labelText: '搜索仓库 · @${widget.login}',
                hintText: '仓库名称、所有者/仓库或 GitHub URL'),
            onChanged: _changed,
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          if (_message case final message?) ...[
            Text(message),
            if (_message != '未找到远程仓库。')
              TextButton(
                  onPressed: () {
                    if (_busy || !_current) return;
                    setState(() {
                      _busy = true;
                      _message = null;
                    });
                    if (_search == null) {
                      unawaited(_connect());
                    } else {
                      _changed(_query);
                    }
                  },
                  child: const Text('重试')),
          ],
          Expanded(
              child: ListView.builder(
                  itemCount: _items.length,
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    return ListTile(
                      key: ValueKey('github-repo-${item.name}'),
                      onTap: _busy ? null : () => _choose(item),
                      title: Text(item.name, overflow: TextOverflow.ellipsis),
                      subtitle: item.description.isEmpty
                          ? null
                          : Text(item.description,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Text(
                          '${item.private ? '私有' : '公开'}  ★ ${item.stars}'),
                    );
                  })),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () {
              _done = true;
              Navigator.pop(context);
            },
            child: const Text('取消'))
      ],
    );
  }
}
