import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../search/search_service.dart';
import 'breadcrumb_navigation.dart';

enum _ResultAction { openBeside, copyMatch, copyPath }

String workspaceSearchMatchClipboardText(SearchHit hit) {
  final lines = hit.lineText.split(RegExp(r'\r?\n'));
  if (lines.length > 1 && lines.last.isEmpty) lines.removeLast();
  final prefixes = [
    '${hit.line},${(hit.matchRanges.firstOrNull?.startUtf16 ?? 0) + 1}',
    for (var index = 1; index < lines.length; index++) '${hit.line + index}',
  ];
  final width = prefixes.fold<int>(0,
      (longest, prefix) => prefix.length > longest ? prefix.length : longest);
  return [
    for (var index = 0; index < lines.length; index++)
      '${prefixes[index]}: ${' ' * (width - prefixes[index].length)}${lines[index]}',
  ].join('\n');
}

enum _Sort {
  path('路径'),
  name('文件名'),
  type('扩展名'),
  modified('最近修改'),
  countDescending('匹配数降序'),
  countAscending('匹配数升序');

  const _Sort(this.label);
  final String label;
}

enum _Kind { root, folder, file, match, context }

typedef _Id = ({
  _Kind kind,
  String root,
  String path,
  int line,
  int start,
  int end,
});

class _Row {
  _Row(this.id, this.label, {this.line});

  final _Id id;
  final String label;
  final SearchResultLine? line;
  final children = <_Row>[];
  int count = 0;

  bool get isGroup => line == null;
}

_Id _groupId(_Kind kind, String root, String path) =>
    (kind: kind, root: root, path: path, line: 0, start: 0, end: 0);

_Id _lineId(SearchResultLine line) {
  final range = line is SearchHit ? line.matchRanges.firstOrNull : null;
  return (
    kind: line is SearchHit ? _Kind.match : _Kind.context,
    root: line.root!,
    path: line.path,
    line: line.line,
    start: range?.startUtf16 ?? -1,
    end: range?.endUtf16 ?? -1,
  );
}

/// Projects bounded streaming results into stable folder, file and match rows.
class WorkspaceSearchResults extends StatefulWidget {
  const WorkspaceSearchResults({
    super.key,
    required this.lines,
    required this.roots,
    required this.preview,
    required this.open,
    required this.header,
    required this.searching,
    required this.refreshing,
    required this.searched,
    required this.limit,
    required this.truncated,
    this.backend,
    this.outcome,
    this.openBeside,
    this.openFocused,
    this.previewReplace,
    this.allowFileReplacePreview = false,
  });

  final List<SearchResultLine> lines;
  final Map<String, String> roots;
  final Widget Function(SearchResultLine) preview;
  final ValueChanged<SearchResultLine> open;
  final ValueChanged<SearchResultLine>? openBeside;
  final ValueChanged<SearchResultLine>? openFocused;
  final ValueChanged<List<SearchHit>>? previewReplace;
  final bool allowFileReplacePreview;
  final Widget header;
  final bool searching;
  final bool refreshing;
  final bool searched;
  final int limit;
  final bool truncated;
  final String? backend;
  final String? outcome;

  @override
  WorkspaceSearchResultsState createState() => WorkspaceSearchResultsState();
}

class WorkspaceSearchResultsState extends State<WorkspaceSearchResults> {
  List<SearchResultLine> visibleResultLines() => [
        for (final (row, _) in _project(includeCollapsed: true).rows)
          if (row.line case final line?) line,
      ];

  List<SearchHit> visibleHits() => [
        for (final (row, _) in _project(includeCollapsed: true).rows)
          if (row.line case final SearchHit hit) hit,
      ];

  final _collapsed = <_Id>{};
  final _dismissed = <_Id>{};
  final _modified = <_Id, DateTime?>{};
  final _focus = FocusNode(debugLabel: '搜索结果');
  final _scroll = ScrollController();
  _Id? _active;
  bool _tree = false;
  _Sort _sort = _Sort.path;
  var _statGeneration = 0;
  bool hasMatches = false;

