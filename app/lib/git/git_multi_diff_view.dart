import 'dart:async';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:material_ui/material_ui.dart';

import '../editor/bulk_edit_multidiff_preview.dart';
import '../editor/diff_view_model.dart';
import 'git_cli.dart';
import 'git_multi_diff.dart';
import 'git_resource.dart';

class GitMultiDiffView extends StatefulWidget {
  const GitMultiDiffView(
      {super.key,
      required this.input,
      required this.git,
      required this.tabs,
      required this.onSelect,
      required this.onClose,
      required this.buffer,
      required this.open,
      required this.stage,
      this.dropStash,
      this.restoreStash,
      required this.details});
  final GitMultiInput input;
  final GitCli git;
  final List<GitMultiInput> tabs;
  final ValueChanged<GitMultiInput> onSelect;
  final VoidCallback onClose, details;
  final ValueChanged<bool>? restoreStash;
  final VoidCallback? dropStash;
  final GitMultiBufferReader buffer;
  final void Function(GitMultiResource, GitMultiSnapshot, bool edit) open;
  final ValueChanged<GitMultiResource> stage;
  @override
  State<GitMultiDiffView> createState() => GitMultiDiffViewState();
}

class GitMultiDiffViewState extends State<GitMultiDiffView> {
  static const _bar = 32.0, _open = 136.0;
  final _scroll = ScrollController(keepScrollOffset: false);
  final _focus = FocusNode(debugLabel: 'scm.multiDiff');
  final _visible = <String, _GitMultiCardState>{};
  final _pending = <String>{};
  Timer? _timer;
  int _revision = -1;
  GitMultiDiffView get config => widget;
  void focus() => _focus.requestFocus();
  GitMultiInput get _input => widget.input;
  List<GitMultiResource> get _files => _input.files;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(GitMultiDiffView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.input != _input || _revision != _input.revision) _sync();
  }

  void _sync() {
    final restore = _focus.hasFocus;
    _revision = _input.revision;
    final input = _input;
    input.selected ??= input.files.firstOrNull?.path;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && input == _input) {
        if (restore &&
            !_focus.hasFocus &&
            FocusManager.instance.primaryFocus is FocusScopeNode) {
          _focus.requestFocus();
        }
        _reveal();
      }
    });
  }

  void refreshBuffers(String absolute) {
    if (_input.group == null || _input.group == GitChangeGroup.staged) return;
    final name = _visible.keys
        .where((key) => p.equals(p.join(_input.root, key), absolute))
        .firstOrNull;
    if (name == null) return;
    _pending.add(name);
    final input = _input;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 100), () {
      if (_input == input) {
        for (final key in _pending) {
          _visible[key]?.reload();
        }
      }
      _pending.clear();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  double _extent(GitMultiResource file) =>
      _input.folded.contains(file.path) ? _bar : _open;
  void _reveal() {
    if (!_scroll.hasClients || _files.isEmpty) return;
    var offset = 0.0;
    for (final item in _files) {
      if (item.path == _input.selected) {
        final pos = _scroll.position;
        if (offset < pos.pixels ||
            offset + _extent(item) > pos.pixels + pos.viewportDimension) {
          _scroll.jumpTo(offset.clamp(0.0, pos.maxScrollExtent));
        }
        return;
      }
      offset += _extent(item);
    }
  }

  void select(String path, {bool toggle = false, bool focus = true}) {
    if (!_files.any((e) => e.path == path)) return;
    setState(() {
      _input.selected = path;
      if (toggle && !_input.folded.contains(path)) {
        _input.folded.add(path);
      } else {
        _input.folded.remove(path);
      }
    });
    if (focus) _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal();
    });
  }

  void command(String name) {
    if (_files.isEmpty) return;
    final selected = _input.selected;
    if (name == 'collapseAll' || name == 'expandAll') {
      setState(() {
        _input.folded.clear();
        if (name == 'collapseAll') {
          _input.folded.addAll(_files.map((e) => e.path));
        }
      });
      _focus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reveal();
      });
      return;
    }
    if (name == 'goToFile') {
      _visible[selected]?.open(false);
      return;
    }
    final step = name == 'goToNextChange' ? 1 : -1;
    final i = _files.indexWhere((e) => e.path == selected);
    if (_input.folded.contains(selected)) {
      select(selected!);
      return;
    }
    if (_visible[selected]?.move(step) == true) {
      _focus.requestFocus();
      _reveal();
      return;
    }
    final path = _files[(i + step) % _files.length].path;
    select(path);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _input.selected == path) _visible[path]?.edge(step);
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  @override
  Widget build(BuildContext context) {
    final input = _input;
    Widget action(String id, String title, IconData icon, VoidCallback run) =>
        IconButton(
            key: ValueKey('git-multi-$id'),
            tooltip: title,
            icon: Icon(icon, size: 16),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            onPressed: run);
    return Focus(
        focusNode: _focus,
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent ||
              event.logicalKey != LogicalKeyboardKey.f5 ||
              !HardwareKeyboard.instance.isAltPressed) {
            return KeyEventResult.ignored;
          }
          command(HardwareKeyboard.instance.isShiftPressed
              ? 'goToPreviousChange'
              : 'goToNextChange');
          return KeyEventResult.handled;
        },
        child: Column(key: const ValueKey('git-multi'), children: [
          SizedBox(
              height: 34,
              child: Row(children: [
                if (widget.tabs.length > 1)
                  PopupMenuButton<GitMultiInput>(
                      key: const ValueKey('git-multi-tabs'),
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      tooltip: '已打开的多文件比较',
                      onSelected: widget.onSelect,
                      itemBuilder: (_) => [
                            for (final t in widget.tabs)
                              PopupMenuItem(
                                  value: t,
                                  key: ValueKey('git-multi-tab-${t.id}'),
                                  child: Text(t.title))
                          ]),
                Expanded(
                    child: Text(
                        '${input.title}（${input.limited ? "仅显示前 " : ""}${_files.length} 个文件）',
                        key: const ValueKey('git-multi-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis)),
                Flexible(
                    child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          if (input.stash case final entry?) ...[
                            if (widget.restoreStash case final restore?) ...[
                              action(
                                  'stash-apply',
                                  '应用储藏（Alt 弹出）',
                                  Icons.restore,
                                  () => restore(
                                      HardwareKeyboard.instance.isAltPressed)),
                              action('stash-pop', '弹出储藏', Icons.outbox_outlined,
                                  () => restore(true)),
                            ],
                            if (widget.dropStash case final drop?)
                              action('stash-drop', '删除储藏…',
                                  Icons.delete_outline, drop),
                            Tooltip(
                              message: '${entry.branch} · ${entry.id}',
                              child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 8),
                                  child: Icon(Icons.lock_outline, size: 16)),
                            )
                          ] else if (input.group == null)
                            action('details', '提交详情', Icons.info_outline,
                                widget.details),
                          action(
                              'previous',
                              '上一处更改 (Alt+Shift+F5)',
                              Icons.arrow_upward,
                              () => command('goToPreviousChange')),
                          action('next', '下一处更改 (Alt+F5)', Icons.arrow_downward,
                              () => command('goToNextChange')),
                          action('collapse', '全部折叠', Icons.unfold_less,
                              () => command('collapseAll')),
                          action('expand', '全部展开', Icons.unfold_more,
                              () => command('expandAll')),
                        ]))),
                action('close', '关闭多文件比较', Icons.close, widget.onClose),
              ])),
          Expanded(
              child: _files.isEmpty
                  ? const Center(child: Text('没有更改。'))
                  : ListView.builder(
                      key: ValueKey('git-multi-list-${input.id}'),
                      controller: _scroll,
                      primary: false,
                      itemCount: _files.length,
                      itemExtentBuilder: (i, _) =>
                          i < _files.length ? _extent(_files[i]) : null,
                      itemBuilder: (_, i) {
                        final item = _files[i];
                        final path = item.path;
                        return _GitMultiCard(
                            key: ValueKey((input.id, path)),
                            page: this,
                            item: item,
                            input: input,
                            folded: input.folded.contains(path),
                            selected: input.selected == path);
                      })),
        ]));
  }
}

