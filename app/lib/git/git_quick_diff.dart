import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute, listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import '../editor/editor_quick_diff.dart';
import '../editor/line_diff.dart';
import 'git_cli.dart';
import 'git_installation.dart';

typedef GitQuickDiffBase = ({String index, String? head});
typedef GitQuickDiffInput = ({
  GitQuickDiffBase base,
  String text,
  bool ignoreTrimWhitespace,
});
typedef GitQuickDiffSource = ({
  Object snapshot,
  String root,
  String path,
  String? head,
});

/// Compare the index first. HEAD decorations touching a working-tree change
/// are suppressed, even if the primary decoration is on an adjacent line.
/// Navigation keeps provider identities even when a secondary gutter mark
/// touches a primary one. Identical changes from both providers occur once.
class GitQuickDiffBlock {
  const GitQuickDiffBlock(
      this.start, this.end, this.secondary, this.before, this.after,
      {this.indexText});

  /// Shared with the mounted view's bounded base, never copied per hunk.
  final String? indexText;
  final int start;
  final int end;
  final bool secondary;
  final List<String> before;
  final List<String> after;
}

typedef GitQuickDiffView = ({
  Map<int, QuickDiffLine> lines,
  List<GitQuickDiffBlock> blocks,
});

GitQuickDiffBlock gitQuickDiffTarget(List<GitQuickDiffBlock> blocks, int line,
    {required bool forward, bool jump = false, GitQuickDiffBlock? opened}) {
  if (opened != null && !jump) {
    final group = blocks.where((b) => b.secondary == opened.secondary).toList();
    return group[(group.indexOf(opened) + (forward ? 1 : -1)) % group.length];
  }
  return (forward ? blocks : blocks.reversed).firstWhere(
      (b) => forward
          ? (jump ? b.start > line : b.end >= line)
          : (jump ? b.end < line : b.start <= line),
      orElse: () => forward ? blocks.first : blocks.last);
}

Map<int, QuickDiffLine> computeGitQuickDiff(GitQuickDiffInput input) =>
    computeGitQuickDiffView(input).lines;

GitQuickDiffView computeGitQuickDiffView(GitQuickDiffInput input) {
  final blocks = <GitQuickDiffBlock>[];
  final indexLines = input.base.index.split('\n');
  final newLines = input.text.split('\n');
  final primaryBlocks = <(int, int), GitQuickDiffBlock>{};
  void addBlock(LineDiffHunk h, List<String> original, bool secondary) {
    final before = original.sublist(
        h.originalStartLine - 1, h.originalEndLineExclusive - 1);
    final key = (h.modifiedStartLine, h.modifiedEndLineExclusive);
    if (secondary && listEquals(primaryBlocks[key]?.before, before)) return;
    final first = h.modifiedLineCount == 0
        ? math.max(1, h.modifiedStartLine - 1)
        : h.modifiedStartLine;
    final block = GitQuickDiffBlock(
        first,
        math.max(first, h.modifiedEndLineExclusive - 1),
        secondary,
        before,
        newLines.sublist(
            h.modifiedStartLine - 1, h.modifiedEndLineExclusive - 1),
        indexText: secondary ? null : input.base.index);
    blocks.add(block);
    if (!secondary) primaryBlocks[key] = block;
  }

  final options =
      LineDiffOptions(ignoreTrimWhitespace: input.ignoreTrimWhitespace);
  final primary =
      computeLineDiff(input.base.index, input.text, options: options);
  if (primary.fallbackReason != null) return (lines: const {}, blocks: blocks);
  final result = <int, QuickDiffLine>{};
  void mark(LineDiffHunk h, bool secondary) {
    final kind = h.modifiedLineCount == 0
        ? QuickDiffKind.deleted
        : h.originalLineCount == 0
            ? QuickDiffKind.added
            : QuickDiffKind.modified;
    final start = kind == QuickDiffKind.deleted
        ? math.max(1, h.modifiedStartLine - 1)
        : h.modifiedStartLine;
    final end = math.max(start + 1, h.modifiedEndLineExclusive);
    for (int line = start; line < end; line++) {
      result.putIfAbsent(line, () => (kind: kind, secondary: secondary));
    }
  }

  for (final h in primary.hunks) {
    addBlock(h, indexLines, false);
    mark(h, false);
  }
  final head = input.base.head;
  if (head == null) return (lines: result, blocks: blocks);
  final staged = computeLineDiff(head, input.text, options: options);
  if (staged.fallbackReason != null) return (lines: result, blocks: blocks);
  final headLines = head.split('\n');
  var i = 0;
  for (final h in staged.hunks) {
    addBlock(h, headLines, true);
    while (i < primary.hunks.length &&
        primary.hunks[i].modifiedEndLineExclusive < h.modifiedStartLine) {
      i++;
    }
    if (i == primary.hunks.length ||
        primary.hunks[i].modifiedStartLine > h.modifiedEndLineExclusive) {
      mark(h, true);
    }
  }
  blocks.sort((a, b) {
    final order = a.start.compareTo(b.start);
    return order != 0 || a.secondary == b.secondary
        ? order
        : a.secondary
            ? 1
            : -1;
  });
  return (lines: result, blocks: blocks);
}

