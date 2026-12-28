part of 'workbench_page.dart';

enum _GitCloneOpen { here, window, add }

// A checkout may be moved or replaced while either modal is open. Keep
// only metadata for this interaction, never a copy of .git/config.
(int, DateTime, int, DateTime)? _cloneFolderStamp(String path) {
  try {
    final git = p.join(path, '.git');
    final head = p.join(git, 'HEAD');
    final config = p.join(git, 'config');
    bool valid(String name, FileSystemEntityType type) =>
        FileSystemEntity.typeSync(name, followLinks: false) == type;
    if (!valid(path, FileSystemEntityType.directory) ||
        !valid(git, FileSystemEntityType.directory) ||
        !valid(head, FileSystemEntityType.file) ||
        !valid(config, FileSystemEntityType.file) ||
        !p.equals(Directory(path).resolveSymbolicLinksSync(), path)) {
      return null;
    }
    final h = FileStat.statSync(head), c = FileStat.statSync(config);
    if (h.size <= 0 || c.size <= 0) return null;
    return (h.size, h.modified, c.size, c.modified);
  } on FileSystemException {
    return null;
  }
}

enum _GitCloneOrigin { github }

extension _GitCloneWorkbench on _WorkbenchPageState {
  Future<GitCloneSource?> _pickGitCloneSource(
      bool recursive, bool Function() live) async {
    var value = '';
    String? error;
    final choice = await showDialog<Object>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) {
        void accept(String raw) {
          try {
            Navigator.pop(context, GitCloneSource.parse(raw));
          } on GitError catch (e) {
            update(() => error = e.message);
          }
        }

        return AlertDialog(
          title: Text(recursive ? '递归克隆 Git 仓库' : '克隆 Git 仓库'),
          content: SizedBox(
              width: 480,
              child: TextField(
                key: const ValueKey('git-clone-source'),
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: '仓库地址或本地路径',
                  helperText: recursive ? '将检出嵌套子模块。请只使用受信任的仓库。' : null,
                  hintText: 'https://example.org/team/project.git',
                  errorText: error,
                  errorMaxLines: 3,
                ),
                onChanged: (text) {
                  value = text;
                  if (error != null) update(() => error = null);
                },
                onSubmitted: accept,
              )),
          actions: [
            TextButton(
                key: const ValueKey('git-clone-github'),
                onPressed: () => Navigator.pop(context, _GitCloneOrigin.github),
                child: const Text('从 GitHub 克隆')),
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => accept(value), child: const Text('选择父目录')),
          ],
        );
      }),
    );
    if (choice is GitCloneSource) return choice;
    if (!mounted || choice != _GitCloneOrigin.github || !live()) return null;
    bool current() =>
        live() &&
        _primaryGitEnabled &&
        _currentExplorerSettings.workspaceTrusted;
    if (!current()) {
      _gitViewFailure('请在受信任且已启用 Git 的工作区中选择仓库。');
      return null;
    }
    final login = await GitHubAccountDialog.pick(
        context, _gitHubAccounts, '选择用于读取仓库列表和搜索 GitHub 的账户。克隆时 Git 将单独处理认证。');
    if (!mounted || login == null || !current()) return null;
    return showDialog<GitCloneSource>(
      context: context,
      builder: (_) => GitHubRepositoryPicker(
        provider: _gitHubAccounts,
        login: login,
        settings: _gitHubGitSettings,
        current: current,
      ),
    );
  }

  String get _gitCloneDirectory {
    final value = _currentExplorerSettings.configuration
        .forResource(null)
        .getValue('git.defaultCloneDirectory');
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    if (value is! String || value.isEmpty) return home;
    if (value == '~') return home;
    if (value.startsWith('~/') || value.startsWith('~\\')) {
      return p.normalize(p.join(home, value.substring(2)));
    }
    return value;
  }

  Future<void> _cloneGitRepository([Object? argument]) =>
      _runClone(argument, false);

  Future<void> _cloneGitRecursive([Object? argument]) =>
      _runClone(argument, true);

  Future<String> _cloneWithProgress(GitCli git, GitCloneSource source,
      bool recursive, bool Function() current) async {
    late final GitCloneControl control;
    WorkbenchNotification show(bool modules) => _notifications.notify(
        severity: WorkbenchNotificationSeverity.info,
        message: modules ? '主仓已检出，正在更新嵌套子模块…' : '正在克隆主仓库…',
        source: 'Git',
        sourceId: 'alula.git.clone',
        sticky: true,
        progress: NotificationProgress(
            infinite: true, onCancel: () async => control.cancel()));
    var notice = show(false);
    var updating = false;
    control = GitCloneControl(
        current: current,
        onProgress: (modules, percent) {
          if (modules && !updating) {
            updating = true;
            notice.progress!.done();
            _notifications.dismiss(notice.id);
            notice = show(true);
          } else if (!updating && percent != null) {
            notice.progress!
                .report(infinite: false, total: 100, worked: percent);
          }
        });
    try {
      return await git.cloneRepository(source,
          recursive: recursive, current: current, control: control);
    } finally {
      notice.progress!.done();
      if (mounted && !_disposing) _notifications.dismiss(notice.id);
    }
  }

  Future<void> _runClone(Object? argument, bool recursive) async {
    if (_gitCloneBusy ||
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
    _setGitCloneBusy(true);
    try {
      final source = argument is String
          ? GitCloneSource.parse(argument)
          : await _pickGitCloneSource(recursive, live);
      if (source == null || !live()) return;
      final selected = await _pickWorkspaceFolderPath(
          title: recursive ? '选择递归克隆到的父目录' : '选择克隆到的父目录',
          confirm: recursive ? '递归克隆' : '克隆',
          initialPath: _gitCloneDirectory);
      if (selected == null || !live()) return;
      if (!p.isAbsolute(selected) || selected.contains('\x00')) {
        _gitViewFailure('请选择已存在的本地父目录并输入绝对路径。');
        return;
      }
      final path = p.normalize(selected);
      final git = _timelineGitForDirectory(path);
      final runner = _gitCommands;
      bool current() =>
          live() &&
          identical(runner, _gitCommands) &&
          _currentExplorerSettings.workspaceTrusted &&
          _gitEnabled(path);
      if (!current()) {
        _gitViewFailure('请在受信任且已启用 Git 的工作区中克隆仓库。');
        return;
      }
      if (!_gitWrites.add(path)) {
        _gitViewFailure('目录正在执行其他 Git 操作，请稍后重试。');
        return;
      }
      final String target;
      try {
        target = await _cloneWithProgress(git, source, recursive, current);
      } finally {
        _gitWrites.remove(path);
      }
      if (current()) await _showGitCloneResult(target, current);
    } on GitError catch (error) {
      if (!live()) return;
      if (error.diagnostic == 'cancelled' ||
          error.diagnostic == 'cloneModulesCancelled') {
        _notifications.notify(
            severity: WorkbenchNotificationSeverity.info,
            message: error.diagnostic == 'cancelled'
                ? error.message
                : gitDiagnostic(error.diagnostic),
            source: 'Git',
            sourceId: 'alula.git');
      } else {
        _gitViewFailure(error.message);
      }
    } on Exception {
      if (live()) _gitViewFailure('无法克隆，请检查仓库地址和父目录权限。');
    } finally {
      _setGitCloneBusy(false);
    }
  }

  Future<_GitCloneOpen?> _chooseAfterClone(String path) async {
    final hasWorkspace =
        _workspaceRoots.paths.isNotEmpty || _workspaceRoots.isUntitled;
    final policy = _currentExplorerSettings.configuration
        .forResource(null)
        .getValue('git.openAfterClone');
    switch (policy) {
      case 'always':
        return _GitCloneOpen.here;
      case 'alwaysNewWindow':
        return _GitCloneOpen.window;
      case 'whenNoFolderOpen' when !hasWorkspace:
        return _GitCloneOpen.here;
    }
    return showDialog<_GitCloneOpen>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(
                  hasWorkspace ? '要打开刚克隆的仓库，还是将它添加到当前工作区？' : '要打开刚克隆的仓库吗？'),
              content: SelectableText(path),
              actions: [
                TextButton(
                    key: const ValueKey('git-clone-later'),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('暂不打开')),
                if (hasWorkspace)
                  TextButton(
                      key: const ValueKey('git-clone-add'),
                      onPressed: () =>
                          Navigator.pop(context, _GitCloneOpen.add),
                      child: const Text('添加到工作区')),
                TextButton(
                    key: const ValueKey('git-clone-window'),
                    onPressed: () =>
                        Navigator.pop(context, _GitCloneOpen.window),
                    child: const Text('在新窗口中打开')),
                FilledButton(
                    key: const ValueKey('git-clone-here'),
                    onPressed: () => Navigator.pop(context, _GitCloneOpen.here),
                    child: const Text('打开')),
              ],
            ));
  }

  Future<void> _showGitCloneResult(String path, bool Function() current) async {
    final stamp = _cloneFolderStamp(path);
    bool available() {
      if (!current()) return false;
      if (stamp != null && _cloneFolderStamp(path) == stamp) return true;
      _gitViewFailure('克隆已完成，但目标目录已移动或仓库信息已变化，未打开。');
      return false;
    }

    try {
      if (!available()) return;
      final action = await _chooseAfterClone(path);
      if (!current()) return;
      if (action == null) {
        _notifications.notify(
            severity: WorkbenchNotificationSeverity.info,
            message: '已克隆到 $path',
            source: 'Git',
            sourceId: 'alula.git');
        return;
      }
      if (!available()) return;
      switch (action) {
        case _GitCloneOpen.window:
          await _launchWorkbenchWindow(
              RecentHistoryEntry(path: path, kind: RecentHistoryKind.workspace),
              expected: FileSystemEntityType.directory);
          return;
        case _GitCloneOpen.add:
          _addExplorerWorkspaceRoots([path]);
          break;
        case _GitCloneOpen.here:
          if (_workspaceRoots.paths.length != 1 ||
              !p.equals(_workspaceRoots.paths.single, path) ||
              _workspaceRoots.isUntitled) {
            await _replaceFolderInWorkbench(path,
                verifyTarget: () async => available());
          }
          break;
      }
      // A successful switch intentionally changes the workspace generation.
      // A cancelled dirty-close prompt must leave the original SCM active.
      if (!mounted || _disposing || _closingWorkbenchWindow) return;
      final roots = _workspaceRoots;
      if (!roots.paths.any((root) => p.equals(root, path)) ||
          action == _GitCloneOpen.here &&
              (roots.isUntitled || roots.paths.length != 1) ||
          !_currentExplorerSettings.workspaceTrusted ||
          !_gitEnabled(path)) {
        return;
      }
      await _commands.execute('workbench.view.scm');
      if (mounted &&
          !_disposing &&
          !_closingWorkbenchWindow &&
          identical(roots, _workspaceRoots) &&
          _cloneFolderStamp(path) == stamp &&
          _currentExplorerSettings.workspaceTrusted) {
        await _openGitTargets([path]);
      }
    } on Exception {
      if (mounted && !_disposing && !_closingWorkbenchWindow) {
        _gitViewFailure('仓库已克隆，但打开失败。请检查目录后手动打开。');
      }
    }
  }
}
