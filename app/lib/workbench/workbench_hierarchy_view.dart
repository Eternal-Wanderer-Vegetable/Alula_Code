part of 'workbench_page.dart';

extension _WorkbenchHierarchyView on _WorkbenchPageState {
  void _registerHierarchyViewCommands() {
    void register(String id, String title, Future<void> Function() run,
        {bool palette = false, String? when, String? enabled}) {
      _commands.register(Command(
          id: 'references-view.$id',
          title: title,
          category: '引用',
          shortcut: _keybindings.shortcutFor('references-view.$id'),
          showInPalette: palette,
          when: when,
          enablement: enabled,
          run: run));
    }

    const calls = 'references-view.callTree && callHierarchyHasRoots';
    const tree = 'references-view.typeTree && typeHierarchyHasRoots';
    register('showTypeHierarchy', '在侧栏显示类型层级',
        () => _showCallHierarchy(kind: HierarchyKind.type, sidebar: true),
        palette: true, when: 'editorHasTypeHierarchyProvider');
    register('showSupertypes', '显示父类型',
        () => _changeCallHierarchyDirection(HierarchyDirection.supertypes),
        palette: true, enabled: '$tree && !typeHierarchySupertypes');
    register('showSubtypes', '显示子类型',
        () => _changeCallHierarchyDirection(HierarchyDirection.subtypes),
        palette: true, enabled: '$tree && typeHierarchySupertypes');
    register('removeTypeItem', '移除类型', () async => _removeHierarchyItem(),
        enabled: tree);
    register('showCallHierarchy', '在侧栏显示调用层级',
        () => _showCallHierarchy(sidebar: true),
        palette: true);
    register('showIncomingCalls', '显示传入调用',
        () => _changeCallHierarchyDirection(HierarchyDirection.incoming),
        palette: true, enabled: '$calls && !callHierarchyIncoming');
    register('showOutgoingCalls', '显示传出调用',
        () => _changeCallHierarchyDirection(HierarchyDirection.outgoing),
        palette: true, enabled: '$calls && callHierarchyIncoming');
    register('removeCallItem', '移除调用', () async {
      if (_callHierarchy?.kind == HierarchyKind.call) _removeHierarchyItem();
    }, enabled: calls);
  }

  Future<HierarchyResult?> _typescriptCalls(_CallHierarchySession session,
      _CallHierarchyNode? node, bool Function() current) async {
    final doc = session.provider;
    final direction = node == null ? null : session.direction;
    final Object? body;
    if (node == null) {
      body = await _typescript._positionRequest(
          doc, session.offset, session.providerVersion, 'prepareCallHierarchy',
          isCurrent: current);
    } else {
      final item = node.item;
      final file = _pathFromFileUri(item.uri);
      if (file == null) return null;
      final start = item.selectionRange.start;
      final response = await _typescript._projectRequest(
          doc,
          session.incoming
              ? 'provideCallHierarchyIncomingCalls'
              : 'provideCallHierarchyOutgoingCalls',
          arguments: {
            'file': file,
            'line': start.line + 1,
            'offset': start.character + 1
          },
          isCurrent: current);
      if (response == null) return null;
      body = response['body'];
    }
    if (!current()) return null;
    return typeScriptHierarchyResult(session.providerVersion, body,
        direction: direction);
  }

  Future<void> _navigateHierarchyRange(
      _CallHierarchySession session, String uri, HierarchyRange range) async {
    final doc = _active;
    final path = _pathFromFileUri(uri);
    if (doc == null || path == null || !_isCurrentCallHierarchy(session)) {
      return;
    }
    final versions = _locationTargetVersions();
    if (_findOpenDocumentByPath(path) == null && !await File(path).exists()) {
      return;
    }
    if (!_isCurrentCallHierarchy(session) || !identical(_active, doc)) return;
    if (!session.sidebar) _closeCallHierarchy(restoreFocus: false);
    await _navigateToDefinition(
        doc, doc.selection.extentOffset, _hierarchyTarget(uri, range),
        selectRange: true,
        navigationLabel: session.title,
        targetVersions: versions);
  }

  void _removeHierarchyItem() {
    final session = _callHierarchy;
    final selected = session?.selectedTarget;
    if (session == null ||
        !session.sidebar ||
        selected == null ||
        selected.more ||
        !_isCurrentCallHierarchy(session)) {
      return;
    }
    final index = session.targets.indexOf(selected);
    if (index < 0) return;
    final parentIndex = session.rows[index].parentIndex;
    final parent =
        parentIndex == null ? null : session.targets[parentIndex].node;
    final siblings = parent == null ? session.roots : parent.children!;
    final removed = selected.node;
    session.cancelBranch(removed);
    siblings.remove(removed);
    final stack = [removed];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      session.retainedCount--;
      session.retainedSites -= node.sites.length;
      if (node.children case final children?) stack.addAll(children);
    }
    if (parent != null && siblings.isEmpty) parent.expanded = false;
    session.message = session.roots.isEmpty ? '没有${session.title}结果' : null;
    session.selectedTarget = null;
    session.rebuildRows(select: parent ?? session.roots.firstOrNull);
    _refreshReferenceView();
  }
}
