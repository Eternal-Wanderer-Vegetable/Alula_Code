import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../workbench/product_icon_theme.dart';
import '../workbench/quick_input.dart';
import '../workbench/workbench_colors.dart';
import 'git_cli.dart';
import 'git_commit_dialog.dart';
import 'git_graph_filters.dart';
import 'git_graph_layout.dart';

String _short(String name) => name.split('/').skip(2).join('/');

typedef GitGraphPick = ({String root, String id});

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
      this.filters,
      this.tracking,
      this.onFilterChanged,
      this.onFetchAll,
      this.onPull,
      this.onPush,
      this.onPublish,
      this.onViewCommit,
      this.onOpenGitHub,
      this.onCreateBranch,
      this.onCheckout,
      this.onCherryPick,
      this.onDeleteBranch,
      this.onCreateTag,
      this.onDeleteTag,
      this.isProtected,
      this.isWriting,
      this.showReferenceDetails = true,
      this.shortLength = 7,
      this.similarity = 50,
      this.pageSize = 50,
      this.pageOnScroll = true,
      this.showIncoming = true,
      this.showOutgoing = true,
      this.allBadges = false});
  final GitCli repository;
  final GitGraphFilters? filters;
  final GitBranchStatus? tracking;
  final VoidCallback? onFilterChanged;
  final VoidCallback? onFetchAll;
  final VoidCallback? onPull;
  final VoidCallback? onPush;
  final VoidCallback? onPublish;
  final String? head;
  final String branch;
  final Map<String, int?> colors;
  final int shortLength;
  final bool showReferenceDetails;
  final bool Function()? isWriting;
  final ValueChanged<GitCommitChanges>? onViewCommit;
  final Future<void> Function(String id, bool Function() current)? onOpenGitHub;
  final ValueChanged<String>? onCreateBranch;
  final ValueChanged<GitGraphCheckout>? onCheckout;
  final ValueChanged<GitGraphPick>? onCherryPick;
  final ValueChanged<GitGraphBranch>? onDeleteBranch;
  final ValueChanged<String>? onCreateTag;
  final ValueChanged<GitGraphTag>? onDeleteTag;
  final bool Function(String)? isProtected;
  final num similarity;
  final int pageSize;
  final bool pageOnScroll;
  final bool showIncoming, showOutgoing;
  final bool allBadges;
  final Widget changes;

  @override
  GitGraphPaneState createState() => GitGraphPaneState();
}

