part of 'workbench_page.dart';

extension _WorkbenchTerminalLinks on _WorkbenchPageState {
  Future<void> _openTerminalLinks(PanelTerminal? item, String command,
      {({int x, int y})? cell, TerminalWindowLink? detached}) async {
    if (item == null ||
        _terminalLinkOpen ||
        _terminalRecentOpen ||
        _terminalPanel.starting ||
        item.controller.closed) {
      return;
    }
    final owner = item.controller;
    final workspace = _quickOpenWorkspaceGeneration;
    final profile = _activeProfileId;
    final initial = owner.screen.revision;
    bool alive() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        !_terminalConfirmationPending &&
        workspace == _quickOpenWorkspaceGeneration &&
        profile == _activeProfileId &&
        !owner.closed &&
        _terminalPanel.allSessions.contains(item) &&
        _windowForTerminal(item) == detached;
    if (!alive()) return;
    _terminalLinkOpen = true;
    try {
      if (detached != null) {
        if (!_ownsTerminalWindow(detached) ||
            _focusedTerminalWindow != detached) {
          return;
        }
        await windowManager.focus();
        for (var i = 0;
            i < 25 &&
                alive() &&
                (_mainWindowFocused != true ||
                    _focusedTerminalWindow == detached);
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        if (!alive() ||
            _mainWindowFocused != true ||
            _focusedTerminalWindow != null) {
          return;
        }
      } else if (item.focus.context == null && cell == null) {
        _switchTerminal(item.id);
        await WidgetsBinding.instance.endOfFrame;
      }
      final focus = _mainNativeFocusGeneration;
      final trust = _workspaceTrustGeneration;
      final editor = _terminalPanel.inEditor(item);
      final revision = owner.screen.revision;
      if (cell != null && initial != revision) return;
      bool active() =>
          alive() &&
          focus == _mainNativeFocusGeneration &&
          trust == _workspaceTrustGeneration &&
          _mainWindowFocused != false &&
          _focusedTerminalWindow == null &&
          _terminalPanel.inEditor(item) == editor &&
          (detached != null
              ? _ownsTerminalWindow(detached) && !detached.lost
              : editor
                  ? _editorTerminal == item
                  : _terminalPanel.active == item && _terminalVisible);
      bool current() => active() && owner.screen.revision == revision;
      if (!current()) return;
      // Hover exits cancel their own scan. An accepted click owns a separate
      // scan, still tied to exactly one screen and one live session.
      final detector = TerminalLinkDetector(owner, item.links.context);
      ModalRoute<Object?>? route;
      void validate() {
        if (current()) return;
        detector.cancel();
        final shown = route;
        if (shown != null) {
          scheduleMicrotask(() {
            if (shown.isActive) shown.navigator?.removeRoute(shown);
          });
        }
      }

      void watch(BuildContext ctx) {
        route = ModalRoute.of(ctx);
        validate();
      }

      _validateLinkPicker = validate;
      owner.addListener(validate);
      var restore = true;
      try {
        final hits = await detector.detect(
            cell: cell, includeWords: command == terminalDetectedLink);
        if (!current()) return;
        final rows = terminalLinkChoices(hits.where((l) => switch (command) {
              terminalFileLink =>
                l.isFile && l.kind != TerminalLinkKind.directory,
              terminalUrlLink => !l.isFile && l.kind != TerminalLinkKind.search,
              _ => true,
            }));
        if (rows.isEmpty) {
          if (cell == null) _profileWarning('当前终端视口中没有匹配的链接');
          return;
        }
        if (command != terminalDetectedLink) {
          // A recent file can resolve against multiple workspace roots.
          rows.removeWhere((l) => l.spans.first != rows.first.spans.first);
        }
        final selected = rows.length == 1 &&
                (cell != null || command != terminalDetectedLink)
            ? rows.first
            : await _pickTerminalLink(rows, watch);
        route = null;
        if (selected == null || !current() || !selected.current) return;
        if (selected.isFile || selected.kind == TerminalLinkKind.search) {
          restore = !await _openTerminalLocation(item, selected, current);
        } else {
          await _openTerminalUri(item, selected, current, watch);
        }
      } finally {
        owner.removeListener(validate);
        detector.cancel();
        _validateLinkPicker = null;
        if (restore && active()) _switchTerminal(item.id);
      }
    } on Object {
      if (alive()) _profileWarning('无法打开终端链接，请检查目标和打开方式');
    } finally {
      _terminalLinkOpen = false;
    }
  }

  Future<TerminalLink?> _pickTerminalLink(
      List<TerminalLink> links, void Function(BuildContext) watch) async {
    TerminalLink? chosen;
    String group(TerminalLink l) => switch (l.kind) {
          TerminalLinkKind.directory => '文件夹',
          TerminalLinkKind.search => '工作区搜索',
          _ => l.isFile ? '文件' : 'URL',
        };
    List<QuickItem> provide(String query) {
      final items = <QuickItem>[];
      for (final category in ['URL', '文件', '文件夹', '工作区搜索']) {
        var header = false;
        for (final link in links) {
          if (group(link) != category ||
              !link.current ||
              !'${link.text} ${link.target}'
                  .toLowerCase()
                  .contains(query.toLowerCase())) {
            continue;
          }
          if (!header) {
            items
                .add(QuickItem(label: category, kind: QuickItemKind.separator));
            header = true;
          }
          items.add(QuickItem(
              label: link.text,
              description: link.target == link.text ? null : link.target,
              onRun: () async {
                chosen = link;
              }));
        }
      }
      return items;
    }

    await QuickInput.show(context,
        position: _quickInputPosition,
        hint: '选择要打开的链接，键入以筛选',
        items: const [],
        itemsProvider: provide,
        resolveRestoreFocus: () => null,
        inputActionBuilder: (ctx, value, rebuild) {
          watch(ctx);
          return const SizedBox.shrink();
        });
    return chosen;
  }

  Future<void> _openTerminalUri(PanelTerminal item, TerminalLink link,
      bool Function() current, void Function(BuildContext) watch) async {
    Uri? resolve() =>
        terminalExternalUri(link.target, item.links.context().allowedSchemes);
    final uri = resolve();
    if (uri == null) {
      _profileWarning('已阻止不受支持或未获允许的终端链接');
      return;
    }
    final local = terminalLocalUri(uri);
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          watch(ctx);
          return AlertDialog(
              title: Text(local ? '打开本机服务链接？' : '打开外部链接？'),
              content: SingleChildScrollView(
                  child: SelectableText(uri.toString(),
                      textDirection: TextDirection.ltr)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('取消')),
                FilledButton(
                    key: const ValueKey('terminal-link-open'),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('打开')),
              ]);
        });
    if (ok != true || !current() || resolve() != uri) return;
    final services = widget.terminalLinkServices;
    final open = (local ? services.localhost : null) ??
        services.external ??
        _launchWorkbenchUri;
    if (!await open(uri).timeout(const Duration(seconds: 15)) && current()) {
      _profileWarning('无法打开终端链接，请检查默认应用');
    }
  }

  Future<bool> _openTerminalLocation(
      PanelTerminal item, TerminalLink link, bool Function() current) async {
    bool search() {
      final query = link.searchQuery;
      if (!current() || query.isEmpty) return false;
      _showQuickOpen(initialValue: query, restoreFocus: item.focus);
      return true;
    }

    if (link.kind == TerminalLinkKind.search) return search();
    final location = link.location(item.links.context());
    if (location == null) {
      _profileWarning('已阻止未获允许的文件链接');
      return false;
    }
    final path = location.path;
    Future<FileSystemEntityType> type() =>
        FileSystemEntity.type(path).timeout(const Duration(seconds: 2));
    final kind = await type();
    bool usable() =>
        current() && link.location(item.links.context()) == location;
    if (!usable()) return false;
    if (kind == FileSystemEntityType.directory &&
        link.kind != TerminalLinkKind.file) {
      if (_closestExplorerRoot(path) != null) {
        _revealInExplorer(path);
      } else {
        await _launchWorkbenchWindow(
            RecentHistoryEntry(path: path, kind: RecentHistoryKind.workspace),
            expected: FileSystemEntityType.directory);
      }
      return true;
    }
    if (kind != FileSystemEntityType.file ||
        link.kind == TerminalLinkKind.directory) {
      return search();
    }
    final action = await _untrustedFileOpenAction([path]);
    if (action == null || !usable()) return false;
    final fresh = await type();
    if (!usable()) return false;
    if (fresh != FileSystemEntityType.file) return search();
    if (action == UntrustedFilesAction.newWindow) {
      await _launchWorkbenchWindow(
          RecentHistoryEntry(path: path, kind: RecentHistoryKind.file),
          expected: FileSystemEntityType.file);
    } else {
      await _openEditorFileLink((
        path: path,
        fragment: location.line == null
            ? ''
            : 'L${location.line},${location.column ?? 1}'
      ));
    }
    return true;
  }
}
