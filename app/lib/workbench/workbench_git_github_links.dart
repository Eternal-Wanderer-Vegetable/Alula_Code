part of 'workbench_page.dart';

const _fileLinkItem = PopupMenuItem<String>(
    value: 'github.copyVscodeDevLinkWithoutRange',
    child: Text('复制文件的 vscode.dev 链接'));

Future<bool> _launchGitHubLink(Uri link) async {
  if (link.scheme != 'https' ||
      link.userInfo.isNotEmpty ||
      !const {'github.com', 'vscode.dev'}.contains(link.authority)) {
    return false;
  }
  return _launchWorkbenchUri(link);
}

Future<bool> _launchWorkbenchUri(Uri link) async {
  if (!const {'http', 'https', 'mailto'}.contains(link.scheme) ||
      link.userInfo.isNotEmpty) {
    return false;
  }
  final url = link.toString();
  final result = Platform.isWindows
      ? await Process.run(
          p.join(Platform.environment['SystemRoot'] ?? r'C:\Windows',
              'System32', 'rundll32.exe'),
          ['url.dll,FileProtocolHandler', url])
      : await Process.run(
          Platform.isMacOS ? '/usr/bin/open' : 'xdg-open', [url]);
  return result.exitCode == 0;
}

extension _GitHubLinksWorkbench on _WorkbenchPageState {
  Future<void> _lineLinkMenu(OpenDoc doc, int line, Offset point) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final path = doc.path;
    if (path == null || !identical(doc, _active)) return;
    final version = doc.doc.version;
    final copy = await showMenu<bool>(
        context: context,
        position: RelativeRect.fromRect(
            overlay.globalToLocal(point) & Size.zero,
            Offset.zero & overlay.size),
        items: const [
          PopupMenuItem(value: true, child: Text('复制带行号的 vscode.dev 链接'))
        ]);
    if (copy == true &&
        mounted &&
        identical(doc, _active) &&
        path == doc.path &&
        doc.doc.version == version) {
      _runCommand('github.copyVscodeDevLink',
          arguments: {'uri': Uri.file(path), 'lineNumber': line});
    }
  }

  Future<void> _confirmGitHubLink(Uri uri, bool Function() current) async {
    if (!current()) return;
    final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('在浏览器中打开链接？'),
                content: SingleChildScrollView(
                    child: SelectableText(uri.toString())),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      key: const ValueKey('github-link-open'),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('打开')),
                ]));
    if (open != true || !current()) return;
    try {
      if (await (widget.gitHubLinkOpener ?? _launchGitHubLink)(uri)
          .timeout(const Duration(seconds: 15))) {
        return;
      }
    } catch (_) {
      // Launcher diagnostics can include the entire process environment.
    }
    if (current()) _gitViewFailure('无法打开外部链接，请检查默认浏览器。');
  }

  Future<void> _openGitHubCommit(
      GitCli git, String id, bool Function() valid) async {
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        valid() &&
        _gitEnabled(git.root) &&
        !_gitSelection.closed.contains(git.root);
    if (!current()) return;
    try {
      await _confirmGitHubLink(await git.githubCommitLink(id), current);
    } catch (error) {
      if (current()) _gitViewFailure(_gitFailureText(error));
    }
  }

  Future<void> _vscodeDevAction(String action, Object? target) async {
    final generation = _quickOpenWorkspaceGeneration;
    final doc = _active;
    final activePath = doc?.path;
    final arg = target is Map ? target['uri'] : target;
    if (target != null && (arg is! Uri || arg.scheme != 'file')) return;
    final file = arg is Uri ? arg.toFilePath() : activePath;
    final root = file == null ? _git?.root : _gitRepositories.ownerOf(file);
    if (root == null ||
        !_gitEnabled(root) ||
        !_gitSelection.open.contains(root)) {
      _gitViewFailure('请先打开文件所属的 Git 仓库。');
      return;
    }
    final withRange = action == 'github.copyVscodeDevLink';
    final opening = action == 'github.openOnVscodeDev';
    final git = _timelineGitForDirectory(root);
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        generation == _quickOpenWorkspaceGeneration &&
        _gitEnabled(root) &&
        _gitSelection.open.contains(root) &&
        (target != null && !withRange ||
            identical(doc, _active) && doc?.path == activePath) &&
        (file != null
            ? _gitRepositories.ownerOf(file) == root
            : _git?.root == root);
    try {
      int? first, last;
      if (withRange && doc != null && file == activePath) {
        _flushInput(doc);
        final selection = doc.selection;
        final start = doc.doc.lineBoundary(selection.start);
        first = start.line + 1;
        last = doc.doc.lineBoundary(selection.end).line + 1;
        final line = target is Map ? target['lineNumber'] : null;
        if (line is int &&
            line > 0 &&
            (selection.isCollapsed ||
                line < first ||
                line > last ||
                line == first && selection.start > start.startUtf16)) {
          first = last = line;
        }
      }
      Future<GitHubFileLink> resolve() => git.vscodeDevLink(
          file: file,
          includeFile: action != 'github.copyVscodeDevLinkFile',
          startLine: first,
          endLine: last,
          ensurePublished: !opening);
      final link = await resolve();
      if (!current()) return;
      if (opening) return await _confirmGitHubLink(link.uri, current);
      final warning = link.warning;
      if (warning != null && mounted) {
        final (message, label, command) = switch (warning) {
          GitHubLinkWarning.unpublished => (
              '当前分支尚未发布。',
              '发布分支并复制…',
              'git.publish'
            ),
          GitHubLinkWarning.ahead => ('当前分支有尚未推送的提交。', '推送并复制…', 'git.push'),
          GitHubLinkWarning.behind => ('当前分支落后于上游。', '拉取并复制…', 'git.pull'),
          GitHubLinkWarning.dirty => ('文件可能有未提交的更改，链接仅指向远端版本。', '仍然复制', ''),
        };
        final choice = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('复制 vscode.dev 链接'),
                    content: Text(message),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('取消')),
                      if (warning == GitHubLinkWarning.dirty)
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, 'scm'),
                            child: const Text('提交更改…')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, 'continue'),
                          child: Text(label))
                    ]));
        if (!current() || choice == null) return;
        if (choice == 'scm') {
          _runCommand('workbench.view.scm');
          return;
        }
        if (await resolve() != link || !current()) {
          if (current()) _gitViewFailure('仓库状态已更改，请重新复制。');
          return;
        }
        if (command.isNotEmpty) {
          if (_git?.root != root || _gitWrites.contains(root)) {
            _gitViewFailure('请先在源代码管理中选择此仓库。');
            return;
          }
          await _commands.execute(command,
              arguments: command == 'git.publish'
                  ? (root, link.branch, link.head)
                  : root);
          if (!current()) return;
          final updated = await resolve();
          if (!current() ||
              updated.branch != link.branch ||
              updated.warning != null) {
            return;
          }
          await Clipboard.setData(ClipboardData(text: updated.uri.toString()));
          return;
        }
      }
      if (current()) {
        await Clipboard.setData(ClipboardData(text: link.uri.toString()));
      }
    } catch (error) {
      if (current()) {
        _gitViewFailure(
            error is GitError ? error.toString() : '无法生成或复制 GitHub 链接。');
      }
    }
  }
}
