import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../terminal/terminal_routes.dart';

String gitRepositoryParent(String path, Iterable<String> roots) {
  final parents = p.split(p.dirname(path));
  final peers = roots
      .where((r) => r != path && p.basename(r) == p.basename(path))
      .map((r) => p.split(p.dirname(r)))
      .toList();
  for (var depth = 1; depth < parents.length; depth++) {
    final suffix = p.joinAll(parents.skip(parents.length - depth));
    if (!peers.any((parts) =>
        parts.length >= depth &&
        p.joinAll(parts.skip(parts.length - depth)) == suffix)) {
      return suffix;
    }
  }
  return p.dirname(path);
}

/// One input and changes list is expanded at a time. Other visible roots
/// remain directly reachable even with the repositories tree collapsed.
class GitVisibleRepositories extends StatelessWidget {
  const GitVisibleRepositories(
      {super.key,
      required this.paths,
      required this.active,
      required this.activate});
  final List<String> paths;
  final String active;
  final ValueChanged<String> activate;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
        height: 30,
        child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final path in paths)
                Semantics(
                    selected: path == active,
                    child: Tooltip(
                        message: path,
                        child: Material(
                            color: path == active
                                ? colors.primary.withValues(alpha: .15)
                                : Colors.transparent,
                            child: InkWell(
                                key: ValueKey(('git-visible', path)),
                                onTap: () => activate(path),
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 5),
                                    child: Text(
                                        paths.any((r) => r != path && p.basename(r) == p.basename(path))
                                            ? p.join(
                                                gitRepositoryParent(
                                                    path, paths),
                                                p.basename(path))
                                            : p.basename(path),
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: path == active
                                                ? colors.primary
                                                : colors.onSurface))))))),
            ])));
  }
}

enum GitRepositoryAction { references, fetch, pull, push, publish, deleteRemoteBranch, tags, pullPush, remotes, createWorktree, worktrees, removeWorktree, close, closeOthers, pin, unpin, stash, stashUntracked, stashStaged, stashView }

/// The keyboard cursor is independent of the active repository. Resolve
/// every command against the path captured when its row was rendered.
class GitRepositoriesView extends StatefulWidget {
  const GitRepositoriesView({
    super.key,
    required this.focus,
    required this.roots,
    required this.visible,
    required this.active,
    required this.focused,
    required this.pinned,
    required this.expanded,
    required this.limit,
    required this.onExpand,
    required this.onSelect,
    required this.onAction,
    required this.terminalActions,
    required this.onTerminal,
    required this.onOpen,
    required this.onReopen,
    required this.label,
    required this.single,
    required this.onMode,
    this.stagedStash = false,
    this.linked = const <String>{},
    this.submoduleParents = const {},
  });

  final FocusNode focus;
  final List<String> roots;
  final Set<String> visible;
  final String? active;
  final String? focused;
  final String? pinned;
  final bool expanded;
  final bool single;
  final bool stagedStash;
  final Set<String> linked;
  final Map<String, String> submoduleParents;
  final int limit;
  final String Function(String) label;
  final VoidCallback onExpand;
  final VoidCallback onMode;
  final VoidCallback onOpen;
  final VoidCallback? onReopen;
  final void Function(String path, bool toggle, bool range) onSelect;
  final void Function(String path, GitRepositoryAction action) onAction;
  final List<TerminalRoute> terminalActions;
  final void Function(String path, TerminalRoute route) onTerminal;

  @override
  State<GitRepositoriesView> createState() => _GitRepositoriesViewState();
}

class _GitRepositoriesViewState extends State<GitRepositoriesView> {
  static const height = 30.0;
  final _scroll = ScrollController();
  String? _cursor;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String? get cursor =>
      widget.roots.contains(_cursor) ? _cursor : widget.focused;

