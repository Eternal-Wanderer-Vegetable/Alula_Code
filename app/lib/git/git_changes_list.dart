import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'git_change_view.dart';
import 'git_cli.dart';
import 'git_decorations.dart';
import 'git_resource.dart';

typedef _GitRow = ({GitChangeItem item, GitChangeGroup group});
typedef _GitIdentity = ({String path, GitChangeGroup group, bool folder});

extension on _GitRow {
  GitStatusEntry get entry => item.file!;
  bool get folder => item.folder;
  _GitIdentity get id => (path: item.path, group: group, folder: folder);
  String get collapseKey => GitChangeView.key(group, item.path);
  bool get staged => group == GitChangeGroup.staged;
}

typedef GitFileTarget = ({GitStatusEntry entry, GitChangeGroup group});
typedef GitFileSelection = ({
  String root,
  List<GitFileTarget> targets,
  bool preserveFocus,
  bool selected,
});

String? gitRevealCommand(TargetPlatform platform) => switch (platform) {
      TargetPlatform.windows => 'git.revealFileInOS.windows',
      TargetPlatform.macOS => 'git.revealFileInOS.mac',
      TargetPlatform.linux => 'git.revealFileInOS.linux',
      _ => null,
    };

/// Basic SCM resource navigation. Hover never changes the keyboard target.
class GitChangesList extends StatefulWidget {
  const GitChangesList({
    super.key,
    required this.entries,
    this.untracked = GitUntrackedMode.mixed,
    this.alwaysShowStaged = false,
    this.repository = '',
    this.tree = false,
    this.decorationColors = const {},
    this.decorations = true,
    this.compact = true,
    this.sort = GitChangeSort.path,
    this.collapsed = const {},
    this.onCollapsed,
    this.onCollapseAll,
    this.onMultiDiff,
    this.onFileAction,
    this.onFileSelection,
    this.onIndexAction,
    this.batchRevision = 0,
    this.showInlineOpen = true,
    this.openDiffOnClick = true,
    this.linkedWorktree = false,
    this.submodules = const {},
    this.onOpenSubmodule,
    required this.onOpen,
    required this.onStage,
    required this.onUnstage,
  });

  final Future<void> Function(String, GitFileSelection)? onFileAction;
  final ValueChanged<GitFileSelection?>? onFileSelection;
  final Future<void> Function(String, GitFileSelection?)? onIndexAction;
  final int batchRevision;
  final bool showInlineOpen;
  final bool openDiffOnClick;
  final bool linkedWorktree;
  final Map<String, String> submodules;
  final Future<void> Function(String path)? onOpenSubmodule;

  static GitFileSelection? focusedSelection() {
    final state = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<_GitChangesListState>();
    if (state == null || !state.mounted || !state._focus.hasFocus) return null;
    final row = state._rows.where((r) => r.id == state._focused).firstOrNull;
    return row == null || row.folder ? null : state._selection(row);
  }

  final List<GitStatusEntry> entries;
  final GitUntrackedMode untracked;
  final bool alwaysShowStaged;
  final String repository;
  final bool tree;
  final Map<String, int?> decorationColors;
  final bool decorations;
  final bool compact;
  final GitChangeSort sort;
  final Set<String> collapsed;
  final ValueChanged<Set<String>>? onCollapsed;
  final ValueChanged<GitChangeGroup>? onCollapseAll;
  final void Function(GitChangeGroup group, String? path)? onMultiDiff;
  final Future<void> Function(GitStatusEntry entry,
      {required bool preserveFocus, required bool staged}) onOpen;
  final Future<void> Function(String path) onStage;
  final Future<void> Function(String path) onUnstage;

  @override
  State<GitChangesList> createState() => _GitChangesListState();
}

// The header positions and visible rows share one layout for hit testing,
// keyboard reveal, selection and ListView child identity.
class _GitLayout {
  _GitLayout(GitChangesList view, Set<String> collapsed) {
    final buckets = <GitChangeGroup, List<GitStatusEntry>>{};
    for (final entry in view.entries) {
      for (final group in entry.groups(view.untracked)) {
        (buckets[group] ??= []).add(entry);
      }
    }
    for (final group in GitChangeGroup.values) {
      final members = buckets[group] ?? const <GitStatusEntry>[];
      if (members.isEmpty &&
          group != GitChangeGroup.workingTree &&
          !(group == GitChangeGroup.staged && view.alwaysShowStaged)) {
        continue;
      }
      headers[items.length] = (group: group, count: members.length);
      items.add(null);
      for (final entry in members) {
        final path = entry.path;
        byPath[path] = byPath.containsKey(path) ? null : group;
        if (view.tree) files.add((path: path, group: group, folder: false));
      }
      if (collapsed.contains(GitChangeView.key(group))) continue;
      final visible = view.tree
          ? gitChangeTree(members,
              compact: view.compact,
              collapsed: (path) =>
                  collapsed.contains(GitChangeView.key(group, path)))
          : gitChangeList(members, group, view.sort);
      for (final item in visible) {
        final row = (item: item, group: group);
        positions[row.id] = items.length;
        items.add(row);
        rows.add(row);
      }
    }
  }

  final headers = <int, ({GitChangeGroup group, int count})>{};
  final items = <_GitRow?>[];
  final rows = <_GitRow>[];
  final positions = <_GitIdentity, int>{};
  final files = <_GitIdentity>{};
  // A null group means the path belongs to more than one side, even if
  // one of those groups is currently collapsed.
  final byPath = <String, GitChangeGroup?>{};
}