class GitGraphPaneState extends State<GitGraphPane> {
  GitCommitDetails? _details;
  Completer<void>? _retired;
  final _history = GitGraphHistory();
  final _picker = GitGraphHistory();
  final _local = GitGraphFilters(64);
  bool _picking = false, _locating = false;
  String? _notice;
  Set<String> _highlight = const {};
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
        widget.showIncoming != old.showIncoming ||
        widget.showOutgoing != old.showOutgoing ||
        widget.filters != old.filters ||
        widget.tracking?.upstream != old.tracking?.upstream ||
        widget.tracking?.hasRemotes != old.tracking?.hasRemotes ||
        widget.pageSize != old.pageSize) {
      _restart();
    } else if (widget.colors != old.colors && _layout != null) {
      final next = GitGraphLayout(widget.colors, _layout!.branch, _layout!.head,
          upstream: _layout!.upstream, base: _layout!.base);
      for (var i = 0; i < _rows.length; i++) {
        _rows[i] = next.add(_rows[i].commit);
      }
      _layout = next;
    }
  }

  @override
  void dispose() {
    _generation++;
    _retireDetails();
    _history.close();
    _picker.close();
    _rows.clear();
    _layout = null;
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _retireDetails() {
    _details?.close();
    _details = null;
    _retired?.complete();
    _retired = null;
  }

  void _clear() {
    if (_rows.isNotEmpty) _retireDetails();
    _cursor = _selected = null;
    _highlight = const {};
    _layout = null;
    _laneCount = _units = 0;
    _limited = false;
    _rows.clear();
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
  }

  void _restart({bool force = false}) {
    _generation++;
    _retireDetails();
    _history.close();
    _picker.close();
    _notice = null;
    _picking = _locating = _busy = _failed = _more = false;
    _clear();
    if (_expanded == false ||
        (!force && widget.head == null && _filter.isEmpty)) {
      return;
    }
    final catalog = _filter.isNotEmpty ||
        widget.tracking?.hasRemotes == true ||
        widget.tracking?.upstream != null;
    _history.open(widget.repository,
        pageSize: widget.pageSize, filter: catalog ? _filter : null);
    _more = true;
    unawaited(_load());
  }

  List<String> get _filter =>
      (widget.filters ?? _local).forRoot(widget.repository.root);
  bool get _all => _filter.firstOrNull == GitGraphFilters.all;
  bool get _canReveal =>
      widget.head != null &&
      (_filter.isEmpty ||
          _all ||
          _filter.contains(_layout?.branch ?? 'refs/heads/${widget.branch}'));

  bool get _canPublish =>
      widget.tracking?.operation == null &&
      widget.tracking?.rebasePending != true &&
      widget.isWriting?.call() != true;

  bool get _canPull =>
      _canReveal &&
      widget.tracking?.upstream != null &&
      widget.tracking?.operation == null &&
      widget.tracking?.rebasePending != true &&
      widget.isWriting?.call() != true;

  void _save(List<String> names) {
    if ((widget.filters ?? _local).save(widget.repository.root, names)) {
      widget.onFilterChanged?.call();
    }
  }

  String get _label {
    if (_all) return '全部';
    if (_filter.isEmpty) return '自动';
    return _filter.length == 1 ? _short(_filter.single) : '${_filter.length} 项';
  }

  Future<void> pickReferences() async {
    if (_picking) return;
    focusGraph();
    final generation = _generation;
    bool current() => mounted && generation == _generation;
    setState(() {
      _picking = true;
      _notice = null;
    });
    try {
      _picker.open(widget.repository);
      final refs = await _picker.references();
      if (!current()) return;
      final selected = _filter.toSet();
      const categories = {
        'refs/heads/': '分支',
        'refs/remotes/': '远程分支',
        'refs/tags/': '标记',
      };
      QuickItem choice(GitGraphRef ref) {
        final hash = ref.tip.substring(0, 7);
        return QuickItem(
            label: _short(ref.id),
            arguments: ref.id,
            picked: selected.contains(ref.id),
            description: ref.id.startsWith('refs/heads/')
                ? hash
                : ref.id.startsWith('refs/tags/')
                    ? '标记位于 $hash'
                    : '远程分支位于 $hash');
      }

      final items = [
        QuickItem(
            label: '全部',
            description: '所有历史记录引用',
            arguments: GitGraphFilters.all,
            picked: _all,
            exclusive: true),
        QuickItem(
            label: '自动',
            description: '当前历史记录引用',
            arguments: 'auto',
            picked: selected.isEmpty,
            exclusive: true),
        if (!_all && selected.isNotEmpty) ...[
          const QuickItem(label: '已选择', kind: QuickItemKind.separator),
          for (final ref in refs)
            if (selected.contains(ref.id)) choice(ref),
        ],
      ];
      for (final entry in categories.entries) {
        final group = refs.where(
            (r) => !selected.contains(r.id) && r.id.startsWith(entry.key));
        if (group.isEmpty) continue;
        items.add(QuickItem(label: entry.value, kind: QuickItemKind.separator));
        items.addAll(group.map(choice));
      }
      if (!mounted) return;
      List<String>? picked;
      await QuickInput.show(context,
          hint: '选择要查看的一个或多个历史记录引用，键入以筛选',
          items: items,
          canSelectMany: true,
          restoreFocus: _focus, onAccept: (values) {
        if (values.isNotEmpty) {
          picked = values.map((v) => v.arguments! as String).toList();
        }
      });
      if (!current() || picked == null) return;
      final next = picked!;
      if (next.length > GitGraphFilters.maxNames ||
          next.fold<int>(0, (sum, id) => sum + id.length) > 24000) {
        setState(() => _notice = '所选引用过多，请缩小范围或选择“全部”。');
        return;
      }
      _save(next.first == 'auto' ? const [] : next);
      refresh();
      _focus.requestFocus();
    } catch (error) {
      if (current()) {
        setState(() => _notice = error is GitError ? error.message : '无法读取引用。');
      }
    } finally {
      if (current()) {
        _picker.close();
        setState(() => _picking = false);
      }
    }
  }

  void cancel() {
    setState(() {
      _generation++;
      _retireDetails();
      _history.close();
      _picker.close();
      _busy = _picking = _more = _failed = _locating = false;
      _clear();
      _notice = '已取消加载。';
    });
    _focus.requestFocus();
  }

  void revealCurrent() {
    if (!_canReveal) return;
    focusGraph();
    if (_failed || (_rows.isEmpty && !_busy)) refresh();
    _locating = true;
    _locate();
  }

  void _locate() {
    if (!_locating || _busy) return;
    final head = _layout?.head ?? widget.head;
    final index = _rows.indexWhere((r) => r.commit.id == head);
    if (index < 0 && _more && !_failed && !_limited) {
      setState(() {
        unawaited(_load());
      });
      return;
    }
    _locating = false;
    if (index < 0 || !_canReveal) return;
    setState(() => _cursor = _selected = head);
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _generation ||
          !_scroll.hasClients ||
          _selected != head) {
        return;
      }
      final pos = _scroll.position;
      final center = (index + .5) * _extent - pos.viewportDimension / 2;
      _scroll.jumpTo(center.clamp(0.0, pos.maxScrollExtent).toDouble());
    });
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

  // Markers belong to the view. Keep provider skip and page size in real
  // commits, even when a marker lands exactly on a page boundary.
  Iterable<GitGraphCommit> _withMarkers(GitGraphPage page) sync* {
    for (final commit in page.rows) {
      if (page.fork != null) {
        final next = commit.id;
        final outgoing = widget.showOutgoing &&
            next == page.head &&
            next != page.fork &&
            _highlight.contains(page.branch);
        final incoming = widget.showIncoming &&
            next == page.fork &&
            next != page.upstreamTip &&
            _highlight.contains(page.upstream) &&
            _rows.isNotEmpty &&
            _rows.last.commit.parents.length != 2;
        if (incoming || outgoing) {
          yield (
            id: incoming ? GitGraphLayout.incoming : GitGraphLayout.outgoing,
            subject: incoming ? '传入的更改' : '传出的更改',
            author: _short(incoming ? page.upstream! : page.branch!),
            timestamp: commit.timestamp,
            parents: [next],
            refs: const <String>[]
          );
        }
      }
      yield commit;
    }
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
            widget.colors, page.branch, page.head ?? widget.head ?? '',
            upstream: page.upstream, base: page.base);
        _highlight = page.names.toSet();
        if (!_all && _filter.isNotEmpty) {
          _save(page.names.where(_filter.contains).toList());
        }
      }
      // Bound both retained metadata and the width of unresolved merges.
      // Never silently drop a row or connect an edge to a different parent.
      for (final commit in _withMarkers(page)) {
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
    } catch (error) {
      if (mounted && generation == _generation) {
        if (_history.page == null) _clear();
        _failed = true;
        if (error is GitGraphCatalogLimit) _notice = error.message;
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
        if (_locating) {
          _locate();
        } else if (_more && !_failed) {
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
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        (_busy || _picking)) {
      cancel();
      return KeyEventResult.handled;
    }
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
    if (key == LogicalKeyboardKey.enter &&
        event is KeyDownEvent &&
        !_rows[current].marker) {
      unawaited(commitAction('git.viewCommit', _rows[current].commit.id));
      return KeyEventResult.handled;
    }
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

  Future<void> _menu(String id, Offset position) async {
    final generation = _generation;
    final owner = widget.repository;
    final entry = _rows.where((r) => !r.marker && r.commit.id == id).firstOrNull;
    if (entry == null) return;
    setState(() => _selected = _cursor = id);
    _focus.requestFocus();
    final row = entry.commit;
    bool canPick() =>
        widget.repository == owner &&
        _selected == id &&
        widget.isWriting?.call() != true &&
        widget.tracking?.operation == null &&
        widget.tracking?.rebasePending != true;
    final tags = widget.onDeleteTag == null
        ? const <String>[]
        : row.refs
            .where((ref) => ref.startsWith(GitRefKind.tags.prefix))
            .toList();
    // Snapshot tag objects while the menu opens. Other actions do not
    // depend on the read and must remain available even if it fails.
    Future<Map<String, String>> snapshot() async {
      final objects = <String, String>{};
      try {
        final refs = await _history.references(tagObjects: objects);
        return {
          for (final ref in refs)
            if (ref.tip == id &&
                ref.target.isEmpty &&
                objects.containsKey(ref.id))
              ref.id: objects[ref.id]!,
        };
      } catch (_) {
        return const {};
      }
    }

    final pending = tags.isEmpty ? null : snapshot();
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final point = overlay.globalToLocal(position);
    final choice = await showMenu<String>(
        context: context,
        position: RelativeRect.fromRect(
            point & Size.zero, Offset.zero & overlay.size),
        items: [
          const PopupMenuItem(value: 'git.viewCommit', child: Text('查看提交')),
          if (widget.onViewCommit != null)
            const PopupMenuItem(value: 'details', child: Text('提交详情')),
          for (final action in GitCompareAction.values)
            PopupMenuItem(
                value: action.command,
                enabled: widget.isWriting?.call() != true,
                child: Text(action.title)),
          if (widget.onCheckout != null) ...[
            for (final ref in row.refs)
              PopupMenuItem(
                  value: 'checkout:$ref',
                  enabled: widget.isWriting?.call() != true,
                  child: Text('检出 $ref',
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
            PopupMenuItem(
                value: 'git.graph.checkoutDetached',
                enabled: widget.isWriting?.call() != true,
                child: const Text('游离检出此提交')),
          ],
          if (widget.onDeleteBranch != null)
            for (final ref in row.refs)
              if (ref.startsWith(GitRefKind.local.prefix))
                PopupMenuItem(
                    value: 'delete:$ref',
                    enabled: widget.isWriting?.call() != true,
                    child: Text(
                        '删除分支 ${_short(ref)}${widget.isProtected?.call(_short(ref)) == true ? ' · 受保护' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis)),
          if (widget.onDeleteBranch != null)
            for (final ref in row.refs)
              if (ref.startsWith(GitRefKind.remote.prefix) &&
                  !ref.endsWith('/HEAD') &&
                  _short(ref) != widget.tracking?.upstream &&
                  _short(ref) != widget.branch)
                PopupMenuItem(
                    value: 'delete:$ref',
                    enabled: widget.isWriting?.call() != true,
                    child: Text('删除远端分支 ${_short(ref)}',
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (widget.onCreateTag != null)
            PopupMenuItem(
                value: 'git.createTag',
                enabled: widget.isWriting?.call() != true,
                child: const Text('在此提交创建标签…')),
          for (final ref in tags)
            PopupMenuItem(
                value: 'deleteTag:$ref',
                enabled: widget.isWriting?.call() != true,
                child: Text('删除标签 ${_short(ref)}',
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (widget.onCreateBranch != null)
            PopupMenuItem(
                value: 'git.branch',
                enabled: widget.isWriting?.call() != true,
                child: const Text('从此提交创建分支…')),
          if (widget.onCherryPick != null)
            PopupMenuItem(
                value: 'git.graph.cherryPick',
                enabled: canPick(),
                child: const Text('拣选提交')),
          if (widget.onOpenGitHub != null)
            const PopupMenuItem(
                value: 'github.graph.openOnGitHub', child: Text('在 GitHub 上打开')),
          const PopupMenuItem(
              value: 'git.copyCommitId', child: Text('复制提交 ID')),
          const PopupMenuItem(
              value: 'git.copyCommitMessage', child: Text('复制提交消息')),
        ]);
    if (!mounted || choice == null) return;
    if (_generation != generation || _cursor != id) {
      setState(() => _notice = '提交选择已失效，请重新选择。');
      return;
    }
    if (choice == 'git.graph.cherryPick') {
      if (canPick()) {
        widget.onCherryPick?.call((root: owner.root, id: row.id));
      }
      return;
    }
    if (choice == 'git.graph.checkoutDetached' ||
        choice.startsWith('checkout:')) {
      widget.onCheckout?.call((
        root: widget.repository.root,
        id: id,
        ref: choice.startsWith('checkout:') ? choice.substring(9) : null
      ));
      return;
    }
    if (choice == 'git.createTag') {
      widget.onCreateTag?.call(id);
      return;
    }
    if (choice.startsWith('deleteTag:')) {
      final ref = choice.substring('deleteTag:'.length);
      final object = (await pending)?[ref];
      if (!mounted || _generation != generation || _cursor != id) return;
      if (object == null) {
        setState(() => _notice = '无法确认标签对象，请刷新提交图后重试。');
        return;
      }
      widget.onDeleteTag?.call(
          (root: widget.repository.root, id: id, ref: ref, objectId: object));
      return;
    }
    if (choice.startsWith('delete:')) {
      final ref = choice.substring('delete:'.length);
      if (ref == 'refs/heads/${widget.branch}') {
        setState(() => _notice = '不能删除当前分支，请先切换到其他分支。');
      } else {
        widget.onDeleteBranch
            ?.call((root: widget.repository.root, id: id, ref: ref));
      }
      return;
    }
    if (choice == 'git.branch') {
      widget.onCreateBranch?.call(id);
      return;
    }
    await commitAction(choice, id);
  }

  Future<GitGraphRef?> _pickComparison(GitCommitDetails owner) async {
    final refs = await owner.comparisonRefs();
    if (!mounted || owner != _details) return null;
    Map<String, String> descriptions = const {};
    if (widget.showReferenceDetails) {
      try {
        descriptions = await owner.referenceDescriptions(refs);
      } on GitError {
        // Descriptions are optional, but an expired owner must not show UI.
      }
    }
    if (!mounted || owner != _details) return null;
    GitGraphRef? choice;
    const groups = {
      'refs/heads/': '分支',
      'refs/remotes/': '远程分支',
      'refs/tags/': '标记'
    };
    final items = <QuickItem>[];
    for (final group in groups.entries) {
      final matches = refs.where((r) => r.id.startsWith(group.key));
      if (matches.isEmpty) continue;
      items.add(QuickItem(label: group.value, kind: QuickItemKind.separator));
      for (final item in matches) {
        items.add(QuickItem(
            label: _short(item.id),
            description: item.tip
                .substring(0, widget.shortLength.clamp(1, item.tip.length)),
            detail: descriptions[item.tip],
            onRun: () async {
              choice = item;
            }));
      }
    }
    await QuickInput.show(context,
        hint: '选择要比较的引用', items: items, restoreFocus: _focus);
    return choice;
  }

  Future<void> commitAction(String action, [Object? target]) async {
    final id = target is Map ? target['id'] : target ?? _cursor;
    final root = target is Map ? target['root'] : null;
    if (id is! String ||
        (root != null && root != widget.repository.root) ||
        !_rows.any((r) => !r.marker && r.commit.id == id)) {
      setState(() => _notice = '提交选择已失效，请重新选择。');
      return;
    }
    if (_details != null) return;
    final owner = GitCommitDetails(widget.repository);
    final retired = Completer<void>();
    _details = owner;
    _retired = retired;
    setState(() {
      _selected = _cursor = id;
      _notice = null;
    });
    try {
      final compare =
          GitCompareAction.values.where((a) => a.command == action).firstOrNull;
      if (action == 'git.viewCommit' && widget.onViewCommit != null) {
        final info = await owner.read(id);
        final diff = await owner.changes(info, similarity: widget.similarity);
        if (mounted && owner == _details && _cursor == id) {
          widget.onViewCommit?.call(diff);
        }
        return;
      }
      if (action == 'details' ||
          action == 'git.viewCommit' ||
          compare != null) {
        if (compare != null && widget.isWriting?.call() == true) {
          setState(() => _notice = 'Git 操作正在进行，请稍后再比较。');
          return;
        }
        String? ref, expected;
        if (compare == GitCompareAction.ref) {
          if (target is Map && target['ref'] is String) {
            ref = target['ref'] as String;
          } else {
            final selected = await _pickComparison(owner);
            if (selected == null) return;
            ref = selected.id;
            expected = selected.tip;
          }
        }
        if (!mounted || _details != owner || _cursor != id) return;
        if (compare == GitCompareAction.ref &&
            widget.isWriting?.call() == true) {
          setState(() => _notice = 'Git 操作正在进行，请稍后再比较。');
          return;
        }
        await showDialog<void>(
            context: context,
            builder: (_) => GitCommitDialog(
                id: id,
                details: owner,
                retired: retired.future,
                action: compare,
                ref: ref,
                expected: expected,
                shortLength: widget.shortLength,
                similarity: widget.similarity));
      } else {
        final info = await owner.read(id);
        if (!mounted || _details != owner || _cursor != id) return;
        if (action == 'github.graph.openOnGitHub') {
          await widget.onOpenGitHub?.call(info.id,
              () => mounted && _details == owner && _cursor == id);
          return;
        }
        await Clipboard.setData(ClipboardData(
            text: action == 'git.copyCommitId' ? info.id : info.message));
      }
    } catch (_) {
      if (mounted && _details == owner) {
        setState(() => _notice = action.startsWith('git.graph.')
            ? '无法读取比较引用，请刷新后重试。'
            : '无法读取或复制提交，请刷新后重试。');
      }
    } finally {
      if (_details == owner) {
        owner.close();
        _details = null;
        _retired = null;
        if (mounted &&
            (action == 'details' ||
                (action == 'git.viewCommit' && widget.onViewCommit == null) ||
                action.startsWith('git.graph.'))) {
          _focus.requestFocus();
        }
      }
    }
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
                  highlight: _highlight,
                  onContext: row.marker
                      ? null
                      : (event) => _menu(id, event.globalPosition),
                  onTap: () {
                    _focus.requestFocus();
                    setState(() => _selected = _cursor = id);
                    if (!row.marker) {
                      unawaited(commitAction('git.viewCommit', id));
                    }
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
                                if (open && size.maxWidth >= 126)
                                  Tooltip(
                                      message: '选择历史记录引用（$_label）',
                                      child: InkWell(
                                          key: const ValueKey(
                                              'git-graph-filter'),
                                          onTap:
                                              _picking ? null : pickReferences,
                                          child: SizedBox(
                                              width: math.min(
                                                  104, size.maxWidth * .32),
                                              height: 24,
                                              child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.end,
                                                  children: [
                                                    ProductIcon('git-branch',
                                                        size: 16,
                                                        color:
                                                            theme.foreground),
                                                    Flexible(
                                                        child: Text(_label,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis)),
                                                    const SizedBox(width: 4),
                                                  ])))),
                                if (open && size.maxWidth >= 160)
                                  Tooltip(
                                      message: '定位当前提交',
                                      child: InkWell(
                                          key: const ValueKey(
                                              'git-graph-reveal'),
                                          onTap:
                                              _canReveal ? revealCurrent : null,
                                          child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: ProductIcon('target',
                                                  size: 16,
                                                  color: _canReveal
                                                      ? theme.foreground
                                                      : theme[
                                                          'disabledForeground'])))),
                                if (open &&
                                    (_busy || _picking) &&
                                    size.maxWidth >= 188)
                                  Tooltip(
                                      message: '取消加载',
                                      child: InkWell(
                                          key: const ValueKey(
                                              'git-graph-cancel'),
                                          onTap: cancel,
                                          child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: ProductIcon('close',
                                                  size: 16,
                                                  color: theme.foreground)))),
                                if (open &&
                                    widget.onPull != null &&
                                    size.maxWidth >= 256)
                                  Tooltip(
                                      message: '拉取',
                                      child: InkWell(
                                          key: const ValueKey('git-graph-pull'),
                                          onTap: _canPull ? widget.onPull : null,
                                          child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: ProductIcon('arrow-down',
                                                  size: 16,
                                                  color: _canPull
                                                      ? theme.foreground
                                                      : theme['disabledForeground'])))),
                                if (open &&
                                    widget.onPublish != null &&
                                    widget.head != null &&
                                    widget.branch != 'HEAD' &&
                                    widget.tracking?.upstream == null &&
                                    size.maxWidth >= 280)
                                  Tooltip(
                                      message: '发布分支…',
                                      child: InkWell(
                                          key: const ValueKey('git-graph-publish'),
                                          onTap: _canPublish ? widget.onPublish : null,
                                          child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: Icon(Icons.cloud_upload_outlined,
                                                  size: 16,
                                                  color: _canPublish
                                                      ? theme.foreground
                                                      : theme['disabledForeground'])))),
                                if (open &&
                                    widget.onPush != null &&
                                    widget.tracking?.upstream != null &&
                                    size.maxWidth >= 280)
                                  Tooltip(
                                      message: '推送',
                                      child: InkWell(
                                          key: const ValueKey('git-graph-push'),
                                          onTap: _canPull ? widget.onPush : null,
                                          child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: ProductIcon('arrow-up',
                                                  size: 16,
                                                  color: _canPull
                                                      ? theme.foreground
                                                      : theme['disabledForeground'])))),
                                if (open &&
                                    widget.onFetchAll != null &&
                                    size.maxWidth >= 222)
                                  Tooltip(
                                      message: '从所有远端获取',
                                      child: InkWell(
                                          key: const ValueKey(
                                              'git-graph-fetch-all'),
                                          onTap: widget.isWriting?.call() == true
                                              ? null
                                              : widget.onFetchAll,
                                          child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: ProductIcon('cloud-download',
                                                  size: 16,
                                                  color: theme.foreground)))),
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
                      if (open && _notice != null && height >= 80)
                        Text(_notice!,
                            key: const ValueKey('git-graph-notice'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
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
      required this.highlight,
      required this.active,
      required this.focused,
      required this.selected,
      required this.allBadges,
      required this.palette,
      required this.onContext,
      required this.onTap});
  final GitGraphRow row;
  final GitGraphHistory history;
  final String? branch;
  final Set<String> highlight;
  final bool active, focused, selected, allBadges;
  final Map<String, int?> palette;
  final GestureTapDownCallback? onContext;
  final VoidCallback onTap;

  List<Widget> _badges(WorkbenchColors theme) {
    final refs = row.commit.refs;
    final current = row.current && refs.contains(branch);
    final groups = <String, int>{};
    final shown = refs.where(highlight.contains).toList();
    final primary = current ? branch : shown.firstOrNull;
    if (allBadges || shown.isNotEmpty) {
      for (final ref in refs) {
        if (ref == primary || (!allBadges && !highlight.contains(ref))) {
          continue;
        }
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

    final accent = Color(
        palette['scmGraph.historyItemHoverLabelForeground'] ?? 0xff181818);
    return [
      if (primary != null)
        badge(
            current
                ? 'target'
                : primary.startsWith('refs/heads/')
                    ? 'git-branch'
                    : primary.startsWith('refs/remotes/')
                        ? 'cloud'
                        : 'tag',
            accent,
            row.color,
            label: _short(primary)),
      for (final group in groups.entries)
        badge(group.key, shown.length > 1 ? accent : fg,
            shown.length > 1 ? row.color : bg,
            count: group.value),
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
            message: row.marker ? commit.subject : null,
            richMessage: row.marker
                ? null
                : WidgetSpan(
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
                        onSecondaryTapDown: onContext,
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