  @override
  void didUpdateWidget(GitRepositoriesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focused != oldWidget.focused ||
        !widget.roots.contains(_cursor)) {
      _cursor = widget.focused;
      _reveal();
    }
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = widget.roots.indexOf(cursor ?? '');
      if (index == -1) return;
      final top = index * height;
      final bottom = top + height - _scroll.position.viewportDimension;
      if (top < _scroll.offset) {
        _scroll.jumpTo(top);
      } else if (bottom > _scroll.offset) {
        _scroll.jumpTo(bottom.clamp(0, _scroll.position.maxScrollExtent));
      }
    });
  }

  void _select(String path) {
    final keys = HardwareKeyboard.instance;
    widget.focus.requestFocus();
    setState(() => _cursor = path);
    widget.onSelect(
        path, keys.isControlPressed || keys.isMetaPressed, keys.isShiftPressed);
    _reveal();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final path = cursor;
    if (path == null || !widget.expanded) return KeyEventResult.ignored;
    final index = widget.roots.indexOf(path);
    final target = switch (key) {
      LogicalKeyboardKey.arrowDown => index + 1,
      LogicalKeyboardKey.arrowUp => index - 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => widget.roots.length - 1,
      _ => null,
    };
    if (target != null) {
      setState(() =>
          _cursor = widget.roots[target.clamp(0, widget.roots.length - 1)]);
      _reveal();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) _select(path);
    } else if (key == LogicalKeyboardKey.contextMenu ||
        (key == LogicalKeyboardKey.f10 &&
            HardwareKeyboard.instance.isShiftPressed)) {
      if (event is KeyDownEvent) unawaited(_menu(path, null));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _menu(String path, Offset? offset) async {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final point = offset ?? box.localToGlobal(Offset(16, box.size.height));
    final action = widget.onAction;
    final terminal = widget.onTerminal;
    final result = await showMenu<Object>(
      context: context,
      position:
          RelativeRect.fromRect(point & Size.zero, Offset.zero & overlay.size),
      items: [
        const PopupMenuItem(
            value: GitRepositoryAction.references, child: Text('分支和标签…')),
        const PopupMenuItem(
            value: GitRepositoryAction.createWorktree, child: Text('创建工作树…')),
        const PopupMenuItem(
            value: GitRepositoryAction.worktrees, child: Text('浏览工作树…')),
        if (widget.linked.contains(path))
          const PopupMenuItem(value: GitRepositoryAction.removeWorktree, child: Text('移除此工作树…')),
        const PopupMenuItem(
            value: GitRepositoryAction.stash, child: Text('储藏更改…')),
        const PopupMenuItem(
            value: GitRepositoryAction.stashUntracked, child: Text('储藏更改（包括未跟踪的文件）…')),
        if (widget.stagedStash)
          const PopupMenuItem(
              value: GitRepositoryAction.stashStaged, child: Text('仅储藏暂存的更改…')),
        const PopupMenuItem(
            value: GitRepositoryAction.stashView, child: Text('浏览仓库储藏…')),
        const PopupMenuItem(
            key: ValueKey('git-repository-pull'),
            value: GitRepositoryAction.pull, child: Text('拉取')),
        const PopupMenuItem(
            key: ValueKey('git-repository-push'),
            value: GitRepositoryAction.push, child: Text('推送')),
        const PopupMenuItem(
            key: ValueKey('git-repository-publish'),
            value: GitRepositoryAction.publish, child: Text('发布分支…')),
        const PopupMenuItem(
            key: ValueKey('git-repository-delete-remote-branch'),
            value: GitRepositoryAction.deleteRemoteBranch, child: Text('删除远端分支…')),
        const PopupMenuItem(
            key: ValueKey('git-repository-fetch'),
            value: GitRepositoryAction.fetch, child: Text('获取')),
        const PopupMenuItem(
            key: ValueKey('git-repository-pullpush'),
            value: GitRepositoryAction.pullPush,
            child: Row(children: [
              Expanded(child: Text('拉取、推送')), Icon(Icons.chevron_right, size: 16),
            ])),
        const PopupMenuItem(
            key: ValueKey('git-repository-tags'),
            value: GitRepositoryAction.tags,
            child: Row(children: [
              Expanded(child: Text('标签')), Icon(Icons.chevron_right, size: 16),
            ])),
        const PopupMenuItem(
            key: ValueKey('git-repository-remotes'),
            value: GitRepositoryAction.remotes,
            child: Row(children: [
              Expanded(child: Text('远端')), Icon(Icons.chevron_right, size: 16),
            ])),
        const PopupMenuItem(
            value: GitRepositoryAction.close, child: Text('关闭仓库')),
        if (widget.roots.length > 1)
          const PopupMenuItem(
              value: GitRepositoryAction.closeOthers, child: Text('关闭其他仓库')),
        if (widget.pinned == path)
          const PopupMenuItem(
              value: GitRepositoryAction.unpin, child: Text('自动跟随编辑器'))
        else
          const PopupMenuItem(
              value: GitRepositoryAction.pin, child: Text('固定活动仓库')),
        if (widget.terminalActions.isNotEmpty) const PopupMenuDivider(),
        for (final route in widget.terminalActions)
          PopupMenuItem<Object>(
              key: ValueKey(route.id),
              value: route,
              child: Text(route.title)),
      ],
    );
    if (!mounted || result == null) return;
    if (result is TerminalRoute) {
      terminal(path, result);
    } else if (result is GitRepositoryAction) {
      action(path, result);
    }
  }

  Widget _row(String path) {
    final label = widget.label(path);
    final parent = widget.submoduleParents[path];
    final duplicate =
        widget.roots.any((r) => r != path && widget.label(r) == label);
    final selected = widget.visible.contains(path);
    final active = path == widget.active;
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      label: path,
      child: Material(
        color: selected
            ? colors.primary.withValues(alpha: active ? .20 : .09)
            : Colors.transparent,
        child: InkWell(
          key: ValueKey(('git-repository', path)),
          canRequestFocus: false,
          onTap: () => _select(path),
          onSecondaryTapUp: (details) => _menu(path, details.globalPosition),
          child: Container(
            padding: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(
                border: cursor == path && widget.focus.hasFocus
                    ? Border.all(color: colors.primary)
                    : null),
            child: Row(children: [
              if (parent != null)
                Tooltip(
                  message: '子模块 · 父仓库 $parent',
                  child: Icon(Icons.archive_outlined, size: 15,
                      key: ValueKey(('git-submodule', path)),
                      color: active ? colors.primary : null),
                )
              else
                Icon(
                  widget.pinned == path
                      ? Icons.push_pin
                      : active
                          ? Icons.check
                          : Icons.folder_outlined,
                  size: 15),
              const SizedBox(width: 6),
              Expanded(
                  child: Tooltip(
                      message: path,
                      child: Row(children: [
                        Flexible(
                            child: Text(label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: active
                                        ? FontWeight.bold
                                        : FontWeight.normal))),
                        if (parent != null && widget.pinned == path)
                          const Icon(Icons.push_pin, size: 13),
                        if (duplicate)
                          Expanded(
                              child: Text(
                                  '  ${gitRepositoryParent(path, widget.roots)}',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: colors.onSurfaceVariant))),
                      ]))),
              _button('分支和标签', Icons.call_split,
                  () => widget.onAction(path, GitRepositoryAction.references)),
              _button('仓库操作', Icons.more_horiz, () => _menu(path, null)),
              _button('关闭仓库', Icons.close,
                  () => widget.onAction(path, GitRepositoryAction.close)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _button(String tip, IconData icon, VoidCallback action) => IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 27, height: 27),
      visualDensity: VisualDensity.compact,
      tooltip: tip,
      onPressed: action,
      icon: Icon(icon, size: 15));

  @override
  Widget build(BuildContext context) {
    return Focus(
        focusNode: widget.focus,
        onKeyEvent: _key,
        onFocusChange: (_) {
          if (mounted) setState(() {});
        },
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
              height: height,
              child: Row(children: [
                _button(
                    widget.expanded ? '折叠仓库' : '展开仓库',
                    widget.expanded ? Icons.expand_more : Icons.chevron_right,
                    widget.onExpand),
                Expanded(
                    child: Text(
                        '仓库 (${widget.visible.length}/${widget.roots.length})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.bold))),
                _button(
                    widget.single ? '切换到多选' : '切换到单选',
                    widget.single
                        ? Icons.radio_button_checked
                        : Icons.checklist,
                    widget.onMode),
                _button(
                    '打开仓库', Icons.create_new_folder_outlined, widget.onOpen),
                if (widget.onReopen case final reopen?)
                  _button('重新打开已关闭的仓库', Icons.restore, reopen),
              ])),
          if (widget.expanded && widget.roots.isNotEmpty)
            Flexible(
                child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: height *
                            (widget.limit == 0
                                ? widget.roots.length
                                : widget.limit)),
                    child: ListView(
                        controller: _scroll,
                        shrinkWrap: true,
                        itemExtent: height,
                        children: [
                          for (final path in widget.roots) _row(path)
                        ]))),
        ]));
  }
}
