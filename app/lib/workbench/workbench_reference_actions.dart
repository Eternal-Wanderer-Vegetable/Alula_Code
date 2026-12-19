part of 'workbench_page.dart';

/// Shared commands for the three inputs to references-view.tree.
extension _ReferenceActions on _WorkbenchPageState {
  bool _referencePaletteVisible(String id) {
    final keys = _commands.context;
    return switch (id) {
      'references-view.findReferences' =>
        keys['editorHasReferenceProvider'] == true,
      'references-view.clear' ||
      'references-view.refresh' =>
        keys['reference-list.hasResult'] == true,
      'references-view.clearHistory' =>
        keys['reference-list.isActive'] == true &&
            keys['reference-list.hasResult'] != true,
      'references-view.pickFromHistory' =>
        keys['reference-list.isActive'] == true,
      _ => true,
    };
  }

  bool _syncShowReferences() {
    final view = _currentExplorerSettings.configuration
            .forResource()
            .getValue('references.preferredLocation') ==
        'view';
    const id = 'editor.action.showReferences';
    final registry = _commands.registry;
    if (view && registry.byId(id) == null) {
      registry.register(Command(
          id: id,
          title: '显示引用位置',
          category: '引用',
          showInPalette: false,
          run: () async {},
          runWithPositionalArguments: _showSuppliedReferences));
    } else if (!view && registry.byId(id) != null) {
      registry.unregister(id);
    }
    return view;
  }

  Future<void> _showSuppliedReferences(List<Object?> args, {int? lensVersion}) async {
    final doc = _active;
    if (doc == null ||
        doc.path == null ||
        args.length != 3 ||
        args[1] is! Map ||
        args[2] is! List) {
      return;
    }
    final source = _pathFromFileUri(args[0].toString());
    if (source == null || !_pathsEqual(source, doc.path!)) return;
    (int, int)? point(Object? value) {
      if (value case {'line': final int line, 'character': final int col}
          when line >= 0 && line < 0x7fffffff && col >= 0 && col < 0x7fffffff) {
        return (line, col);
      }
      return null;
    }

    final anchor = point(args[1]);
    if (anchor == null) return;
    final actual = doc.doc.positionOffset(anchor.$1, anchor.$2);
    if (lensVersion != null && actual.version != lensVersion) return;
    final check = doc.doc.positionAt(actual.offsetUtf16);
    if (check.line != anchor.$1 || check.character != anchor.$2) return;
    final entries = <DefinitionPeekEntry>[];
    for (final row in (args[2] as List).take(_ReferenceView.maxResults)) {
      if (row is! Map || row['range'] is! Map) continue;
      final uri = row['uri'].toString();
      final path = _pathFromFileUri(uri);
      final range = row['range'] as Map;
      final start = point(range['start']), end = point(range['end']);
      if (path == null ||
          start == null ||
          end == null ||
          end.$1 < start.$1 ||
          end.$1 == start.$1 && end.$2 < start.$2) {
        continue;
      }
      entries.add((
        path: path,
        referenceSymbol: null,
        target: DefinitionTarget(
            uri: uri,
            line: start.$1,
            character: start.$2,
            endLine: end.$1,
            endCharacter: end.$2)
      ));
    }
    final versions = _locationTargetVersions();
    if (lensVersion != null) {
      if (entries.isEmpty || doc.doc.version != lensVersion) return;
      if (_currentExplorerSettings.configuration.forResource()
          .getValue('references.preferredLocation') != 'view') {
        _showLocationPeek(
          source: doc,
          sourceVersion: lensVersion,
          sourceOffset: actual.offsetUtf16,
          workspace: _workspaceRoot,
          entries: entries,
          explicitPeek: true,
          kind: LocationPeekKind.references,
          targetVersions: versions,
        );
        return;
      }
    }
    _presentLensReferences(
        doc, actual.offsetUtf16, entries, versions,
        implementations: false);
  }

  void _rememberSidebarQuery(_CallHierarchySession session) {
    if (!session.sidebar ||
        session.source.path == null ||
        session.roots.isEmpty) {
      return;
    }
    final item = _referenceQuery(session.source, session.offset, false,
        direction: session.direction);
    _references.history.remove(item);
    _references.history.insert(0, item);
    if (_references.history.length > _ReferenceView.maxHistory) {
      _references.history.removeLast();
    }
  }

  Future<void> _moveSidebarItem(int step) async {
    final session = _callHierarchy;
    if (session == null || !session.sidebar) return _stepReference(step);
    final targets = session.targets;
    final selected = session.selectedTarget;
    if (selected == null ||
        selected.more ||
        !_isCurrentCallHierarchy(session)) {
      return;
    }
    final index = targets.indexOf(selected);
    if (index < 0) return;
    List<int> related(int? parent) => [
          for (var i = 0; i < targets.length; i++)
            if (!targets[i].more && session.rows[i].parentIndex == parent) i
        ];
    final children = related(index);
    final siblings = related(session.rows[index].parentIndex);
    final next = children.isNotEmpty
        ? (step > 0 ? children.first : children.last)
        : siblings[(siblings.indexOf(index) + step) % siblings.length];
    final target = targets[next];
    session.rebuildRows(select: target.node);
    _refreshReferenceView();
    await _openCallHierarchyItem(session, target);
  }

  Future<void> _refreshSidebarInput() async {
    final session = _callHierarchy;
    if (session != null && session.sidebar && session.source.path != null) {
      await _rerunReferences(_referenceQuery(
          session.source, session.offset, false,
          direction: session.direction));
    } else if (_references.query case final query?) {
      await _rerunReferences(query);
    }
  }

  void _clearSidebarInput({bool history = false}) {
    final hierarchy = _callHierarchy?.sidebar == true;
    _clearReferences(history: history);
    if (hierarchy) _revealReferenceView();
  }

  _ReferenceQuery? _referenceHistoryAnchor(Object? arg) {
    final history = _references.history;
    if (arg is int && arg >= 0 && arg < history.length) return history[arg];
    return arg is _ReferenceQuery && history.contains(arg) ? arg : null;
  }

  Future<void> _openHistoryAnchor(Object? arg) async {
    final item = _referenceHistoryAnchor(arg);
    final doc = _active;
    if (item == null || doc == null) return;
    await _navigateToDefinition(
        doc,
        doc.selection.extentOffset,
        DefinitionTarget(
            uri: Uri.file(item.path).toString(),
            line: item.line,
            character: item.column),
        navigationLabel: '引用历史',
        targetVersions: _locationTargetVersions());
  }
}
