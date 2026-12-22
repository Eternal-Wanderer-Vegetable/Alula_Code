import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../workbench/product_icon_theme.dart';
import '../workbench/workbench_colors.dart';
import 'git_cli.dart';
import 'git_graph_layout.dart';

/// The active repository owns one graph. Changes and graph share the SCM
/// pane, but keyboard selection and scroll position belong to each view.
class GitGraphPane extends StatefulWidget {
  const GitGraphPane(
      {super.key,
      required this.repository,
      required this.head,
      required this.branch,
      required this.colors,
      required this.changes,
      this.pageSize = 50,
      this.pageOnScroll = true,
      this.allBadges = false});
  final GitCli repository;
  final String? head;
  final String branch;
  final Map<String, int?> colors;
  final int pageSize;
  final bool pageOnScroll;
  final bool allBadges;
  final Widget changes;

  @override
  GitGraphPaneState createState() => GitGraphPaneState();
}

class GitGraphPaneState extends State<GitGraphPane> {
  final _history = GitGraphHistory();
  final _focus = FocusNode(debugLabel: 'workbench.scm.history');
  final _scroll = ScrollController(keepScrollOffset: false);
  final _rows = <GitGraphRow>[];
  GitGraphLayout? _layout;
  String? _cursor, _selected;
  bool _busy = false, _more = false, _failed = false, _limited = false;
  bool? _expanded;
  int _generation = 0;
  int _laneCount = 0, _units = 0;
  static const _extent = 22.0;
  static const _limit = 3000;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_checkEnd);
    _restart();
  }

  @override
  void didUpdateWidget(GitGraphPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (widget.repository != old.repository ||
        widget.head != old.head ||
        widget.branch != old.branch ||
        widget.pageSize != old.pageSize) {
      _restart();
    } else if (widget.colors != old.colors && _layout != null) {
      final next =
          GitGraphLayout(widget.colors, _layout!.branch, _layout!.head);
      for (var i = 0; i < _rows.length; i++) {
        _rows[i] = next.add(_rows[i].commit);
      }
      _layout = next;
    }
  }

  @override
  void dispose() {
    _generation++;
    _history.close();
    _rows.clear();
    _layout = null;
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _clear() {
    _cursor = _selected = null;
    _layout = null;
    _laneCount = _units = 0;
    _limited = false;
    _rows.clear();
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
  }

  void _restart({bool force = false}) {
    _generation++;
    _history.close();
    _busy = _failed = _more = false;
    _clear();
    if (_expanded == false || (!force && widget.head == null)) return;
    _history.open(widget.repository, pageSize: widget.pageSize);
    _more = true;
    unawaited(_load());
  }

  void refresh() => setState(() {
        _expanded = true;
        _restart(force: true);
      });

  void focusGraph() {
    if (_expanded != true) {
      setState(() {
        final wasClosed = _expanded == false;
        _expanded = true;
        if (wasClosed) _restart(force: true);
      });
    }
    _focus.requestFocus();
  }

  Future<void> _load() async {
    if (!_more || _busy || _limited) return;
    _busy = true;
    _failed = false;
    final generation = _generation;
    try {
      final page = await _history.next();
      if (!mounted || generation != _generation) return;
      if (page == null) {
        _more = false;
        return;
      }
      if (page.skip == 0) {
        _clear();
        _layout = GitGraphLayout(
            widget.colors, page.branch, page.tips.firstOrNull ?? '');
      }
      // Bound both retained metadata and the width of unresolved merges.
      // Never silently drop a row or connect an edge to a different parent.
      for (final commit in page.rows) {
        final units = commit.subject.length +
            commit.author.length +
            commit.id.length +
            commit.parents.length * 64 +
            commit.refs.fold<int>(0, (n, r) => n + r.length);
        if (_rows.length >= _limit ||
            _units + units > 4 * 1024 * 1024 ||
            _laneCount +
                    commit.parents.length +
                    (_rows.lastOrNull?.output.length ?? 0) >
                64000) {
          _limited = true;
          break;
        }
        final row = _layout!.add(commit);
        _units += units;
        _laneCount += row.output.length;
        _rows.add(row);
        _cursor ??= commit.id;
      }
      _more = page.hasMore && !_limited;
    } catch (_) {
      if (mounted && generation == _generation) _failed = true;
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
        if (_more && !_failed) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _checkEnd());
        }
      }
    }
  }

  void _checkEnd() {
    if (!mounted ||
        !_scroll.hasClients ||
        !widget.pageOnScroll ||
        _failed ||
        _busy ||
        !_more ||
        _scroll.position.extentAfter > _extent) {
      return;
    }
    unawaited(_load());
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _rows.isEmpty) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final current =
        math.max(0, _rows.indexWhere((r) => r.commit.id == _cursor));
    final height =
        _scroll.hasClients ? _scroll.position.viewportDimension : _extent;
    final count = math.max(1, height ~/ _extent);
    final target = switch (key) {
      LogicalKeyboardKey.arrowDown => current + 1,
      LogicalKeyboardKey.arrowUp => current - 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => _rows.length - 1,
      LogicalKeyboardKey.pageDown => current + count,
      LogicalKeyboardKey.pageUp => current - count,
      LogicalKeyboardKey.enter || LogicalKeyboardKey.space => current,
      _ => null,
    };
    if (target == null) return KeyEventResult.ignored;
    if (target >= _rows.length && _more && !_failed) unawaited(_load());
    final index = target.clamp(0, _rows.length - 1);
    setState(() {
      _cursor = _rows[index].commit.id;
      if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
        _selected = _cursor;
      }
    });
    if (_scroll.hasClients) {
      final y = index * _extent;
      final offset = _scroll.offset.clamp(math.max(0.0, y + _extent - height),
          math.max(y, y + _extent - height));
      if (offset != _scroll.offset) _scroll.jumpTo(offset.toDouble());
    }
    return KeyEventResult.handled;
  }

  Widget _list() {
    if (_rows.isEmpty && !_failed) {
      return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Text(_busy ? '正在加载提交历史…' : '所选源代码管理提供程序没有历史记录。',
              key: ValueKey(_busy ? 'git-graph-loading' : 'git-graph-empty')));
    }
    return NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _checkEnd());
          return false;
        },
        child: ListView.builder(
            controller: _scroll,
            itemExtent: _extent,
            padding: EdgeInsets.zero,
            primary: false,
            key: const ValueKey('git-graph-list'),
            itemCount: _rows.length + (_more || _limited || _failed ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == _rows.length) {
                final label = _limited
                    ? '已达显示上限'
                    : _failed
                        ? '加载失败，重试'
                        : _busy
                            ? '正在加载…'
                            : '加载更多…';
                return Center(
                    child: InkWell(
                        key: const ValueKey('git-graph-more'),
                        onTap: _limited || _busy
                            ? null
                            : () {
                                if (_failed && _history.page == null) {
                                  refresh();
                                  return;
                                }
                                setState(() {
                                  unawaited(_load());
                                });
                              },
                        child: Text(label,
                            maxLines: 1, overflow: TextOverflow.ellipsis)));
              }
              final row = _rows[index];
              final id = row.commit.id;
              return _GraphItem(
                  key: ValueKey('git-graph-$id'),
                  row: row,
                  history: _history,
                  active: _focus.hasFocus,
                  focused: _focus.hasFocus && _cursor == id,
                  selected: _selected == id,
                  allBadges: widget.allBadges,
                  palette: widget.colors,
                  branch: _layout!.branch,
                  onTap: () {
                    _focus.requestFocus();
                    setState(() => _selected = _cursor = id);
                  });
            }));
  }

  @override
  Widget build(BuildContext context) {
    final theme = WorkbenchColors.of(context);
    return LayoutBuilder(builder: (context, size) {
      final open = _expanded ?? size.maxHeight >= 470;
      // Keep the remaining space for changes on tall workbench windows.
      final height = math.min(
          math.min(400.0, size.maxHeight),
          open
              ? math.max(
                  100.0, math.min(size.maxHeight / 2, size.maxHeight - 300))
              : 28.0);
      final small = size.maxHeight - height < 280 && open;
      if (size.maxHeight < 28 || size.maxWidth < 44) {
        return const SizedBox.shrink();
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!small) Expanded(child: widget.changes),
        SizedBox(
            height: small ? size.maxHeight : height,
            child: ColoredBox(
                color: theme['sideBar.background'] ?? theme.background,
                child: DefaultTextStyle(
                    style: TextStyle(
                        color: theme['sideBar.foreground'] ?? theme.foreground,
                        fontSize: 13,
                        height: 1.2),
                    child: Column(children: [
                      SizedBox(
                          height: math.min(28.0, height),
                          child: DecoratedBox(
                              decoration: BoxDecoration(
                                  color:
                                      theme['sideBarSectionHeader.background'],
                                  border: Border(
                                      top: theme.borderSide(
                                          'sideBarSectionHeader.border'))),
                              child: Row(children: [
                                Expanded(
                                    child: InkWell(
                                        key: const ValueKey('git-graph-header'),
                                        onTap: () => setState(() {
                                              _expanded = !open;
                                              _restart(force: !open);
                                            }),
                                        child: Row(children: [
                                          const SizedBox(width: 8),
                                          ProductIcon(
                                              open
                                                  ? 'chevron-down'
                                                  : 'chevron-right',
                                              size: 16,
                                              color: theme.foreground),
                                          const SizedBox(width: 4),
                                          const Expanded(
                                              child: Text('提交图',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600)))
                                        ]))),
                                if (open && size.maxWidth >= 60)
                                  Tooltip(
                                      message: '刷新提交图',
                                      child: InkWell(
                                          onTap: refresh,
                                          key: const ValueKey(
                                              'git-graph-refresh'),
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 4),
                                              child: ProductIcon('refresh',
                                                  size: 16,
                                                  color: theme.foreground)))),
                              ]))),
                      if (open)
                        Expanded(
                            child: Focus(
                                focusNode: _focus,
                                onKeyEvent: _handleKey,
                                onFocusChange: (_) {
                                  if (mounted) setState(() {});
                                },
                                child: _list())),
                    ])))),
      ]);
    });
  }
}