const _limit = 512 * 1024;

Future<GitQuickDiffBase?> readGitQuickDiffBase(
    GitQuickDiffSource source,
    AlulaCore core,
    GitInstallation tool,
    void Function(VoidCallback) bindCancel) async {
  final runner = AlulaGitRunner(core);
  bindCancel(runner.close);
  final git = GitCli(
      root: source.root,
      commands: runner,
      resolveInstallation: () async => tool);
  Future<String> blob(String revision) async {
    final bytes = await git.readFileVersion(
        (commit: revision, path: source.path, exists: true),
        maxBytes: _limit);
    if (bytes.length > _limit || bytes.contains(0)) {
      throw const FormatException();
    }
    return utf8.decode(bytes).replaceAll('\r\n', '\n');
  }

  try {
    final path = p.join(source.root, source.path);
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    final index = await blob('');
    final head = source.head;
    return (index: index, head: head == null ? null : await blob(head));
  } finally {
    runner.close();
  }
}

/// Only mounted editor views own a base. Coalesce edits into one pending
/// revision behind a single in-flight comparison. Scrolling reuses the map.
class GitQuickDiffHost extends StatefulWidget {
  const GitQuickDiffHost({
    super.key,
    required this.source,
    required this.version,
    required this.readBase,
    required this.readText,
    required this.ignoreTrimWhitespace,
    required this.style,
    this.onChanged,
    this.owner,
    this.onDetach,
    this.onTap,
    required this.child,
  });

  final GitQuickDiffSource? source;
  final int version;
  final Future<GitQuickDiffBase?> Function(
      GitQuickDiffSource, void Function(VoidCallback)) readBase;
  final String? Function() readText;
  final bool ignoreTrimWhitespace;
  final QuickDiffStyle style;
  final ValueChanged<List<GitQuickDiffBlock>>? onChanged;
  final Object? owner;
  final VoidCallback? onDetach;
  final ValueChanged<int>? onTap;
  final Widget child;

  @override
  State<GitQuickDiffHost> createState() => _GitQuickDiffHostState();
}

class _GitQuickDiffHostState extends State<GitQuickDiffHost> {
  Timer? _timer;
  VoidCallback? _cancel;
  GitQuickDiffBase? _base;
  Map<int, QuickDiffLine> _lines = const {};
  int _revision = 0;
  bool _running = false;
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(GitQuickDiffHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedOwner = !identical(oldWidget.owner, widget.owner);
    if (changedOwner) oldWidget.onDetach?.call();
    if (changedOwner || oldWidget.source != widget.source) {
      _cancel?.call();
      _base = null;
    } else if (oldWidget.version == widget.version &&
        oldWidget.ignoreTrimWhitespace == widget.ignoreTrimWhitespace) {
      return;
    }
    _schedule();
  }

  void _schedule() {
    _revision++;
    _timer?.cancel();
    _pending = false;
    _lines = const {};
    if (widget.source != null) {
      _timer = Timer(const Duration(milliseconds: 220), _update);
    } else if (widget.onChanged != null && _revision > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.source == null) widget.onChanged?.call(const []);
      });
    }
  }

  Future<void> _update() async {
    if (_running) {
      _pending = true;
      return;
    }
    final source = widget.source;
    if (source == null) return;
    _running = true;
    final revision = _revision;
    List<GitQuickDiffBlock> blocks = const [];
    bool current() => mounted && _revision == revision;
    try {
      final base =
          _base ?? await widget.readBase(source, (cancel) => _cancel = cancel);
      if (!current() || base == null) return;
      _base = base;
      final text = widget.readText();
      if (text == null || text.length > _limit || text.contains('\x00')) return;
      final view = await compute(computeGitQuickDiffView, (
        base: base,
        text: text,
        ignoreTrimWhitespace: widget.ignoreTrimWhitespace
      ));
      blocks = view.blocks;
      if (current() && view.lines.isNotEmpty) {
        setState(() => _lines = view.lines);
      }
    } on Exception {
      // A missing, unreadable or retired resource has no decorations.
    } finally {
      if (current()) widget.onChanged?.call(blocks);
      _cancel = null;
      _running = false;
      if (mounted && _pending) {
        _pending = false;
        unawaited(_update());
      }
    }
  }

  @override
  void dispose() {
    widget.onDetach?.call();
    _revision++;
    _timer?.cancel();
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => QuickDiffScope(
        value: _lines.isEmpty
            ? null
            : EditorQuickDiff(_lines, widget.style, onTap: widget.onTap),
        child: widget.child,
      );
}
