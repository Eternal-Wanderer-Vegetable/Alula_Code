part of 'workbench_page.dart';

extension _GitCloneWorkbench on _WorkbenchPageState {
  Future<GitCloneSource?> _pickGitCloneSource(bool recursive) {
    var value = '';
    String? error;
    return showDialog<GitCloneSource>(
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
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => accept(value), child: const Text('选择父目录')),
          ],
        );
      }),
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
          : await _pickGitCloneSource(recursive);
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
      if (current()) _showGitCloneResult(target);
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

  void _showGitCloneResult(String path) {
    _notifications.notify(
        severity: WorkbenchNotificationSeverity.info,
        message: '已克隆到 $path',
        source: 'Git',
        sourceId: 'alula.git');
  }
}