class _GraphItem extends StatelessWidget {
  const _GraphItem(
      {super.key,
      required this.row,
      required this.branch,
      required this.history,
      required this.active,
      required this.focused,
      required this.selected,
      required this.allBadges,
      required this.palette,
      required this.onTap});
  final GitGraphRow row;
  final GitGraphHistory history;
  final String? branch;
  final bool active, focused, selected, allBadges;
  final Map<String, int?> palette;
  final VoidCallback onTap;

  List<Widget> _badges(WorkbenchColors theme) {
    final refs = row.commit.refs;
    final current = row.current && refs.contains(branch);
    final groups = <String, int>{};
    if (allBadges) {
      for (final ref in refs) {
        if (current && ref == branch) continue;
        final icon = ref.startsWith('refs/heads/')
            ? 'git-branch'
            : ref.startsWith('refs/remotes/')
                ? 'cloud'
                : 'tag';
        groups[icon] = (groups[icon] ?? 0) + 1;
      }
    }
    final fg = Color(
        palette['scmGraph.historyItemHoverDefaultLabelForeground'] ??
            theme.foreground.toARGB32());
    final bg = Color(
        palette['scmGraph.historyItemHoverDefaultLabelBackground'] ??
            0xff555555);
    Widget badge(String icon, Color ink, Color fill,
        {String? label, int count = 1}) {
      return Container(
          height: 18,
          margin: const EdgeInsets.only(left: 4),
          decoration: BoxDecoration(
              color: fill, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (count > 1)
              Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text('$count',
                      style: TextStyle(color: ink, fontSize: 12))),
            SizedBox.square(
                dimension: 18,
                child: ProductIcon(icon,
                    size: icon == 'git-branch' ? 12 : 16, color: ink)),
            if (label != null)
              ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 100),
                  child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ink, fontSize: 12))))
          ]));
    }

    return [
      if (current)
        badge(
            'target',
            Color(palette['scmGraph.historyItemHoverLabelForeground'] ??
                0xff181818),
            row.color,
            label: branch!.substring('refs/heads/'.length)),
      for (final group in groups.entries)
        badge(group.key, fg, bg, count: group.value),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = WorkbenchColors.of(context);
    final bg = selected
        ? theme[active
            ? 'list.activeSelectionBackground'
            : 'list.inactiveSelectionBackground']
        : focused
            ? theme['list.focusBackground']
            : null;
    final ink = (selected
            ? theme[active
                ? 'list.activeSelectionForeground'
                : 'list.inactiveSelectionForeground']
            : focused
                ? theme['list.focusForeground']
                : null) ??
        theme['sideBar.foreground'] ??
        theme.foreground;
    final commit = row.commit;
    final badges = _badges(theme);
    return Semantics(
        selected: selected,
        focused: focused,
        button: true,
        label: [commit.subject, commit.author, ...commit.refs, commit.id]
            .join(', '),
        child: Tooltip(
            waitDuration: const Duration(milliseconds: 400),
            preferBelow: false,
            richMessage: WidgetSpan(
                child: _GraphHover(
                    key: ValueKey(commit.id),
                    commit: commit,
                    history: history)),
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Material(
                    color: bg ?? Colors.transparent,
                    child: InkWell(
                        canRequestFocus: false,
                        hoverColor: theme['list.hoverBackground'],
                        onTap: onTap,
                        child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                border: focused
                                    ? Border.fromBorderSide(theme
                                        .listFocusOutline(selected: selected))
                                    : null),
                            child: LayoutBuilder(builder: (context, size) {
                              final width =
                                  math.min(row.width, size.maxWidth * .45);
                              return Row(children: [
                                ClipRect(
                                    child: CustomPaint(
                                        size: Size(width, 22),
                                        painter: GitGraphPainter(
                                            row,
                                            bg ??
                                                theme['sideBar.background'] ??
                                                theme.background))),
                                Expanded(
                                    child: Text.rich(
                                        TextSpan(
                                            text: commit.subject,
                                            children: [
                                              TextSpan(
                                                  text: '  ${commit.author}',
                                                  style: TextStyle(
                                                      color: ink.withValues(
                                                          alpha: .7)))
                                            ]),
                                        style: TextStyle(
                                            color: ink,
                                            fontWeight: row.current
                                                ? FontWeight.w600
                                                : FontWeight.normal),
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1)),
                                if (badges.isNotEmpty)
                                  ConstrainedBox(
                                      constraints: BoxConstraints(
                                          maxWidth: size.maxWidth * .48),
                                      child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: badges))),
                              ]);
                            })))))));
  }
}

class _GraphHover extends StatefulWidget {
  const _GraphHover({super.key, required this.commit, required this.history});
  final GitGraphCommit commit;
  final GitGraphHistory history;

  @override
  State<_GraphHover> createState() => _GraphHoverState();
}

class _GraphHoverState extends State<_GraphHover> {
  late final _details = widget.history.describe(widget.commit.id);

  @override
  Widget build(BuildContext context) {
    final commit = widget.commit;
    final date =
        DateTime.fromMillisecondsSinceEpoch(commit.timestamp).toLocal();
    return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 330),
        child: FutureBuilder<String?>(
            future: _details,
            builder: (context, result) {
              final text = [
                '${commit.author} · $date',
                result.data ?? commit.subject,
                if (commit.refs.isNotEmpty)
                  commit.refs
                      .map((r) => r.split('/').skip(2).join('/'))
                      .join('  ·  '),
                commit.id,
              ];
              return Text(text.join('\n\n'),
                  maxLines: 14, overflow: TextOverflow.ellipsis);
            }));
  }
}