class _GitChangesListState extends State<GitChangesList> {
  static const _rowHeight = 48.0;
  static const _headerHeight = 24.0;
  final _focus = FocusNode(debugLabel: 'git-changes-list');
  final _scroll = ScrollController();
  final _viewportKey = GlobalKey();
  _GitIdentity? _focused;
  final Set<_GitIdentity> _selected = {};
  _GitIdentity? _anchor;
  LogicalKeyboardKey? _contextMenuKeyDown;
  bool _contextMenuOpen = false;
  bool _ignoring = false;
  final Set<VoidCallback> _openMenuInvalidators = {};
  late Set<String> _collapsed = widget.collapsed;
  late _GitLayout _layout = _rowsFor(widget);
  List<_GitRow> get _rows => _layout.rows;
  _GitLayout _rowsFor(GitChangesList view) => _GitLayout(view, _collapsed);

  double? _focusOffset(_GitLayout layout, _GitIdentity? focus) {
    final item = layout.positions[focus];
    if (item == null) return null;
    final headers = layout.headers.keys.where((i) => i < item).length;
    return (item - headers) * _rowHeight + headers * _headerHeight;
  }

  _GitIdentity _identity(_GitRow row) => row.id;

  void _toggle(String key, {_GitRow? folder, GitChangeGroup? header}) {
    final next = {..._collapsed};
    if (!next.remove(key)) next.add(key);
    setState(() {
      _collapsed = GitChangeView.bounded(next.toList().reversed);
      _layout = _rowsFor(widget);
      if (header != null && next.contains(key)) {
        _selected.removeWhere((id) => id.group == header);
        if (_focused?.group == header) _focused = null;
        if (_anchor?.group == header) _anchor = null;
      }
      if (folder != null) _focused = folder.id;
      _selected
          .removeWhere((id) => id.folder && !_layout.positions.containsKey(id));
      if (!_layout.positions.containsKey(_anchor)) _anchor = null;
      for (final invalidate in _openMenuInvalidators.toList()) {
        invalidate();
      }
    });
    widget.onCollapsed?.call(_collapsed);
    if (folder != null) _select(folder, focusList: true, updateAnchor: false);
  }

