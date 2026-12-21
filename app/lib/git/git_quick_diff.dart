import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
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
Map<int, QuickDiffLine> computeGitQuickDiff(GitQuickDiffInput input) {
  final options =
      LineDiffOptions(ignoreTrimWhitespace: input.ignoreTrimWhitespace);
  final primary =
      computeLineDiff(input.base.index, input.text, options: options);
  if (primary.fallbackReason != null) return const {};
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
    mark(h, false);
  }
  final head = input.base.head;
  if (head == null) return result;
  final staged = computeLineDiff(head, input.text, options: options);
  if (staged.fallbackReason != null) return result;
  var i = 0;
  for (final h in staged.hunks) {
    while (i < primary.hunks.length &&
        primary.hunks[i].modifiedEndLineExclusive < h.modifiedStartLine) {
      i++;
    }
    if (i == primary.hunks.length ||
        primary.hunks[i].modifiedStartLine > h.modifiedEndLineExclusive) {
      mark(h, true);
    }
  }
  return result;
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
    required this.child,
  });

  final GitQuickDiffSource? source;
  final int version;
  final Future<GitQuickDiffBase?> Function(
      GitQuickDiffSource, void Function(VoidCallback)) readBase;
  final String? Function() readText;
  final bool ignoreTrimWhitespace;
  final QuickDiffStyle style;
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
    if (oldWidget.source != widget.source) {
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
    bool current() => mounted && _revision == revision;
    try {
      final base =
          _base ?? await widget.readBase(source, (cancel) => _cancel = cancel);
      if (!current() || base == null) return;
      _base = base;
      final text = widget.readText();
      if (text == null || text.length > _limit || text.contains('\x00')) return;
      final lines = await compute(computeGitQuickDiff, (
        base: base,
        text: text,
        ignoreTrimWhitespace: widget.ignoreTrimWhitespace
      ));
      if (current() && lines.isNotEmpty) setState(() => _lines = lines);
    } on Exception {
      // A missing, unreadable or retired resource has no decorations.
    } finally {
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
    _revision++;
    _timer?.cancel();
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => QuickDiffScope(
        value: _lines.isEmpty ? null : EditorQuickDiff(_lines, widget.style),
        child: widget.child,
      );
}