  @override
  void didUpdateWidget(WorkspaceSearchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lines, widget.lines)) {
      _collapsed.clear();
      _dismissed.clear();
      _active = null;
      _statGeneration++;
      _modified.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _readFileTimes(Iterable<_Row> files) {
    final generation = _statGeneration;
    for (final file in files) {
      final id = file.id;
      if (_modified.containsKey(id)) continue;
      _modified[id] = null;
      File(p.join(id.root, id.path)).lastModified().then<void>((value) {
        if (mounted && generation == _statGeneration) {
          setState(() => _modified[id] = value);
        }
      }, onError: (Object _) {});
    }
  }

  int _compare(_Row left, _Row right) {
    if (left.id.kind != right.id.kind) {
      return left.id.kind.index.compareTo(right.id.kind.index);
    }
    final byPath = compareBreadcrumbFileNames(left.id.path, right.id.path);
    final leftTime = _modified[left.id];
    final rightTime = _modified[right.id];
    final byType = compareBreadcrumbFileNames(
        p.extension(left.label), p.extension(right.label));
    return switch (_sort) {
      _Sort.path => byPath,
      _Sort.name => compareBreadcrumbFileNames(left.label, right.label),
      _Sort.type => byType == 0
          ? compareBreadcrumbFileNames(left.label, right.label)
          : byType,
      _Sort.modified when leftTime != null && rightTime != null =>
        rightTime.compareTo(leftTime),
      _Sort.modified => byPath,
      _Sort.countDescending => _sortCount(right).compareTo(_sortCount(left)),
      _Sort.countAscending => _sortCount(left).compareTo(_sortCount(right)),
    };
  }

  int _sortCount(_Row row) =>
      row.id.kind == _Kind.folder ? row.children.length : row.count;

  Iterable<_Row> _ordered(List<_Row> rows) {
    final indexed = rows.indexed.toList()
      ..sort((a, b) {
        final result = _compare(a.$2, b.$2);
        return result == 0 ? a.$1.compareTo(b.$1) : result;
      });
    return indexed.map((entry) => entry.$2);
  }

  ({
    List<(_Row, int)> rows,
    int files,
    int count,
  }) _project({bool includeCollapsed = false}) {
    final files = <_Id, _Row>{};
    final roots = <String, _Row>{};
    final folders = <_Id, _Row>{};
    var total = 0;
    bool hidden(_Id id) {
      if (_dismissed.contains(id) ||
          _dismissed.contains(_groupId(_Kind.root, id.root, ''))) {
        return true;
      }
      var directory = p.dirname(id.path);
      while (directory != '.' && directory != p.dirname(directory)) {
        if (_dismissed.contains(_groupId(_Kind.folder, id.root, directory))) {
          return true;
        }
        directory = p.dirname(directory);
      }
      return false;
    }

    for (final line in widget.lines) {
      final id = _lineId(line);
      if (_dismissed.contains(id)) continue;
      final fileId = _groupId(_Kind.file, id.root, id.path);
      if (hidden(fileId)) continue;
      final file =
          files.putIfAbsent(fileId, () => _Row(fileId, p.basename(id.path)));
      file.children.add(_Row(id, '', line: line));
      if (line is SearchHit) file.count += line.matchCount;
    }
    files.removeWhere((_, row) => row.count == 0);
    if (_sort == _Sort.modified) _readFileTimes(files.values);

    for (final file in files.values) {
      final root = file.id.root;
      final rootRow = roots.putIfAbsent(
          root,
          () =>
              _Row(_groupId(_Kind.root, root, ''), widget.roots[root] ?? root));
      rootRow.count += file.count;
      total += file.count;
      var parent = rootRow;
      var directory = '';
      for (final component in p.split(p.dirname(file.id.path))) {
        if (component == '.') continue;
        directory = p.join(directory, component);
        final key = _groupId(_Kind.folder, root, directory);
        final current = parent;
        parent = folders.putIfAbsent(key, () {
          final folder = _Row(key, component);
          current.children.add(folder);
          return folder;
        });
        parent.count += file.count;
      }
      parent.children.add(file);
    }

    Iterable<_Row> downstreamFiles(_Row row) sync* {
      yield* row.children.where((child) => child.id.kind == _Kind.file);
      for (final child in row.children) {
        if (child.id.kind == _Kind.folder) yield* downstreamFiles(child);
      }
    }

    Iterable<_Row> children(_Row row) => _ordered(
          !_tree && row.id.kind == _Kind.root
              ? downstreamFiles(row).toList()
              : row.children,
        );

    final rows = <(_Row, int)>[];
    void visit(_Row row, int depth) {
      rows.add((row, depth));
      if (!includeCollapsed && _collapsed.contains(row.id)) return;
      if (row.id.kind == _Kind.file) {
        row.children.sort((a, b) {
          final line = a.id.line.compareTo(b.id.line);
          return line != 0 ? line : a.id.start.compareTo(b.id.start);
        });
        rows.addAll(row.children.map((line) => (line, depth + 1)));
      } else {
        for (final child in children(row)) {
          visit(child, depth + 1);
        }
      }
    }

    for (final root in widget.roots.keys) {
      final row = roots[root];
      if (row == null) continue;
      if (roots.length > 1) {
        visit(row, 0);
      } else {
        for (final child in children(row)) {
          visit(child, 0);
        }
      }
    }
    return (
      rows: rows,
      files: files.length,
      count: total,
    );
  }

  double _height(_Row row) {
    final text = row.line?.lineText;
    if (text == null) return 36;
    return text.contains('\n') ? 70 : 52;
  }

  void _reveal(int index, List<(_Row, int)> rows) {
    if (!_scroll.hasClients || index < 0) return;
    final start =
        rows.take(index).fold(0.0, (sum, row) => sum + _height(row.$1));
    final end = start + _height(rows[index].$1);
    final viewport = _scroll.position.viewportDimension;
    final offset = _scroll.offset;
    final target = start < offset ? start : end - viewport;
    if (start < offset || end > offset + viewport) {
      _scroll.jumpTo(target.clamp(0, _scroll.position.maxScrollExtent));
    }
  }

  void _select(_Row row, {bool activate = false}) {
    _focus.requestFocus();
    setState(() {
      _active = row.id;
      if (activate && row.isGroup && !_collapsed.remove(row.id)) {
        _collapsed.add(row.id);
      }
    });
    final line = row.line;
    if (activate && line != null) widget.open(line);
  }

  void moveMatch({required bool forward}) {
    if (!mounted || widget.refreshing) return;
    final rows = _project(includeCollapsed: true).rows;
    final selected = rows.indexWhere((item) => item.$1.id == _active);
    final step = forward ? 1 : -1;
    final start = selected < 0 ? (forward ? -1 : rows.length) : selected;
    for (var offset = 1; offset <= rows.length; offset++) {
      final index = (start + step * offset) % rows.length;
      final (row, depth) = rows[index];
      final line = row.line;
      if (line is! SearchHit) continue;
      setState(() {
        _active = row.id;
        var ancestorDepth = depth;
        for (var i = index - 1; i >= 0 && ancestorDepth > 0; i--) {
          final (ancestor, level) = rows[i];
          if (level >= ancestorDepth) continue;
          _collapsed.remove(ancestor.id);
          ancestorDepth = level;
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _active != row.id) return;
        final visible = _project().rows;
        _reveal(visible.indexWhere((item) => item.$1.id == row.id), visible);
      });
      (widget.openFocused ?? widget.open)(line);
      return;
    }
  }

  void _dismiss(_Row row, List<(_Row, int)> before) {
    final old = before.indexWhere((item) => item.$1.id == (_active ?? row.id));
    setState(() {
      _dismissed.add(row.id);
      final remaining = _project().rows;
      if (remaining.any((item) => item.$1.id == _active)) return;
      final surviving = remaining.map((item) => item.$1.id).toSet();
      final previous = before.take(old < 0 ? 0 : old).map((item) => item.$1.id);
      final next = before.skip(old + 1).map((item) => item.$1.id);
      final kind = old < 0 ? row.id.kind : before[old].$1.id.kind;
      final candidates = [...next, ...previous.toList().reversed];
      _active = candidates
              .where((id) => id.kind == kind && surviving.contains(id))
              .firstOrNull ??
          remaining.elementAtOrNull(old.clamp(0, remaining.length))?.$1.id ??
          remaining.lastOrNull?.$1.id;
    });
    _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final rows = _project().rows;
        _reveal(rows.indexWhere((item) => item.$1.id == _active), rows);
      }
    });
  }

  KeyEventResult _key(KeyEvent event, List<(_Row, int)> rows) {
    if (event is KeyUpEvent || rows.isEmpty) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final index = rows
        .indexWhere((item) => item.$1.id == _active)
        .clamp(0, rows.length - 1);
    final (row, depth) = rows[index];
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final next = (index + (key == LogicalKeyboardKey.arrowDown ? 1 : -1))
          .clamp(0, rows.length - 1);
      _select(rows[next].$1);
      _reveal(next, rows);
    } else if (key == LogicalKeyboardKey.keyC && _copyKey(row)) {
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (row.line case final line?) {
        final keyboard = HardwareKeyboard.instance;
        final beside = keyboard.isControlPressed || keyboard.isMetaPressed;
        (beside
            ? widget.openBeside ?? widget.open
            : widget.openFocused ?? widget.open)(line);
      } else {
        _select(row, activate: true);
      }
    } else if (key == LogicalKeyboardKey.delete ||
        (key == LogicalKeyboardKey.backspace &&
            HardwareKeyboard.instance.isMetaPressed)) {
      if (row.id.kind == _Kind.context) return KeyEventResult.ignored;
      _dismiss(row, rows);
    } else if (key == LogicalKeyboardKey.arrowRight && row.isGroup) {
      if (_collapsed.contains(row.id)) {
        _select(row, activate: true);
      } else if (index + 1 < rows.length && rows[index + 1].$2 > depth) {
        _select(rows[index + 1].$1);
        _reveal(index + 1, rows);
      }
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      if (row.isGroup && !_collapsed.contains(row.id)) {
        _select(row, activate: true);
      } else {
        final parent = rows
            .take(index < 0 ? 0 : index)
            .toList()
            .lastIndexWhere((item) => item.$2 < depth);
        if (parent >= 0) {
          _select(rows[parent].$1);
          _reveal(parent, rows);
        }
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  bool _copyKey(_Row row) {
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final path = keyboard.isAltPressed &&
        (command || (Platform.isWindows && keyboard.isShiftPressed));
    if (path) {
      _actOnRow(row, _ResultAction.copyPath);
      return true;
    }
    if (command && row.line is SearchHit) {
      _actOnRow(row, _ResultAction.copyMatch);
      return true;
    }
    return false;
  }

  void _actOnRow(_Row row, _ResultAction action) {
    switch (action) {
      case _ResultAction.openBeside:
        if (row.line case final line?) (widget.openBeside ?? widget.open)(line);
      case _ResultAction.copyMatch:
        if (row.line case final SearchHit hit) {
          Clipboard.setData(
              ClipboardData(text: workspaceSearchMatchClipboardText(hit)));
        }
      case _ResultAction.copyPath:
        Clipboard.setData(
            ClipboardData(text: p.normalize(p.join(row.id.root, row.id.path))));
    }
  }

  Future<void> _showResultActions(_Row row, Offset position) async {
    _select(row);
    final lines = widget.lines;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<_ResultAction>(
      context: context,
      position: RelativeRect.fromSize(
          overlay.globalToLocal(position) & Size.zero, overlay.size),
      items: [
        if (row.line != null)
          const PopupMenuItem(
              value: _ResultAction.openBeside, child: Text('在侧边打开')),
        if (row.line is SearchHit)
          const PopupMenuItem(
              value: _ResultAction.copyMatch, child: Text('复制匹配')),
        const PopupMenuItem(value: _ResultAction.copyPath, child: Text('复制路径')),
      ],
    );
    if (mounted &&
        action != null &&
        identical(widget.lines, lines) &&
        !widget.refreshing) {
      _actOnRow(row, action);
    }
  }

  Widget _resultRow(_Row row, int depth, List<(_Row, int)> rows) {
    final path = row.id.path;
    final group = row.isGroup;
    final collapsed = _collapsed.contains(row.id);
    final label = widget.roots[row.id.root];
    final location =
        widget.roots.length > 1 && label != null ? '$label/$path' : path;
    return GestureDetector(
        onSecondaryTapDown: (event) =>
            _showResultActions(row, event.globalPosition),
        child: Tooltip(
          message: p.join(row.id.root, path),
          child: Material(
            type: MaterialType.transparency,
            child: ListTile(
              key: ValueKey(row.id),
              selected:
                  _focus.hasFocus && (_active ?? rows.first.$1.id) == row.id,
              selectedTileColor: const Color(0x554E86CC),
              contentPadding:
                  EdgeInsets.only(left: 8 + 8.0 * depth.clamp(0, 6), right: 2),
              dense: true,
              minVerticalPadding: 0,
              minLeadingWidth: 16,
              leading: group
                  ? Icon(collapsed ? Icons.chevron_right : Icons.expand_more,
                      size: 16)
                  : null,
              title: group
                  ? Text(row.label, overflow: TextOverflow.ellipsis)
                  : widget.preview(row.line!),
              subtitle: !group
                  ? Text('$location · 行 ${row.id.line}',
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 10, color: Colors.grey.shade500))
                  : row.id.kind == _Kind.file &&
                          !_tree &&
                          p.dirname(path) != '.'
                      ? Text(p.dirname(path), overflow: TextOverflow.ellipsis)
                      : null,
              trailing: row.id.kind == _Kind.context
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (group)
                          Text('${row.count}',
                              style: const TextStyle(fontSize: 10)),
                        if (widget.previewReplace case final preview?
                            when row.line is SearchHit ||
                                (row.id.kind == _Kind.file &&
                                    widget.allowFileReplacePreview))
                          IconButton(
                            tooltip: row.line is SearchHit
                                ? '预览替换此匹配'
                                : '预览替换此文件',
                            icon: const Icon(Icons.find_replace, size: 14),
                            onPressed: () => preview([
                              if (row.line case final SearchHit hit) hit
                              else
                                for (final child in row.children)
                                  if (child.line case final SearchHit hit) hit,
                            ]),
                            visualDensity: VisualDensity.compact,
                          ),
                        IconButton(
                          tooltip: '移除此搜索结果',
                          icon: const Icon(Icons.close, size: 14),
                          onPressed: () => _dismiss(row, rows),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
              onTap: () {
                final keyboard = HardwareKeyboard.instance;
                if (row.line != null &&
                    (keyboard.isControlPressed ||
                        keyboard.isMetaPressed ||
                        keyboard.isAltPressed)) {
                  _select(row);
                  _actOnRow(row, _ResultAction.openBeside);
                } else {
                  _select(row, activate: true);
                }
              },
            ),
          ),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final (:rows, :files, :count) = _project();
    hasMatches = count > 0 && !widget.refreshing;
    final description =
        '${widget.backend == null ? '' : '${widget.backend} · '}$count 个匹配，$files 个文件';
    final summary =
        count == 0 && widget.searched ? '无搜索结果 · $description' : description;
    final status = widget.refreshing
        ? '正在更新编辑缓冲区的搜索结果…'
        : widget.outcome ??
            (widget.searching && count == 0
                ? '搜索中…'
                : widget.truncated
                    ? '$summary · 已达 ${widget.limit} 个匹配的上限'
                    : summary);
    return LayoutBuilder(builder: (context, constraints) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight:
                    (constraints.maxHeight - 24).clamp(0, double.infinity)),
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  widget.header,
                  Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                          child: Text(status,
                              key: const ValueKey('search-status'),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: Colors.grey.shade500, fontSize: 11)),
                        ),
                      ),
                      if (files > 0 && !widget.refreshing) ...[
                        IconButton(
                          tooltip: _tree ? '显示为文件列表' : '显示为文件夹树',
                          icon: Icon(
                              _tree ? Icons.list : Icons.account_tree_outlined,
                              size: 16),
                          onPressed: () => setState(() {
                            _tree = !_tree;
                            if (_active?.kind == _Kind.folder && !_tree) {
                              _active = null;
                            }
                          }),
                          visualDensity: VisualDensity.compact,
                        ),
                        PopupMenuButton<_Sort>(
                          tooltip: '排序搜索结果',
                          initialValue: _sort,
                          icon: const Icon(Icons.sort, size: 16),
                          onSelected: (value) => setState(() {
                            _sort = value;
                            _statGeneration++;
                            _modified.clear();
                          }),
                          itemBuilder: (_) => [
                            for (final order in _Sort.values)
                              PopupMenuItem(
                                  value: order, child: Text(order.label)),
                          ],
                        ),
                      ],
                    ],
                  ),
                  const Divider(height: 1),
                ],
              ),
            ),
          ),
          Expanded(
            child: Focus(
              focusNode: _focus,
              canRequestFocus: rows.isNotEmpty && !widget.refreshing,
              onFocusChange: (_) => setState(() {}),
              onKeyEvent: (_, event) => _key(event, rows),
              child: ExcludeFocus(
                child: widget.refreshing || rows.isEmpty
                    ? const SizedBox.shrink()
                    : ListView.builder(
                        controller: _scroll,
                        itemExtentBuilder: (index, _) =>
                            _height(rows[index].$1),
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final (row, depth) = rows[index];
                          return _resultRow(row, depth, rows);
                        },
                      ),
              ),
            ),
          ),
        ],
      );
    });
  }
}
