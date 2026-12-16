part of 'workbench_page.dart';

typedef _ReferenceQuery = ({
  String path,
  int line,
  int column,
  String word,
  bool implementations,
  HierarchyDirection? direction,
});

typedef _ReferenceRow = ({String path, DefinitionPeekEntry? entry});

/// Owned by a single workbench. History contains query anchors, never buffers.
class _ReferenceView {
  static const maxHistory = 32;
  static const maxResults = 10000;
  static const rowHeight = 27.0;
  final focus = FocusNode(debugLabel: 'references-view.tree');
  final scroll = ScrollController(keepScrollOffset: false);
  final history = <_ReferenceQuery>[];
  final collapsed = <String>{};
  final previews = <DefinitionPeekEntry, Future<String?>>{};
  final pending = <DefinitionPeekEntry, Completer<String?>>{};
  int reading = 0;

  void discardPreviews() {
    previews.clear();
    for (final item in pending.values) {
      item.complete(null);
    }
    pending.clear();
  }

  final entries = <DefinitionPeekEntry>[];
  _LocationVersions versions = {};
  _ReferenceQuery? query;
  _LocationRequest? request;
  _ReferenceRow? selected;
  bool visible = false;
  String? message;
  int epoch = 0;
  bool get hasResult => entries.isNotEmpty;
  String get title => query?.implementations == true ? '实现' : '引用';

  void clear() {
    epoch++;
    entries.clear();
    versions = {};
    discardPreviews();
    collapsed.clear();
    selected = null;
    message = null;
    request = null;
    query = null;
  }

  void reset() {
    visible = false;
    history.clear();
    clear();
  }

  void dispose() {
    reset();
    scroll.dispose();
    focus.dispose();
  }

  List<_ReferenceRow> rows() {
    final rows = <_ReferenceRow>[];
    String? previous;
    for (final e in entries) {
      if (previous != e.path) {
        rows.add((path: e.path, entry: null));
        previous = e.path;
      }
      if (!collapsed.contains(e.path)) rows.add((path: e.path, entry: e));
    }
    return rows;
  }
}

extension _WorkbenchReferencesView on _WorkbenchPageState {
  void _registerReferenceCommands() {
    final v = _references;
    void command(String name, String title, Future<void> Function() run,
        {bool palette = false,
        String? enabled,
        Future<void> Function(Object?)? argument}) {
      final id = 'references-view.$name';
      _commands.register(Command(
          id: id,
          category: '引用',
          title: title,
          run: run,
          runWithArguments: argument == null
              ? null
              : (arg) => arg == null ? run() : argument(arg),
          showInPalette: palette,
          shortcut: _keybindings.shortcutFor(id),
          enablement: enabled));
    }

    command('findReferences', '查找所有引用', _findInReferencesView, palette: true);
    command('find', '查找引用', _findInReferencesView);
    command('findImplementations', '查找所有实现',
        () => _findInReferencesView(implementations: true),
        palette: true);
    command('clear', '清除结果', () async => _clearSidebarInput(), palette: true);
    command(
        'clearHistory', '清除历史记录', () async => _clearSidebarInput(history: true),
        palette: true);
    command('refresh', '刷新', _refreshSidebarInput, palette: true);
    command('refind', '重新查找', () async {
      final item = v.query ?? v.history.firstOrNull;
      if (item != null) await _rerunReferences(item);
    }, argument: (arg) async {
      final item = _referenceHistoryAnchor(arg);
      if (item != null) await _rerunReferences(item);
    });
    _commands.register(Command(
        id: '_references-view.showHistoryItem',
        category: '引用',
        title: '打开历史位置',
        showInPalette: false,
        run: () async {},
        runWithArguments: _openHistoryAnchor));
    command('pickFromHistory', '从历史记录中选择', _pickReferenceHistory,
        palette: true);
    command('copy', '复制', _copyReferences);
    command('copyAll', '复制全部', () => _copyReferences(all: true));
    command('copyPath', '复制路径', () async {
      if (v.selected case final row?) {
        await Clipboard.setData(ClipboardData(text: p.normalize(row.path)));
      }
    });
    command('removeReferenceItem', '移除', () async => _removeReference());
    command('next', '下一个引用', () => _moveSidebarItem(1),
        enabled: 'references-view.canNavigate');
    command('prev', '上一个引用', () => _moveSidebarItem(-1),
        enabled: 'references-view.canNavigate');
    _commands.register(Command(
        id: 'references-view.tree.focus',
        category: '查看',
        title: '显示引用',
        run: () async => _revealReferenceView()));
  }