class _GitMultiCard extends StatefulWidget {
  const _GitMultiCard(
      {super.key,
      required this.page,
      required this.input,
      required this.item,
      required this.folded,
      required this.selected});
  final GitMultiDiffViewState page;
  final GitMultiInput input;
  final GitMultiResource item;
  final bool folded, selected;
  @override
  State<_GitMultiCard> createState() => _GitMultiCardState();
}

class _GitMultiCardState extends State<_GitMultiCard> {
  final _rows = ScrollController(keepScrollOffset: false);
  GitMultiReader? _reader;
  GitMultiSnapshot? _result;
  String? _error;
  final _hunks = <int>[];
  int _cursor = -1;
  int? _edge;
  String get path => widget.item.path;
  GitMultiDiffView get view => widget.page.config;

  @override
  void initState() {
    super.initState();
    widget.page._visible[path] = this;
    _load();
  }

  @override
  void didUpdateWidget(_GitMultiCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item || oldWidget.folded != widget.folded) {
      _load();
    }
  }

  @override
  void dispose() {
    if (widget.page._visible[path] == this) widget.page._visible.remove(path);
    _reader?.close();
    _rows.dispose();
    super.dispose();
  }

  void reload() {
    if (mounted && !widget.folded) setState(_load);
  }

  void _load() {
    _reader?.close();
    _reader = null;
    _result = null;
    _error = null;
    _cursor = -1;
    _hunks.clear();
    if (widget.folded) return;
    final reader = _reader = GitMultiReader(view.git);
    // Starting a Git operation publishes to the output panel. Its listeners
    // must run outside the viewport's build/layout pass.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reader == reader) unawaited(_read(reader));
    });
  }

  Future<void> _read(GitMultiReader reader) async {
    try {
      final snapshot =
          await reader.read(widget.input, widget.item, view.buffer);
      if (!mounted || reader != _reader) return;
      var changed = false;
      for (final row in snapshot.diff.rows) {
        final next = row.kind != DiffViewRowKind.unchanged;
        if (next && !changed) _hunks.add(row.rowIndex);
        changed = next;
      }
      if (widget.selected && _hunks.isNotEmpty) _cursor = 0;
      setState(() => _result = snapshot);
      final direction = _edge;
      if (direction != null) edge(direction);
    } catch (error) {
      if (mounted && reader == _reader) {
        setState(() => _error = error is GitError ? error.message : '无法读取此项。');
      }
    } finally {
      reader.close();
    }
  }

  void open(bool edit) {
    final value = _result;
    if (value == null || edit && !value.editable) return;
    view.open(widget.item, value, edit);
  }

  void edge(int step) {
    if (_result == null) {
      _edge = step;
      return;
    }
    _edge = null;
    _cursor = step == 1 ? -1 : _hunks.length;
    move(step);
  }

  bool move(int step) {
    final next = _cursor + step;
    if (next < 0 || next >= _hunks.length) return false;
    setState(() => _cursor = next);
    final offset = _hunks[next] * MultiDiffRows.extent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rows.hasClients) {
        _rows.jumpTo(offset.clamp(0.0, _rows.position.maxScrollExtent));
      }
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final value = _result;
    final error = _error;
    final item = widget.item;
    final group = widget.input.group;
    String side(String? label) => label == null
        ? '∅'
        : label.length >= 40
            ? label.substring(0, 7)
            : label;
    final label = value == null
        ? ''
        : '${side(value.leftLabel)} → ${side(value.rightLabel)}';
    final staged = group == GitChangeGroup.staged;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Material(
          color: widget.selected
              ? Theme.of(context).colorScheme.secondaryContainer
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          child: InkWell(
              key: ValueKey('git-multi-file-$path'),
              onTap: () => widget.page.select(path, toggle: true),
              child: SizedBox(
                  height: 32,
                  child: Row(children: [
                    Icon(
                        widget.folded ? Icons.chevron_right : Icons.expand_more,
                        size: 16),
                    Expanded(
                        child: Text('${item.kind}  ${item.label}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12))),
                    if (value != null)
                      Flexible(
                          child: TextButton.icon(
                              key: ValueKey('git-multi-side-$path'),
                              onPressed: () => open(value.editable),
                              icon: Icon(
                                  value.editable
                                      ? Icons.edit_outlined
                                      : Icons.lock_outline,
                                  size: 13),
                              label: Text(label,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                  style: const TextStyle(fontSize: 11)))),
                    if (group != null)
                      IconButton(
                          key: ValueKey('git-multi-index-$path'),
                          constraints: const BoxConstraints.tightFor(
                              width: 28, height: 28),
                          padding: EdgeInsets.zero,
                          tooltip: staged ? '取消暂存' : '暂存',
                          onPressed: () => view.stage(item),
                          icon: Icon(staged ? Icons.remove : Icons.add,
                              size: 15)),
                  ])))),
      if (!widget.folded)
        Expanded(
            child: error != null
                ? Center(
                    child: TextButton(
                        key: ValueKey('git-multi-error-$path'),
                        onPressed: reload,
                        child: Text('$error 点击重试')))
                : value == null
                    ? const Align(
                        alignment: Alignment.topCenter,
                        child: LinearProgressIndicator())
                    : Listener(
                        onPointerDown: (_) =>
                            widget.page.select(path, focus: false),
                        child: MultiDiffRows(
                            activeRow: widget.selected && _cursor >= 0
                                ? _hunks[_cursor]
                                : null,
                            diff: value.diff,
                            keyPrefix: 'git-multi-$path',
                            controller: _rows))),
    ]);
  }
}
