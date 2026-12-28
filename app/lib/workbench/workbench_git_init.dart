part of 'workbench_page.dart';

enum _GitInitOpen { here, window, add }

extension _GitInitWorkbench on _WorkbenchPageState {
  Future<String?> _pickGitInitRoot(bool direct) async {
    final roots = _workspaceRoots;
    if (direct && roots.paths.length == 1) return roots.primary;
    if (roots.paths.isNotEmpty) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('选择要初始化 Git 仓库的工作区文件夹'),
          children: [
            for (final path in roots.paths)
              SimpleDialogOption(
                key: ValueKey(('git-init-root', path)),
                onPressed: () => Navigator.pop(context, path),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(roots.label(path)),
                      Text(path, style: const TextStyle(fontSize: 12)),
                    ]),
              ),
            SimpleDialogOption(
              key: const ValueKey('git-init-choose'),
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('选择文件夹…'),
            ),
            SimpleDialogOption(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
          ],
        ),
      );
      if (choice != '') return choice;
    }
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        !identical(roots, _workspaceRoots)) {
      return null;
    }
    return _pickWorkspaceFolderPath(
      title: '初始化 Git 仓库',
      confirm: '初始化仓库',
      initialPath: roots.primary ?? _gitInitHome ?? '',
    );
  }

  String? get _gitInitHome =>
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];

  Future<bool> _confirmGitInitHome(String path) async {
    final home = _gitInitHome;
    if (home == null || !(p.equals(path, home) || p.isWithin(path, home))) {
      return true;
    }
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('在主目录或其上级目录中创建 Git 仓库？'),
            content: Text('这会将主目录下的文件纳入仓库扫描范围。\n$path'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消')),
              FilledButton(
                  key: const ValueKey('git-init-confirm-home'),
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('创建仓库')),
            ],
          ),
        ) ??
        false;
  }

  Future<_GitInitOpen?> _showGitInitResult(String path) =>
      showDialog<_GitInitOpen>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('要打开刚创建的 Git 仓库吗？'),
          content: Text(path),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('仅在源代码管理中打开')),
            if (_workspaceRoots.paths.isNotEmpty)
              TextButton(
                  onPressed: () => Navigator.pop(context, _GitInitOpen.add),
                  child: const Text('添加到工作区')),
            TextButton(
                onPressed: () => Navigator.pop(context, _GitInitOpen.window),
                child: const Text('在新窗口中打开')),
            FilledButton(
                onPressed: () => Navigator.pop(context, _GitInitOpen.here),
                child: const Text('打开')),
          ],
        ),
      );

  Future<void> _initializeGitRepository([Object? argument]) async {
    if (_gitInitBusy ||
        _disposing ||
        !mounted ||
        _closingWorkbenchWindow ||
        _core == null ||
        !_primaryGitEnabled) {
      return;
    }
    final roots = _workspaceRoots;
    final generation = _quickOpenWorkspaceGeneration;
    bool live() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        identical(roots, _workspaceRoots) &&
        generation == _quickOpenWorkspaceGeneration;
    _setGitInitBusy(true);
    try {
      final path = await _pickGitInitRoot(argument == true);
      if (path == null || !live()) return;
      if (!p.isAbsolute(path) || path.contains('\x00')) {
        _gitViewFailure('请选择要初始化的本地文件夹并输入绝对路径。');
        return;
      }
      if (!await _confirmGitInitHome(path) || !live()) return;
      if (!_currentExplorerSettings.workspaceTrusted || !_gitEnabled(path)) {
        _gitViewFailure('请在受信任且已启用 Git 的工作区中初始化仓库。');
        return;
      }
      if (!_gitWrites.add(path)) {
        _gitViewFailure('仓库正在执行其他 Git 操作，请稍后重试。');
        return;
      }
      final git = _timelineGitForDirectory(path);
      final runner = _gitCommands;
      bool current() =>
          live() &&
          identical(runner, _gitCommands) &&
          _currentExplorerSettings.workspaceTrusted &&
          _gitEnabled(path);
      try {
        final settings = _currentExplorerSettings.configuration
            .forResource(localFileUri(path));
        final branch = settings.getValue('git.defaultBranchName');
        final separator = settings.getValue('git.branchWhitespaceChar');
        await git.initRepository(
          defaultBranchName: branch is String ? branch : 'main',
          branchWhitespaceChar: separator is String ? separator : '-',
          statusLimit: _gitStatusLimit(path),
          current: current,
        );
      } finally {
        _gitWrites.remove(path);
      }
      if (!current()) return;
      // A selected workspace folder is ready to use immediately. For a
      // separate folder, let the user choose how to open it first.
      if (!roots.paths.any((root) => p.equals(root, path))) {
        final choice = await _showGitInitResult(path);
        if (!current()) return;
        switch (choice) {
          case _GitInitOpen.window:
            await _launchWorkbenchWindow(
                RecentHistoryEntry(
                    path: path, kind: RecentHistoryKind.workspace),
                expected: FileSystemEntityType.directory);
            return;
          case _GitInitOpen.here:
            await _replaceFolderInWorkbench(path);
            break;
          case _GitInitOpen.add:
            _addExplorerWorkspaceRoots([path]);
            break;
          case null:
            break;
        }
      }
      if (!mounted ||
          _disposing ||
          _closingWorkbenchWindow ||
          (!current() &&
              !_workspaceRoots.paths.any((root) => p.equals(root, path)))) {
        return;
      }
      await _commands.execute('workbench.view.scm');
      if (mounted && !_disposing && !_closingWorkbenchWindow) {
        await _openGitTargets([path]);
      }
    } on GitError catch (error) {
      if (!live() || error.diagnostic == 'cancelled') return;
      _gitViewFailure(error.message);
      if (error.diagnostic == 'initReadFailed' ||
          error.diagnostic == 'writeUnknown') {
        await _refreshGit(reportFailure: true);
      }
    } on Exception {
      if (live()) _gitViewFailure('无法确认仓库状态，请检查目录和权限后刷新。');
    } finally {
      _setGitInitBusy(false);
    }
  }
}
