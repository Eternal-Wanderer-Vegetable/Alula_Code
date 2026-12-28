part of 'workbench_page.dart';

extension _GitCloneWorkbench on _WorkbenchPageState {
  Future<GitCloneSource?> _pickGitCloneSource() {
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
          title: const Text('克隆 Git 仓库'),
          content: SizedBox(
              width: 480,
              child: TextField(
                key: const ValueKey('git-clone-source'),
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: '仓库地址或本地路径',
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

  Future<void> _cloneGitRepository([Object? argument]) async {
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
          : await _pickGitCloneSource();
      if (source == null || !live()) return;
      final selected = await _pickWorkspaceFolderPath(
          title: '选择克隆到的父目录', confirm: '克隆', initialPath: _gitCloneDirectory);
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
        target = await git.cloneRepository(source, current: current);
      } finally {
        _gitWrites.remove(path);
      }
      if (current()) _showGitCloneResult(target);
    } on GitError catch (error) {
      if (live() && error.diagnostic != 'cancelled') {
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