  @override
  void didUpdateWidget(covariant GitChangesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = _layout;
    final previousOffset = _focusOffset(previous, _focused);
    final switched = widget.repository != oldWidget.repository;
    final changedCollapse = widget.collapsed != oldWidget.collapsed;
    if (switched || changedCollapse) _collapsed = widget.collapsed;
    if (switched ||
        changedCollapse ||
        widget.tree != oldWidget.tree ||
        widget.compact != oldWidget.compact ||
        widget.sort != oldWidget.sort ||
        widget.entries != oldWidget.entries ||
        widget.untracked != oldWidget.untracked ||
        widget.alwaysShowStaged != oldWidget.alwaysShowStaged) {
      _layout = _rowsFor(widget);
    }
    for (final invalidate in _openMenuInvalidators.toList()) {
      invalidate();
    }
    _GitIdentity? retained(_GitIdentity? identity) {
      if (identity == null || switched) return null;
      if (_layout.positions.containsKey(identity)) return identity;
      if (identity.folder) return null;
      if (_layout.files.contains(identity)) return identity;
      // Follow a single file through stage/unstage or regrouping. A conflict
      // or a vanished half of a mixed path must never select another side.
      final path = identity.path;
      final group = _layout.byPath[path];
      if (previous.byPath[path] != identity.group ||
          group == null ||
          group == GitChangeGroup.merge ||
          identity.group == GitChangeGroup.merge) {
        return null;
      }
      final moved = (path: path, group: group, folder: false);
      return _layout.positions.containsKey(moved) ||
              _layout.files.contains(moved)
          ? moved
          : null;
    }

    final oldFocus = _focused;
    _focused = retained(oldFocus);
    if (!switched &&
        widget.tree &&
        oldFocus != null &&
        !_layout.positions.containsKey(_focused)) {
      // A collapsed parent is the visible keyboard target. Never give
      // focus to an unrelated sibling that took over the old index.
      final group = _focused?.group ?? oldFocus.group;
      final path = oldFocus.path;
      final hidden = _focused != null;
      _focused = null;
      if (oldFocus.folder || hidden) {
        for (final row in _rows) {
          if (row.folder &&
              row.group == group &&
              (path.startsWith('${row.item.path}/') ||
                  (oldFocus.folder && row.item.path.startsWith('$path/')))) {
            _focused = row.id;
          }
        }
      }
    }
    _anchor = retained(_anchor);
    if (!_layout.positions.containsKey(_anchor)) _anchor = null;
    // On a bulk write keep the surviving resource identities only. A new
    // index row must not inherit the selection of the old worktree row.
    final batch = oldWidget.batchRevision != widget.batchRevision;
    final selected = _selected
        .map((id) => batch && retained(id) != id ? null : retained(id))
        .whereType<_GitIdentity>()
        .toSet();
    _selected
      ..clear()
      ..addAll(selected);
    if (_focused != null &&
        _focus.hasFocus &&
        previousOffset != _focusOffset(_layout, _focused)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealSelection();
      });
    }
  }

  bool get _hasAlt => HardwareKeyboard.instance.isAltPressed;

  bool get _hasToggleModifier => switch (Theme.of(context).platform) {
        TargetPlatform.macOS => HardwareKeyboard.instance.isMetaPressed,
        _ => HardwareKeyboard.instance.isControlPressed,
      };

  bool get _hasUnsupportedModifiers =>
      _hasAlt ||
      (Theme.of(context).platform == TargetPlatform.macOS
          ? HardwareKeyboard.instance.isControlPressed
          : HardwareKeyboard.instance.isMetaPressed);

  bool get _hasModifiers =>
      _hasAlt ||
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed ||
      HardwareKeyboard.instance.isShiftPressed;

  void _select(
    _GitRow row, {
    bool focusList = false,
    bool select = false,
    bool preserveSelection = false,
    bool updateAnchor = true,
  }) {
    final identity = _identity(row);
    final selectedChanged = select &&
        (!_selected.contains(identity) ||
            (!preserveSelection && _selected.length != 1));
    if (_focused != identity ||
        selectedChanged ||
        (updateAnchor && _anchor != identity)) {
      setState(() {
        _focused = identity;
        if (select) {
          if (!preserveSelection) {
            _selected
              ..clear()
              ..add(identity);
          } else {
            _selected.add(identity);
          }
        }
        if (updateAnchor) _anchor = identity;
      });
    }
    if (focusList) _focus.requestFocus();
    _revealSelection();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealSelection();
    });
  }

  void _onModifiedTap(_GitRow row) {
    final rows = _rows;
    final identity = _identity(row);
    final index =
        rows.indexWhere((candidate) => _identity(candidate) == identity);
    final currentFocus = _focused;
    if (index < 0) return;
    if (HardwareKeyboard.instance.isShiftPressed) {
      final anchor = _anchor ?? currentFocus ?? identity;
      final anchorIndex =
          rows.indexWhere((candidate) => _identity(candidate) == anchor);
      final low = anchorIndex < 0
          ? index
          : anchorIndex < index
              ? anchorIndex
              : index;
      final high = anchorIndex < 0
          ? index
          : anchorIndex > index
              ? anchorIndex
              : index;
      final next = rows.skip(low).take(high - low + 1).map(_identity).toSet();
      final runStart = anchorIndex < 0 ? index : anchorIndex;
      var runLow = runStart;
      var runHigh = runStart;
      // Resource headers break a contiguous run in the reference tree.
      while (runLow > 0 &&
          rows[runLow - 1].group == rows[runLow].group &&
          _selected.contains(_identity(rows[runLow - 1]))) {
        runLow--;
      }
      while (runHigh + 1 < rows.length &&
          rows[runHigh + 1].group == rows[runHigh].group &&
          _selected.contains(_identity(rows[runHigh + 1]))) {
        runHigh++;
      }
      setState(() {
        for (var i = runLow; i <= runHigh; i++) {
          _selected.remove(_identity(rows[i]));
        }
        _selected.addAll(next);
        _focused = identity;
        _anchor = anchor;
      });
    } else if (_hasToggleModifier) {
      setState(() {
        _focused = identity;
        _anchor = identity;
        if (!_selected.add(identity)) _selected.remove(identity);
      });
    } else {
      _select(row, select: true);
      return;
    }
    widget.onFileSelection?.call(_selection(row, selectionOnly: true));
    if (!_focus.hasFocus) _focus.requestFocus();
    _revealSelection();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealSelection();
    });
  }

  void _revealSelection() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final top = _focusOffset(_layout, _focused);
    if (top == null) return;
    final position = _scroll.position;
    final bottom = top + _rowHeight;
    final target = top < position.pixels
        ? top
        : bottom > position.pixels + position.viewportDimension
            ? bottom - position.viewportDimension
            : position.pixels;
    _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
  }

  // A command on a selected resource receives the selection in selection
  // order. A right click outside that set only targets the clicked row.
  GitFileSelection _selection(_GitRow row,
      {bool preserveFocus = true, bool selectionOnly = false}) {
    final targets = <GitFileTarget>[];
    final folders = <(String, GitChangeGroup)>{};
    for (final id
        in selectionOnly || _selected.contains(row.id) ? _selected : {row.id}) {
      final index = _layout.positions[id];
      if (index == null) continue;
      if (id.folder) {
        folders.add((id.path, id.group));
      } else {
        targets.add((entry: _layout.items[index]!.entry, group: id.group));
      }
    }
    // Expand selected directories once, including their collapsed children.
    if (folders.isNotEmpty) {
      for (final entry in widget.entries) {
        for (final group in entry.groups(widget.untracked)) {
          var directory = p.posix.dirname(entry.path);
          while (directory != '.' && directory != '/') {
            if (folders.contains((directory, group))) {
              targets.add((entry: entry, group: group));
              break;
            }
            directory = p.posix.dirname(directory);
          }
        }
      }
    }
    return (
      root: widget.repository,
      targets: targets,
      preserveFocus: preserveFocus,
      selected: _selected.contains(row.id)
    );
  }

  Future<void> _fileAction(String command, _GitRow row,
      {bool preserveFocus = true}) async {
    final run = widget.onFileAction;
    if (run == null) return;
    _select(row, focusList: true, updateAnchor: false);
    await run(command, _selection(row, preserveFocus: preserveFocus));
  }

  Future<void> _activate(_GitRow row, {required bool preserveFocus}) {
    if (!widget.openDiffOnClick && widget.onFileAction != null) {
      return _fileAction('git.openFile', row, preserveFocus: preserveFocus);
    }
    return widget.onOpen(row.entry,
        staged: row.staged, preserveFocus: preserveFocus);
  }

  Future<void> _open(_GitRow row, {required bool preserveFocus}) {
    widget.onFileSelection?.call(null);
    _select(row, focusList: !_focus.hasFocus, select: true);
    return _activate(row, preserveFocus: preserveFocus);
  }

  bool _isListNavigationKey(LogicalKeyboardKey key) =>
      (widget.tree &&
          (key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowRight)) ||
      key == LogicalKeyboardKey.arrowUp ||
      key == LogicalKeyboardKey.arrowDown ||
      key == LogicalKeyboardKey.home ||
      key == LogicalKeyboardKey.end ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.space;

  bool _isContextMenuKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.contextMenu ||
      (key == LogicalKeyboardKey.f10 &&
          (HardwareKeyboard.instance.isShiftPressed ||
              _contextMenuKeyDown == LogicalKeyboardKey.f10));

  Future<void> _showContextMenu(_GitRow row, Offset globalPosition) async {
    if (!mounted ||
        row.folder ||
        _contextMenuOpen ||
        !_rows.any((candidate) => _identity(candidate) == _identity(row))) {
      return;
    }
    final identity = _identity(row);
    final entry = row.entry;
    final origin = entry.origPath;
    var targetInvalidated = false;
    final selection = widget.onIndexAction == null ? null : _selection(row);
    final revision = widget.batchRevision;
    final multiple = selection != null && selection.targets.length > 1;
    final repository = widget.repository;
    final presentation = (widget.tree, widget.sort, widget.compact);
    void invalidateTargetOnRefresh() {
      final index = _layout.positions[identity];
      final candidate = index == null ? null : _layout.items[index]?.entry;
      if (widget.repository != repository ||
          presentation != (widget.tree, widget.sort, widget.compact) ||
          candidate == null ||
          candidate.origPath != origin ||
          candidate.x != entry.x ||
          candidate.y != entry.y) {
        targetInvalidated = true;
      }
    }

    _openMenuInvalidators.add(invalidateTargetOnRefresh);
    var ownsVisibleMenu = true;
    setState(() => _contextMenuOpen = true);
    try {
      final overlay = Navigator.of(context).overlay!.context.findRenderObject()
          as RenderBox;
      final localPosition = overlay.globalToLocal(globalPosition);
      final selected = await showMenu<String>(
        context: context,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(localPosition.dx, localPosition.dy, 0, 0),
          Offset.zero & overlay.size,
        ),
        items: [
          if (widget.onFileAction != null)
            const PopupMenuItem(
                value: 'git.openFile',
                key: ValueKey('scm-context-open-file'),
                child: Text('打开文件')),
          const PopupMenuItem(
              value: 'open',
              key: ValueKey('scm-context-open'),
              child: Text('打开差异')),
          if (widget.onFileAction != null)
            const PopupMenuItem(
                value: 'git.openHEADFile',
                key: ValueKey('scm-context-head'),
                child: Text('打开 HEAD 版本')),
          if (widget.onFileAction != null &&
              widget.linkedWorktree &&
              row.group != GitChangeGroup.untracked &&
              row.group != GitChangeGroup.merge)
            const PopupMenuItem(
                value: 'git.compareWithWorkspace',
                key: ValueKey('scm-context-workspace'),
                child: Text('与工作区比较')),
          if (widget.onFileAction != null &&
              row.group != GitChangeGroup.untracked) ...[
            if (gitRevealCommand(Theme.of(context).platform)
                case final String command)
              PopupMenuItem(
                  value: command,
                  key: const ValueKey('scm-context-system'),
                  child: Text(switch (Theme.of(context).platform) {
                    TargetPlatform.windows => '在文件资源管理器中显示',
                    TargetPlatform.macOS => '在访达中显示',
                    _ => '打开所在文件夹',
                  })),
            const PopupMenuItem(
                value: 'git.revealInExplorer',
                key: ValueKey('scm-context-explorer'),
                child: Text('在资源管理器中显示')),
          ],
          if (_canDiscard(row))
            PopupMenuItem(
              value: 'discard',
              key: const ValueKey('scm-context-discard'),
              child: Text(multiple ? '放弃所选更改' : '放弃更改'),
            ),
          if (row.staged)
            PopupMenuItem(
              value: 'unstage',
              key: const ValueKey('scm-context-unstage'),
              child: Text(multiple ? '取消暂存所选更改' : '取消暂存此文件'),
            )
          else if (!entry.isIgnored)
            PopupMenuItem(
              value: 'stage',
              key: const ValueKey('scm-context-stage'),
              child: Text(multiple ? '暂存所选更改' : '暂存此文件'),
            ),
          if (_canIgnore(row)) _ignoreMenuItem(row),
        ],
      );
      ownsVisibleMenu = false;
      if (mounted) setState(() => _contextMenuOpen = false);
      if (!mounted || selected == null || targetInvalidated) return;
      final current = _rows.where((candidate) =>
          !candidate.folder &&
          candidate.item.path == identity.path &&
          candidate.group == identity.group &&
          candidate.entry.origPath == origin);
      if (current.length != 1) return;
      final target = current.single;
      if (selected == 'git.ignore') {
        _openMenuInvalidators.remove(invalidateTargetOnRefresh);
        if (selection != null && revision == widget.batchRevision) {
          await _runIgnore(target, selection);
        }
      } else if (selected == 'discard' && _canDiscard(target)) {
        _openMenuInvalidators.remove(invalidateTargetOnRefresh);
        await widget.onIndexAction!('git.clean', selection);
      } else if (selected == 'open' || selected.startsWith('git.')) {
        _focus.requestFocus();
        await Future<void>.value();
        if (!mounted || targetInvalidated) return;
        FocusManager.instance.applyFocusChangesIfNeeded();
        _openMenuInvalidators.remove(invalidateTargetOnRefresh);
        if (selected == 'open' && widget.onFileAction != null) {
          await _fileAction('git.openChange', target, preserveFocus: false);
        } else if (selected == 'git.openHEADFile' ||
            selected == 'git.compareWithWorkspace') {
          await widget.onFileAction!(selected, (
            root: widget.repository,
            targets: [(entry: target.entry, group: target.group)],
            selected: false,
            preserveFocus: false,
          ));
        } else if (selected == 'open') {
          await widget.onOpen(target.entry,
              staged: target.staged, preserveFocus: false);
        } else {
          await _fileAction(selected, target);
        }
      } else if (selected == (target.staged ? 'unstage' : 'stage')) {
        _openMenuInvalidators.remove(invalidateTargetOnRefresh);
        await _runAction(target, selection);
      }
    } finally {
      _openMenuInvalidators.remove(invalidateTargetOnRefresh);
      if (mounted && ownsVisibleMenu) {
        setState(() => _contextMenuOpen = false);
      }
    }
  }

  void _openKeyboardContextMenu() {
    final rows = _rows;
    final index = rows.indexWhere((row) => _identity(row) == _focused);
    if (index < 0 || _contextMenuOpen || rows[index].folder) return;
    final row = rows[index];
    final identity = _identity(row);
    final top = _focusOffset(_layout, _focused);
    if (top == null) return;
    _revealSelection();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_focus.hasFocus ||
          !_scroll.hasClients ||
          _focused != identity ||
          !_rows.any((candidate) =>
              _identity(candidate) == identity &&
              candidate.entry.x == row.entry.x &&
              candidate.entry.y == row.entry.y &&
              candidate.entry.origPath == row.entry.origPath)) {
        return;
      }
      final currentTop = _focusOffset(_layout, identity);
      if (currentTop == null) return;
      _revealSelection();
      final renderObject = _viewportKey.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.attached) return;
      final position = renderObject.localToGlobal(Offset(
          8,
          (currentTop - _scroll.offset + _rowHeight / 2)
              .clamp(0.0, renderObject.size.height)));
      unawaited(_showContextMenu(row, position));
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (_isContextMenuKey(key)) {
      if (event is KeyDownEvent) {
        _contextMenuKeyDown = key;
        return KeyEventResult.handled;
      }
      if (event is KeyRepeatEvent) return KeyEventResult.handled;
      if (event is KeyUpEvent) {
        final shouldOpen = _contextMenuKeyDown == key;
        _contextMenuKeyDown = null;
        if (shouldOpen) _openKeyboardContextMenu();
        return KeyEventResult.handled;
      }
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final toggleModifier = _hasToggleModifier;
    if (_hasAlt || _hasUnsupportedModifiers) {
      return _isListNavigationKey(key) ||
              (toggleModifier && key == LogicalKeyboardKey.keyA)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    final rows = _rows;
    if (rows.isEmpty) return KeyEventResult.ignored;
    final index = rows.indexWhere((row) => _identity(row) == _focused);
    if ((HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed) &&
        key != LogicalKeyboardKey.keyA) {
      return _isListNavigationKey(key)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed &&
        key != LogicalKeyboardKey.arrowUp &&
        key != LogicalKeyboardKey.arrowDown) {
      return _isListNavigationKey(key)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (widget.tree &&
        index >= 0 &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight)) {
      final row = rows[index];
      final right = key == LogicalKeyboardKey.arrowRight;
      if (row.folder && _collapsed.contains(row.collapseKey) == right) {
        _toggle(row.collapseKey, folder: row);
      } else if (right && row.folder && index + 1 < rows.length) {
        _select(rows[index + 1], focusList: true);
      } else if (!right && row.item.parent != null) {
        final parent = _layout.positions[(
          path: row.item.parent!,
          group: row.group,
          folder: true
        )];
        if (parent != null) {
          _select(_layout.items[parent]!, focusList: true, updateAnchor: false);
        }
      }
      return KeyEventResult.handled;
    }
    if (toggleModifier && key == LogicalKeyboardKey.keyA) {
      if (event is KeyDownEvent) {
        setState(() {
          _selected
            ..clear()
            ..addAll(rows.map(_identity));
        });
        widget.onFileSelection
            ?.call(_selection(rows.first, selectionOnly: true));
        if (rows.length == 1 && !rows.single.folder) {
          final only = rows.single;
          unawaited(_activate(only, preserveFocus: true));
        }
      }
      return KeyEventResult.handled;
    }
    final shift = HardwareKeyboard.instance.isShiftPressed;
    int next;
    if (key == LogicalKeyboardKey.arrowDown) {
      next = index < 0 ? 0 : (index + 1).clamp(0, rows.length - 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      next = index < 0 ? 0 : (index - 1).clamp(0, rows.length - 1);
    } else if (!shift && key == LogicalKeyboardKey.home) {
      next = 0;
    } else if (!shift && key == LogicalKeyboardKey.end) {
      next = rows.length - 1;
    } else if (!shift &&
        (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space)) {
      if (index < 0) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        final row = rows[index];
        if (row.folder) {
          _toggle(row.collapseKey, folder: row);
        } else {
          unawaited(_open(row, preserveFocus: key == LogicalKeyboardKey.space));
        }
      }
      return KeyEventResult.handled;
    } else {
      return KeyEventResult.ignored;
    }
    if (shift &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      if (next == index) return KeyEventResult.handled;
      final destination = _identity(rows[next]);
      final previous = index < 0 ? null : _identity(rows[index]);
      var preview = false;
      setState(() {
        _focused = destination;
        if (_selected.contains(destination)) {
          if (previous != null) _selected.remove(previous);
        } else {
          _selected.add(destination);
        }
        preview = _selected.length == 1 && !rows[next].folder;
      });
      widget.onFileSelection?.call(_selection(rows[next], selectionOnly: true));
      if (preview) {
        unawaited(_activate(rows[next], preserveFocus: true));
      }
      _focus.requestFocus();
      _revealSelection();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealSelection();
      });
    } else {
      _select(rows[next], focusList: true);
    }
    return KeyEventResult.handled;
  }

  Future<void> _runAction(_GitRow row, [GitFileSelection? selection]) async {
    final index = _layout.positions[row.id];
    if (!mounted || index == null || _layout.items[index] != row) {
      return;
    }
    final run = widget.onIndexAction;
    if (run != null) {
      _select(row, focusList: true, updateAnchor: false);
      await run(row.staged ? 'git.unstage' : 'git.stage',
          selection ?? _selection(row));
    } else if (row.staged) {
      await widget.onUnstage(row.entry.path);
    } else {
      await widget.onStage(row.entry.path);
    }
  }

  bool _canDiscard(_GitRow row) =>
      widget.onIndexAction != null &&
      (row.group == GitChangeGroup.workingTree ||
          row.group == GitChangeGroup.untracked) &&
      (row.folder || row.entry.hasUnstagedChanges || row.entry.isUntracked);

  bool _canIgnore(_GitRow row) =>
      widget.onIndexAction != null &&
      (row.group == GitChangeGroup.workingTree ||
          row.group == GitChangeGroup.untracked);

  PopupMenuItem<String> _ignoreMenuItem(_GitRow row) => PopupMenuItem(
      value: 'git.ignore',
      key: ValueKey(row.folder ? 'scm-folder-ignore' : 'scm-context-ignore'),
      enabled: !_ignoring,
      child: const Text('添加到 .gitignore'));

  // A refresh can rebuild every row while the menu is open. Recheck the
  // ordered targets, including the hidden descendants of collapsed folders.
  bool _sameIgnoreTargets(GitFileSelection before, GitFileSelection now) {
    if (before.root != now.root ||
        before.selected != now.selected ||
        before.targets.length != now.targets.length) {
      return false;
    }
    for (var i = 0; i < before.targets.length; i++) {
      final a = before.targets[i];
      final b = now.targets[i];
      if (a.group != b.group ||
          a.entry.path != b.entry.path ||
          a.entry.origPath != b.entry.origPath ||
          a.entry.x != b.entry.x ||
          a.entry.y != b.entry.y) {
        return false;
      }
    }
    return true;
  }

  Future<void> _runIgnore(_GitRow row, GitFileSelection selection) async {
    if (_ignoring ||
        !_canIgnore(row) ||
        selection.targets.isEmpty ||
        !_layout.positions.containsKey(row.id)) {
      return;
    }
    final current = _selection(row);
    if (!_sameIgnoreTargets(selection, current)) return;
    _ignoring = true;
    try {
      await widget.onIndexAction!('git.ignore', current);
    } finally {
      _ignoring = false;
    }
  }

  String _discardLabel(String command) => switch (command) {
        'git.cleanAllUntracked' => '删除所有未跟踪的文件',
        'git.cleanAllTracked' => '放弃所有已跟踪的更改',
        _ => '放弃所有更改',
      };

  Widget _discardButton(_GitRow row) => IconButton(
      style:
          IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      key: ValueKey('git-discard-${row.item.path}'),
      tooltip: '放弃更改',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      icon: const Icon(Icons.undo, size: 15),
      onPressed: () =>
          unawaited(widget.onIndexAction!('git.clean', _selection(row))));

  Future<void> _folderDiscardMenu(_GitRow row, Offset point) async {
    if (_contextMenuOpen || !_canDiscard(row)) return;
    final selection = _selection(row);
    final snapshot = (_layout, widget.batchRevision);
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    _contextMenuOpen = true;
    final String? chosen;
    try {
      chosen = await showMenu<String>(
          context: context,
          position: RelativeRect.fromRect(
              overlay.globalToLocal(point) & Size.zero,
              Offset.zero & overlay.size),
          items: [
            const PopupMenuItem(
                value: 'git.clean',
                key: ValueKey('scm-folder-discard'),
                child: Text('放弃更改')),
            if (_canIgnore(row)) _ignoreMenuItem(row),
          ]);
    } finally {
      _contextMenuOpen = false;
    }
    if (!mounted || snapshot.$2 != widget.batchRevision) return;
    if (chosen == 'git.ignore') {
      await _runIgnore(row, selection);
    } else if (chosen == 'git.clean' &&
        snapshot.$1 == _layout &&
        _canDiscard(row)) {
      await widget.onIndexAction!('git.clean', selection);
    }
  }

  Widget _tile(_GitRow row) {
    final left = 14.0 + 10 * row.item.depth.clamp(0, 6);
    if (row.folder) {
      final folded = _collapsed.contains(row.collapseKey);
      final selected = _selected.contains(row.id);
      return Semantics(
        selected: selected,
        expanded: !folded,
        child: InkWell(
          key: ValueKey('git-folder-${row.group.rowKey}-${row.item.path}'),
          onSecondaryTapDown: !_canDiscard(row)
              ? null
              : (details) =>
                  unawaited(_folderDiscardMenu(row, details.globalPosition)),
          onFocusChange: (focused) {
            if (focused) _select(row, updateAnchor: false);
          },
          onTap: () {
            if (_hasUnsupportedModifiers) return;
            if (_hasToggleModifier ||
                HardwareKeyboard.instance.isShiftPressed) {
              _onModifiedTap(row);
              return;
            }
            _select(row, select: true, focusList: true);
            _toggle(row.collapseKey, folder: row);
          },
          child: Container(
            color: selected ? const Color(0xFF29343F) : null,
            padding: EdgeInsets.only(left: left - 4, right: 4),
            child: Row(children: [
              Icon(folded ? Icons.chevron_right : Icons.expand_more, size: 16),
              const SizedBox(width: 4),
              Expanded(
                  child: Tooltip(
                      message: row.item.path,
                      child: Text(row.item.label.replaceAll('/', p.separator),
                          style: const TextStyle(fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis))),
              if (_canDiscard(row)) _discardButton(row),
            ]),
          ),
        ),
      );
    }
    final entry = row.entry;
    final name = p.posix.basename(entry.path);
    final submodule = widget.submodules[entry.path];
    final folder = p.posix.dirname(entry.path);
    final origin = entry.origPath;
    final detail = origin != null && (row.staged || entry.y == 'R')
        ? '$origin → ${entry.path}'
        : widget.tree || folder == '.'
            ? null
            : folder;
    final mark = entry.themedMark(row.staged, widget.decorationColors);
    final owner = widget.repository.isEmpty ? '' : '${widget.repository} · ';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTertiaryTapUp:
          widget.onMultiDiff == null || row.group == GitChangeGroup.merge
              ? null
              : (_) => widget.onMultiDiff!(row.group, entry.path),
      onSecondaryTapUp: (details) {
        _select(row, focusList: true, updateAnchor: false);
        unawaited(_showContextMenu(row, details.globalPosition));
      },
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          key: ValueKey('git-${row.group.rowKey}-${entry.path}'),
          dense: true,
          selected: _selected.contains(_identity(row)),
          selectedTileColor: const Color(0xFF29343F),
          hoverColor: const Color(0xFF222A33),
          minLeadingWidth: 16,
          horizontalTitleGap: 8,
          contentPadding: EdgeInsets.only(left: left, right: 4),
          leading: Tooltip(
            message: '$owner${row.group.label} · ${mark.label} · ${entry.path}',
            child: Text(mark.letter,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: mark.color)),
          ),
          title: Text(name,
              maxLines: 1,
              style: TextStyle(
                  fontSize: 12,
                  color: widget.decorations ? mark.color : null,
                  decoration: mark.deleted ? TextDecoration.lineThrough : null),
              overflow: TextOverflow.ellipsis),
          subtitle: detail == null
              ? null
              : Text(detail,
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
          onFocusChange: (focused) {
            if (focused) _select(row, updateAnchor: false);
          },
          onTap: () {
            if (_hasUnsupportedModifiers) return;
            if (_hasToggleModifier ||
                HardwareKeyboard.instance.isShiftPressed) {
              _onModifiedTap(row);
            } else {
              unawaited(_open(row, preserveFocus: true));
            }
          },
          trailing: entry.isIgnored
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  if (submodule != null && widget.onOpenSubmodule != null && widget.showInlineOpen)
                    IconButton(
                      key: ValueKey('git-open-submodule-${row.group.rowKey}-${entry.path}'),
                      style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
                      padding: EdgeInsets.zero,
                      tooltip: '打开子模块仓库',
                      onPressed: () => unawaited(widget.onOpenSubmodule!(submodule)),
                      icon: Icon(Icons.archive_outlined, size: 15, color: Colors.grey.shade400),
                    )
                  else if (widget.onFileAction != null && widget.showInlineOpen)
                    IconButton(
                      style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      key: ValueKey(
                          'git-inline-${row.group.rowKey}-${entry.path}'),
                      constraints:
                          const BoxConstraints.tightFor(width: 24, height: 24),
                      padding: EdgeInsets.zero,
                      tooltip: widget.openDiffOnClick ? '打开文件' : '打开差异',
                      onPressed: () => unawaited(widget.openDiffOnClick
                          ? _fileAction('git.openFile2', row)
                          : widget.onOpen(entry,
                              staged: row.staged, preserveFocus: true)),
                      icon: Icon(
                          widget.openDiffOnClick
                              ? Icons.file_open_outlined
                              : Icons.difference_outlined,
                          size: 15,
                          color: Colors.grey.shade400),
                    ),
                  if (_canDiscard(row)) _discardButton(row),
                  Focus(
                    canRequestFocus: false,
                    onFocusChange: (focused) {
                      if (focused) _select(row);
                    },
                    onKeyEvent: (node, event) {
                      if (_hasModifiers ||
                          (event is! KeyDownEvent &&
                              event is! KeyRepeatEvent) ||
                          (event.logicalKey != LogicalKeyboardKey.enter &&
                              event.logicalKey != LogicalKeyboardKey.space)) {
                        return KeyEventResult.ignored;
                      }
                      if (event is KeyDownEvent) unawaited(_runAction(row));
                      return KeyEventResult.handled;
                    },
                    child: IconButton(
                      style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      key: ValueKey(
                          'git-action-${row.group.rowKey}-${entry.path}'),
                      constraints:
                          const BoxConstraints.tightFor(width: 24, height: 24),
                      padding: EdgeInsets.zero,
                      tooltip: row.staged ? '取消暂存' : '暂存',
                      onPressed: () => unawaited(_runAction(row)),
                      icon: Icon(row.staged ? Icons.remove : Icons.add,
                          size: 15, color: Colors.grey.shade400),
                    ),
                  ),
                ]),
        ),
      ),
    );
  }

  Future<void> _groupMenu(Offset point, String command, String label,
      String? discard, GitChangeGroup group) async {
    final run = widget.onIndexAction;
    if (run == null) return;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final local = overlay.globalToLocal(point);
    final chosen = await showMenu<String>(
        context: context,
        position: RelativeRect.fromRect(
            local & Size.zero, Offset.zero & overlay.size),
        items: [
          if (widget.onMultiDiff != null && group != GitChangeGroup.merge)
            const PopupMenuItem(value: 'view', child: Text('查看更改')),
          if (discard != null)
            PopupMenuItem(
                key: ValueKey('scm-group-$discard'),
                value: discard,
                child: Text(_discardLabel(discard))),
          PopupMenuItem(
              key: ValueKey('scm-group-$command'),
              value: command,
              child: Text(label))
        ]);
    // The captured callback checks its original root and view revision.
    if (!mounted || chosen == null) return;
    if (chosen == 'view') {
      widget.onMultiDiff?.call(group, null);
    } else {
      await run(chosen, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = _layout;
    final empty = layout.byPath.isEmpty;
    return Focus(
      key: const ValueKey('git-changes-list-focus'),
      focusNode: _focus,
      onKeyEvent: _onKeyEvent,
      child: SizedBox(
        key: _viewportKey,
        child: ListView.builder(
          key: const ValueKey('git-changes-list'),
          controller: _scroll,
          padding: EdgeInsets.zero,
          itemCount: layout.items.length + (empty ? 1 : 0),
          itemExtentBuilder: (index, dimensions) =>
              layout.headers.containsKey(index) ? _headerHeight : _rowHeight,
          findChildIndexCallback: (key) => key is ValueKey<_GitIdentity>
              ? layout.positions[key.value]
              : null,
          itemBuilder: (context, index) {
            if (index == layout.items.length) {
              return Center(
                  child: Text(
                      widget.untracked == GitUntrackedMode.hidden
                          ? '没有可见更改（已隐藏未跟踪文件）'
                          : '工作区干净',
                      style: TextStyle(
                          color: Colors.grey.shade500, fontSize: 12)));
            }
            final header = layout.headers[index];
            if (header != null) {
              final group = header.group;
              final (command, label) = switch (group) {
                GitChangeGroup.merge => ('git.stageAllMerge', '暂存所有已解决的冲突'),
                GitChangeGroup.staged => ('git.unstageAll', '取消暂存所有更改'),
                GitChangeGroup.untracked => (
                    'git.stageAllUntracked',
                    '暂存所有未跟踪的更改'
                  ),
                GitChangeGroup.workingTree
                    when widget.untracked == GitUntrackedMode.mixed =>
                  ('git.stageAll', '暂存所有更改'),
                GitChangeGroup.workingTree => (
                    'git.stageAllTracked',
                    '暂存所有已跟踪的更改'
                  ),
              };
              final run = header.count == 0 ? null : widget.onIndexAction;
              final discard = switch (group) {
                GitChangeGroup.untracked => 'git.cleanAllUntracked',
                GitChangeGroup.workingTree =>
                  widget.untracked == GitUntrackedMode.mixed
                      ? 'git.cleanAll'
                      : 'git.cleanAllTracked',
                _ => null,
              };
              return InkWell(
                  onSecondaryTapDown: run == null
                      ? null
                      : (details) => unawaited(_groupMenu(
                          details.globalPosition,
                          command,
                          label,
                          discard,
                          group)),
                  key: ValueKey('git-group-${group.headerKey}'),
                  onTap: () => _toggle(GitChangeView.key(group), header: group),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(children: [
                      Icon(
                          _collapsed.contains(GitChangeView.key(group))
                              ? Icons.chevron_right
                              : Icons.expand_more,
                          size: 14),
                      const SizedBox(width: 4),
                      Expanded(
                          child: Text('${group.label}（${header.count}）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: Colors.grey.shade400,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold))),
                      if (widget.onMultiDiff != null &&
                          group != GitChangeGroup.merge &&
                          header.count > 0)
                        IconButton(
                            style: IconButton.styleFrom(
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap),
                            key: ValueKey('git-multi-open-${group.rowKey}'),
                            tooltip: '查看更改',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 24, height: 24),
                            icon:
                                const Icon(Icons.difference_outlined, size: 15),
                            onPressed: () => widget.onMultiDiff!(group, null)),
                      if (run != null && discard != null)
                        IconButton(
                            style: IconButton.styleFrom(
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap),
                            key: ValueKey('scm-inline-$discard'),
                            tooltip: _discardLabel(discard),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 24, height: 24),
                            icon: const Icon(Icons.undo, size: 15),
                            onPressed: () => unawaited(run(discard, null))),
                      if (run != null)
                        IconButton(
                          style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                          key: ValueKey('scm-inline-$command'),
                          tooltip: label,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                              width: 24, height: 24),
                          icon: Icon(
                              group == GitChangeGroup.staged
                                  ? Icons.remove
                                  : Icons.add,
                              size: 15),
                          onPressed: () => unawaited(run(command, null)),
                        ),
                      if (widget.tree &&
                          widget.onCollapseAll != null &&
                          header.count > 0)
                        IconButton(
                            style: IconButton.styleFrom(
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap),
                            key: ValueKey('git-collapse-${group.rowKey}'),
                            tooltip: '全部折叠',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 24, height: 24),
                            icon: const Icon(Icons.unfold_less, size: 14),
                            onPressed: () => widget.onCollapseAll!(group)),
                    ]),
                  ));
            }
            final row = layout.items[index]!;
            return SizedBox(
              key: ValueKey<_GitIdentity>(_identity(row)),
              height: _rowHeight,
              child: Semantics(
                key: ValueKey(
                    'git-focus-${row.folder ? 'folder-' : ''}${row.group.rowKey}-${row.item.path}'),
                focused: _identity(row) == _focused,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: _identity(row) == _focused
                          ? const Color(0xFF007FD4)
                          : Colors.transparent,
                    ),
                  ),
                  child: _tile(row),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