  void _revealReferenceView() {
    if (_callHierarchy?.sidebar == true) {
      _closeCallHierarchy(restoreFocus: false);
    }
    final v = _references;
    v.visible = true;
    _layout.showRegion('sidebar');
    _refreshReferenceView();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disposing && v.visible && v.focus.context != null) {
        v.focus.requestFocus();
      }
    });
  }

  void _clearReferences({bool history = false}) {
    final v = _references;
    if (v.request != null &&
        identical(v.request?.cancellation, _locationRequest?.cancellation)) {
      _cancelLocationRequest();
    }
    v.clear();
    if (history) v.history.clear();
    _refreshReferenceView();
  }

  _ReferenceQuery _referenceQuery(OpenDoc doc, int offset, bool implementations,
      {HierarchyDirection? direction}) {
    final position = doc.doc.positionAt(offset);
    final line = doc.doc
        .readLines(
            firstLine: position.line,
            maxLines: 1,
            horizontalStartUtf16: math.max(0, position.character - 128),
            maxLineUtf16: 256)
        .lines
        .firstOrNull;
    final index = offset - (line?.startUtf16 ?? 0);
    final word = RegExp(r'[\p{L}\p{N}_$]+', unicode: true)
        .allMatches(line?.text ?? '')
        .where((m) => m.start <= index && m.end >= index)
        .firstOrNull
        ?.group(0);
    return (
      path: doc.path!,
      line: position.line,
      column: position.character,
      word: word ?? '${position.line + 1}:${position.character + 1}',
      implementations: implementations,
      direction: direction
    );
  }

  Future<void> _findInReferencesView(
      {bool implementations = false, int? at}) async {
    final v = _references;
    _clearReferences();
    final doc = _active;
    final ts = _typescript.navigationKey(doc);
    final provider = implementations ? null : widget.referencesRequest;
    if (doc == null ||
        doc.path == null ||
        (ts == null && provider == null && !doc.lspAttached)) {
      v.message = implementations ? '没有可用的实现提供程序' : '没有可用的引用提供程序';
      _revealReferenceView();
      return;
    }
    final request = _beginLocationRequest(doc);
    final offset = at ?? math.max(0, request.selection.extentOffset);
    final query = _referenceQuery(doc, offset, implementations);
    final versions = _locationTargetVersions();
    v.query = query;
    v.request = request;
    final epoch = v.epoch;
    _revealReferenceView();
    bool current() =>
        v.epoch == epoch &&
        _isCurrentLocationRequest(request) &&
        (ts == null || _typescript.navigationKey(doc) == ts);
    try {
      List<DefinitionTarget> targets;
      var missing = 0;
      if (implementations) {
        final result = ts != null
            ? await _typescript.navigationDefinition(
                doc, offset, request.version, LocationPeekKind.implementation,
                sourceDefinition: false, isCurrent: current)
            : await doc.doc.core.lsp.definition(doc.id, offset,
                kind: SymbolLocationKind.implementation,
                cancelSignal: request.cancellation.future);
        if (!current() || result != null && result.version != request.version) {
          return;
        }
        targets = result?.targets.toList() ?? [];
      } else {
        final future = provider != null
            ? provider(doc.id, offset, request.version, true)
            : ts != null
                ? _typescript.navigationReferences(doc, offset, request.version,
                    includeDeclaration: true,
                    fileReferences: false,
                    isCurrent: current)
                : doc.doc.core.lsp.references(doc.id, offset,
                    includeDeclaration: true,
                    cancelSignal: request.cancellation.future);
        final result = await Future.any<ReferencesResult?>([
          future,
          request.cancellation.future.then((_) => null),
        ]);
        if (!current() || result != null && result.version != request.version) {
          return;
        }
        targets = result?.targets ?? [];
        missing = result?.unavailableCount ?? 0;
      }
      final symbol = ts == null && !implementations
          ? _referenceSymbolAt(doc, offset, targets)
          : null;
      final entries = <DefinitionPeekEntry>[];
      for (final t in targets) {
        final path = _pathFromFileUri(t.uri);
        if (path == null || !_locationTargetIsCurrent(path, versions)) {
          missing++;
          continue;
        }
        entries.add((path: path, target: t, referenceSymbol: symbol));
      }
      _publishReferences(query, entries, versions, missing);
    } on AlulaException catch (e) {
      if (current()) v.message = '查找失败 · ${e.code}';
    } finally {
      if (identical(request.cancellation, _locationRequest?.cancellation)) {
        _cancelLocationRequest();
      }
      if (mounted && !_disposing && epoch == v.epoch) {
        v.request = null;
        if (!v.hasResult) v.message ??= '已取消查找';
        _refreshReferenceView();
      }
    }
  }

  void _presentLensReferences(OpenDoc doc, int offset,
      List<DefinitionPeekEntry> entries, _LocationVersions versions,
      {required bool implementations}) {
    if (doc.path == null) return;
    _clearReferences();
    _publishReferences(
        _referenceQuery(doc, offset, implementations), entries, versions, 0);
    _revealReferenceView();
  }

  void _publishReferences(
      _ReferenceQuery query,
      List<DefinitionPeekEntry> results,
      _LocationVersions versions,
      int missing) {
    final v = _references;
    v.query = query;
    v.versions = versions;
    final sorted = distinctPeekReferences(results)
      ..sort((a, b) {
        final file = a.path.compareTo(b.path);
        if (file != 0) return file;
        final line = a.target.line.compareTo(b.target.line);
        return line != 0
            ? line
            : a.target.character.compareTo(b.target.character);
      });
    v.entries.addAll(sorted.take(_ReferenceView.maxResults));
    missing += sorted.length - v.entries.length;
    if (missing > 0) v.message = '$missing 处位置不可用';
    if (!v.hasResult) {
      v.message ??= '未找到${v.title}';
      return;
    }
    v.history.remove(query);
    v.history.insert(0, query);
    if (v.history.length > _ReferenceView.maxHistory) v.history.removeLast();
    final initial = v.entries
            .where((e) =>
                _pathsEqual(e.path, query.path) &&
                e.target.line == query.line &&
                e.target.character <= query.column &&
                (e.target.endCharacter ?? e.target.character) >= query.column)
            .firstOrNull ??
        v.entries.first;
    v.selected = (path: initial.path, entry: initial);
    _revealReferenceRow();
  }

  Future<void> _rerunReferences(_ReferenceQuery item) async {
    final v = _references;
    final epoch = v.epoch;
    if (_findOpenDocumentByPath(item.path) == null &&
        !await File(item.path).exists()) {
      if (epoch == v.epoch) {
        _clearReferences();
        v.message = '源文件已移除';
        _revealReferenceView();
      }
      return;
    }
    if (epoch != v.epoch) return;
    if (_active?.path != item.path) {
      await _openFileByPath(item.path, openInModal: false);
    }
    final doc = _active;
    if (!mounted ||
        _disposing ||
        epoch != v.epoch ||
        doc == null ||
        doc.path != item.path) {
      return;
    }
    final offset = doc.doc.positionOffset(item.line, item.column).offsetUtf16;
    if (item.direction case final direction?) {
      final call = direction == HierarchyDirection.incoming ||
          direction == HierarchyDirection.outgoing;
      await _showCallHierarchy(
          sidebar: true,
          kind: call ? HierarchyKind.call : HierarchyKind.type,
          at: offset,
          direction: direction);
    } else {
      await _findInReferencesView(
          implementations: item.implementations, at: offset);
    }
  }

  Future<void> _pickReferenceHistory() async {
    final v = _references;
    if (v.history.isEmpty) {
      _revealReferenceView();
      return;
    }
    final epoch = v.epoch;
    await QuickInput.show(context,
        topInset: _quickAccessTopInset,
        position: _quickInputPosition,
        hint: '选择引用历史记录',
        items: [
          for (final item in v.history)
            QuickItem(
                label: item.word,
                description: _referenceDescription(item),
                onRun: () async {
                  if (epoch == v.epoch && v.history.contains(item)) {
                    await _rerunReferences(item);
                  }
                }),
        ]);
  }

  String _referencePath(String path) {
    final roots = _workspaceRoots;
    final root = containingWorkspaceRoot(roots, path);
    if (root == null) return path;
    final relative = p.relative(path, from: root);
    return roots.paths.length > 1
        ? p.join(roots.label(root), relative)
        : relative;
  }

  String _referenceDescription(_ReferenceQuery q) => '${switch (q.direction) {
        HierarchyDirection.incoming => '传入调用',
        HierarchyDirection.outgoing => '传出调用',
        HierarchyDirection.supertypes => '父类型',
        HierarchyDirection.subtypes => '子类型',
        null => q.implementations ? "实现" : "引用"
      }} · ${_referencePath(q.path)}:${q.line + 1}';

  void _revealReferenceRow() {
    final v = _references;
    final epoch = v.epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (epoch != v.epoch || !v.scroll.hasClients || v.selected == null) {
        return;
      }
      final index = v.rows().indexOf(v.selected!);
      if (index < 0) return;
      final position = v.scroll.position;
      final start = index * _ReferenceView.rowHeight;
      final end = start + _ReferenceView.rowHeight;
      if (start < position.pixels ||
          end > position.pixels + position.viewportDimension) {
        v.scroll.jumpTo((start - position.viewportDimension / 2)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble());
      }
    });
  }

  void _removeReference() {
    final v = _references;
    final row = v.selected;
    if (row == null) return;
    final index = v.entries.indexWhere(
        (e) => row.entry == null ? e.path == row.path : e == row.entry);
    if (index < 0) return;
    v.epoch++;
    v.entries.removeWhere(
        (e) => row.entry == null ? e.path == row.path : e == row.entry);
    v.discardPreviews();
    if (!v.hasResult) {
      _clearReferences();
      return;
    }
    final next = v.entries[math.min(index, v.entries.length - 1)];
    v.selected =
        (path: next.path, entry: v.collapsed.contains(next.path) ? null : next);
    _refreshReferenceView();
    _revealReferenceRow();
  }

  Future<void> _stepReference(int step) async {
    final v = _references;
    if (!v.hasResult) return;
    final selected = v.selected;
    final index = v.entries.indexWhere((e) => selected?.entry == null
        ? e.path == selected?.path
        : e == selected?.entry);
    final target = v.entries[(index + step) % v.entries.length];
    v.collapsed.remove(target.path);
    await _openReference(target);
  }

  Future<void> _openReference(DefinitionPeekEntry entry) async {
    final v = _references;
    final epoch = v.epoch;
    v.selected = (path: entry.path, entry: entry);
    _refreshReferenceView();
    _revealReferenceRow();
    final source = _active;
    final exists = await File(entry.path).exists();
    if (epoch != v.epoch ||
        v.selected?.entry != entry ||
        source == null ||
        !identical(source, _active)) {
      return;
    }
    if (!exists) {
      v.selected = (path: entry.path, entry: null);
      _removeReference();
      v.message = '目标文件已移除';
      _refreshReferenceView();
      return;
    }
    final opened = await _navigateToDefinition(
        source, source.selection.extentOffset, entry.target,
        selectRange: true,
        kind: v.query?.implementations == true
            ? LocationPeekKind.implementation
            : LocationPeekKind.references,
        referenceSymbol: entry.referenceSymbol,
        targetVersions: v.versions);
    if (epoch != v.epoch) return;
    if (!opened) {
      v.message = '位置已变化，请刷新';
    } else if (_active case final current?) {
      v.versions[_canonicalPath(entry.path)] =
          (id: current.id, version: current.doc.version, disk: null);
    }
    _refreshReferenceView();
  }

  Future<String?> _referenceText(DefinitionPeekEntry e) async {
    final v = _references;
    if (!_locationTargetIsCurrent(e.path, v.versions)) return null;
    if (v.previews[e] case final existing?) return existing;
    if (v.previews.length >= 128) {
      final first = v.previews.keys.first;
      v.previews.remove(first);
      v.pending.remove(first)?.complete(null);
    }
    final next = Completer<String?>();
    v.pending[e] = next;
    v.previews[e] = next.future;
    if (v.reading < 2) unawaited(_drainReferencePreviews());
    return next.future;
  }

  // Scrolling a large result set must not spawn an isolate per visible row.
  Future<void> _drainReferencePreviews() async {
    final v = _references;
    v.reading++;
    try {
      while (v.pending.isNotEmpty) {
        final entry = v.pending.keys.first;
        final next = v.pending.remove(entry)!;
        final epoch = v.epoch;
        final text = await _readReferenceText(entry, v.versions);
        next.complete(epoch == v.epoch ? text : null);
      }
    } finally {
      v.reading--;
    }
  }

  Future<String?> _readReferenceText(
      DefinitionPeekEntry e, _LocationVersions versions) async {
    try {
      final lines = await _loadDefinitionPeek(e, targetVersions: versions);
      final line =
          lines.where((l) => l.number == e.target.line + 1).firstOrNull;
      if (line == null) return null;
      var low = math.max(0, line.highlightStart - 21);
      var high = math.min(line.text.length, line.highlightEnd + 331);
      bool continuation(int index) =>
          index > 0 &&
          index < line.text.length &&
          line.text.codeUnitAt(index) & 0xfc00 == 0xdc00;
      if (continuation(low)) low--;
      // Match the start of the word crossing the 21-unit preview boundary.
      final word = RegExp(r'[\p{L}\p{N}_$]+', unicode: true);
      for (final match in word.allMatches(line.text)) {
        if (match.start >= low) break;
        if (match.end > low) {
          low = match.start;
          break;
        }
      }
      if (continuation(high)) high++;
      return '${line.number}, ${(line.targetCharacter ?? e.target.character) + 1}: ${line.text.substring(low, high)}';
    } on Exception {
      return null;
    }
  }

  Future<void> _copyReferences({bool all = false}) async {
    final v = _references;
    final row = v.selected;
    if (row == null) return;
    final epoch = v.epoch;
    final single = !all && row.entry != null;
    final buffer = StringBuffer();
    String? group;
    for (final e in v.entries.toList()) {
      if (!all && (single ? row.entry != e : row.path != e.path)) continue;
      final text = await _referenceText(e);
      if (epoch != v.epoch) return;
      if (text == null || buffer.length + text.length > 8 * 1024 * 1024) {
        v.message = text == null ? '位置已变化，请刷新' : '内容过长，请按文件复制';
        _refreshReferenceView();
        return;
      }
      if (single) {
        buffer.write(text);
      } else {
        if (group != e.path) {
          if (group != null) buffer.writeln();
          group = e.path;
          buffer.writeln(_referencePath(e.path));
        }
        buffer.writeln('  $text');
      }
    }
    if (v.entries.any((e) =>
        (all || (single ? row.entry == e : row.path == e.path)) &&
        !_locationTargetIsCurrent(e.path, v.versions))) {
      v.message = '位置已变化，请刷新';
      _refreshReferenceView();
      return;
    }
    if (all) buffer.writeln();
    if (buffer.isNotEmpty && epoch == v.epoch) {
      await Clipboard.setData(ClipboardData(text: buffer.toString()));
    }
  }

  Widget _buildReferenceView() {
    final v = _references;
    final rows = v.rows();
    final fileCount = rows.where((row) => row.entry == null).length;
    final colors = Theme.of(context).colorScheme;
    void run(String action) =>
        unawaited(_commands.execute('references-view.$action'));
    Widget button(String action, String title, IconData icon) => IconButton(
        tooltip: title,
        onPressed: () => run(action),
        icon: Icon(icon, size: 16),
        constraints: const BoxConstraints.tightFor(width: 26, height: 28),
        padding: EdgeInsets.zero);
    void select(_ReferenceRow row, {bool toggle = false}) {
      v.focus.requestFocus();
      v.selected = row;
      if (toggle && row.entry == null && !v.collapsed.remove(row.path)) {
        v.collapsed.add(row.path);
      }
      _refreshReferenceView();
    }

    void activate(_ReferenceRow row) {
      if (row.entry case final entry?) {
        unawaited(_openReference(entry));
      } else {
        select(row, toggle: true);
      }
    }

    Widget result(_ReferenceRow row) {
      final entry = row.entry;
      final label = _referencePath(row.path);
      return GestureDetector(
        key: ValueKey(row),
        onSecondaryTapDown: (details) async {
          select(row);
          final pt = details.globalPosition;
          final size = MediaQuery.sizeOf(context);
          final epoch = v.epoch;
          final action = await showMenu<String>(
              context: context,
              position: RelativeRect.fromLTRB(
                  pt.dx, pt.dy, size.width - pt.dx, size.height - pt.dy),
              items: [
                const PopupMenuItem(
                    value: 'removeReferenceItem', child: Text('移除')),
                const PopupMenuItem(value: 'copy', child: Text('复制')),
                if (entry == null)
                  const PopupMenuItem(value: 'copyPath', child: Text('复制路径')),
                const PopupMenuItem(value: 'copyAll', child: Text('复制全部')),
              ]);
          if (epoch == v.epoch && action != null) run(action);
        },
        child: InkWell(
            canRequestFocus: false,
            onTap: () => activate(row),
            child: ColoredBox(
                color: row == v.selected
                    ? colors.secondaryContainer
                    : Colors.transparent,
                child: Row(children: [
                  SizedBox(width: entry == null ? 4 : 22),
                  if (entry == null)
                    Icon(
                        v.collapsed.contains(row.path)
                            ? Icons.chevron_right
                            : Icons.expand_more,
                        size: 16),
                  Expanded(
                      child: entry == null
                          ? Text(label,
                              maxLines: 1, overflow: TextOverflow.ellipsis)
                          : FutureBuilder<String?>(
                              future: _referenceText(entry),
                              builder: (_, snapshot) => Text(
                                  snapshot.data ??
                                      '${entry.target.line + 1}, ${entry.target.character + 1}: …',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12)))),
                  if (row == v.selected)
                    button('removeReferenceItem', '移除', Icons.close),
                ]))),
      );
    }

    final tree = rows.isNotEmpty
        ? ListView.builder(
            controller: v.scroll,
            itemCount: rows.length,
            itemExtent: _ReferenceView.rowHeight,
            itemBuilder: (_, i) => result(rows[i]))
        : ListView(children: [
            if (v.message == null && v.request == null)
              Text(v.history.isEmpty ? '尚未查找引用' : '历史记录'),
            if (v.request == null)
              for (final item in v.history)
                GestureDetector(
                    onSecondaryTapDown: (details) async {
                      final point = details.globalPosition;
                      final size = MediaQuery.sizeOf(context);
                      final selected = await showMenu<bool>(
                          context: context,
                          position: RelativeRect.fromLTRB(point.dx, point.dy,
                              size.width - point.dx, size.height - point.dy),
                          items: const [
                            PopupMenuItem(value: true, child: Text('重新查找'))
                          ]);
                      if (selected == true &&
                          mounted &&
                          v.history.contains(item)) {
                        await _commands.execute('references-view.refind',
                            arguments: item);
                      }
                    },
                    child: ListTile(
                        dense: true,
                        title: Text(item.word),
                        subtitle: Text(_referenceDescription(item)),
                        onTap: () => _commands.execute(
                            '_references-view.showHistoryItem',
                            arguments: item),
                        trailing: IconButton(
                            tooltip: '重新查找',
                            icon: const Icon(Icons.refresh, size: 16),
                            onPressed: () => _commands.execute(
                                'references-view.refind',
                                arguments: item)))),
          ]);
    return Focus(
        key: const ValueKey('references-view.tree'),
        focusNode: v.focus,
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.escape && v.request != null) {
            _clearReferences();
          } else if (rows.isEmpty) {
            return KeyEventResult.ignored;
          } else if (key == LogicalKeyboardKey.arrowDown ||
              key == LogicalKeyboardKey.arrowUp) {
            final index = v.selected == null ? -1 : rows.indexOf(v.selected!);
            select(rows[(index + (key == LogicalKeyboardKey.arrowDown ? 1 : -1))
                .clamp(0, rows.length - 1)]);
            _revealReferenceRow();
          } else if (key == LogicalKeyboardKey.enter && v.selected != null) {
            activate(v.selected!);
          } else if (key == LogicalKeyboardKey.delete) {
            run('removeReferenceItem');
          } else if (key == LogicalKeyboardKey.keyC &&
              (HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed)) {
            run('copy');
          } else {
            return _handleCommandChord(event, permittedCommands: const {
              'references-view.next',
              'references-view.prev'
            });
          }
          return KeyEventResult.handled;
        },
        child: Material(
            color: colors.surface,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(v.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (v.query != null && v.request == null)
                      button('refresh', '刷新', Icons.refresh),
                    if (v.history.isNotEmpty)
                      button('pickFromHistory', '历史记录', Icons.history),
                    if (v.request != null || v.query != null)
                      button('clear', v.request != null ? '取消' : '清除结果',
                          Icons.clear_all)
                    else if (v.history.isNotEmpty)
                      button('clearHistory', '清除历史记录',
                          Icons.delete_sweep_outlined),
                    IconButton(
                        tooltip: '隐藏引用',
                        onPressed: () {
                          v.visible = false;
                          _refreshReferenceView();
                        },
                        icon: const Icon(Icons.close, size: 16)),
                  ]),
                  if (v.request != null) const LinearProgressIndicator(),
                  if (v.query case final q?)
                    Text(
                        '${q.word} · ${v.entries.length} 处${v.title} · $fileCount 个文件',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  if (v.message case final message?) Text(message),
                  Expanded(child: tree),
                ])));
  }
}
