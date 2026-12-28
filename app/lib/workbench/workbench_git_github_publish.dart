part of 'workbench_page.dart';

extension _GitHubPublishWorkbench on _WorkbenchPageState {
  Future<void> _publishGitHubFolder() async {
    final workspace = _quickOpenWorkspaceGeneration;
    final roots = _workspaceRoots;
    bool live() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        workspace == _quickOpenWorkspaceGeneration &&
        identical(roots, _workspaceRoots) &&
        _currentExplorerSettings.workspaceTrusted;
    if (!live()) {
      _gitViewFailure('请先信任工作区再发布到 GitHub。');
      return;
    }
    if (_gitInitBusy || roots.paths.isEmpty) return;
    final root = _gitSelection.open.singleOrNull ??
        roots.paths.singleOrNull ??
        await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
                    title: const Text('选择要发布到 GitHub 的文件夹'),
                    children: [
                      for (final path in roots.paths)
                        SimpleDialogOption(
                            onPressed: () => Navigator.pop(ctx, path),
                            child: Text(path)),
                      SimpleDialogOption(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('取消')),
                    ]));
    if (root == null ||
        !live() ||
        !_gitEnabled(root) ||
        _gitSelection.closed.contains(root)) {
      return;
    }
    if (!await _confirmGitInitHome(root) || !live()) return;
    if (!_gitWrites.add(root)) {
      _gitViewFailure('仓库有其他操作正在进行。');
      return;
    }
    final git = _timelineGitForDirectory(root);
    final runner = _gitCommands;
    bool current() =>
        live() &&
        identical(runner, _gitCommands) &&
        _gitEnabled(root) &&
        !_gitSelection.closed.contains(root);
    try {
      if (_gitAutoFetch.running(root)) await _gitAutoFetch.interrupt(root);
      if (!current()) return;
      await _showGitHubPublisher(git, current);
    } finally {
      _gitWrites.remove(root);
      if (current() &&
          await Directory(p.join(root, '.git')).exists() &&
          current()) {
        await _openGitTargets([root]);
      }
    }
  }

  Future<String?> _showGitHubPublisher(GitCli git, bool Function() current,
      {GitStatusData? expected}) async {
    GitHubGitSession? session;
    try {
      final source = await GitHubPublishSource.inspect(git);
      if (!mounted || !current()) return null;
      if (expected != null &&
          (source.head != expected.head ||
              source.branch != expected.branch ||
              (await git.remotes()).entries.isNotEmpty)) {
        throw GitError('发布前分支、提交或远端已变化。');
      }
      if (!mounted || !current()) return null;
      final login = await GitHubAccountDialog.pick(
          context, _gitHubAccounts, '将以所选账户为所有者。核对仓库名称、可见性和内容后才能创建仓库。');
      if (login == null || !current()) return null;
      session = await _gitHubAccounts.authorize(login);
      if (!mounted || !current() || session.login != login) return null;
      final api = GitHubPublishApi(session);
      final settings = _gitHubGitSettings;
      var published = false;
      final link = await showDialog<Uri>(
          context: context,
          barrierDismissible: false,
          builder: (_) => GitHubPublishDialog(
              source: source,
              api: api,
              settings: settings,
              current: current,
              onPublished: () => published = true));
      if (!current() || !published) return null;
      if (link != null) await _confirmGitHubLink(link, current);
      return '已发布到 GitHub';
    } catch (e) {
      if (current()) {
        _gitViewFailure(switch (e) {
          GitError error => error.message,
          GitHubAuthFailure error => error.message,
          _ => '无法检查 GitHub 账户或本地仓库。'
        });
      }
      return null;
    } finally {
      session?.close();
    }
  }
}
