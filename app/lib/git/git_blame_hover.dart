import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'git_blame_host.dart';
import 'git_blame_inline.dart';
import 'git_cli.dart';

class GitBlameActions {
  const GitBlameActions({
    required this.revision,
    required this.shortLength,
    required this.similarity,
    required this.open,
    required this.settings,
    required this.error,
  });

  final int revision, shortLength;
  final num similarity;
  final void Function(GitCommitChanges changes, String path) open;
  final VoidCallback settings;
  final ValueChanged<String> error;

  Widget wrap(GitBlameFile file, int line, Widget label, {FocusNode? focus}) {
    if (file.at(line)?.commit == null) return label;
    // A different selection, document snapshot or repository retires both
    // the overlay and its private command owner, even on an A -> B -> A switch.
    return _CommitAnchor(
      key: ValueKey((file, line, revision)),
      file: file,
      line: line,
      actions: this,
      focus: focus,
      child: label,
    );
  }
}

class GitBlameStatus extends StatelessWidget {
  const GitBlameStatus(
      {super.key,
      required this.document,
      required this.line,
      required this.edits,
      required this.focus,
      required this.actions,
      required this.template});
  final Object document;
  final int Function() line;
  final Listenable? Function() edits;
  final FocusNode focus;
  final GitBlameActions actions;
  final String template;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: GitBlameHost.of(context),
        builder: (context, file, _) {
          if (file == null ||
              !identical(file.document, document) ||
              !file.isCurrent()) {
            return const SizedBox.shrink();
          }
          return ListenableBuilder(
            listenable: edits() ?? kAlwaysDismissedAnimation,
            builder: (context, _) => _item(file),
          );
        },
      );

  Widget _item(GitBlameFile file) {
    if (!file.isCurrent()) return const SizedBox.shrink();
    final current = line();
    final attribution = file.at(current);
    if (attribution == null) return const SizedBox.shrink();
    final text = formatGitBlame(attribution, template, actions.shortLength);
    final label = Padding(
      key: const ValueKey('git-blame-status'),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.commit, size: 15),
        const SizedBox(width: 4),
        Flexible(
            child: Text(text,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: WorkbenchFontSizes.statusBar))),
      ]),
    );
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 30) return const SizedBox.shrink();
      return attribution.commit == null
          ? Tooltip(message: 'Git 行归属信息', child: label)
          : actions.wrap(file, current, label, focus: focus);
    });
  }
}

class _CommitAnchor extends StatefulWidget {
  const _CommitAnchor(
      {required super.key,
      required this.file,
      required this.line,
      required this.actions,
      required this.focus,
      required this.child});
  final GitBlameFile file;
  final int line;
  final GitBlameActions actions;
  final FocusNode? focus;
  final Widget child;

  @override
  State<_CommitAnchor> createState() => _CommitAnchorState();
}

class _CommitAnchorState extends State<_CommitAnchor> {
  final _portal = OverlayPortalController();
  Timer? _timer;
  GitCommitDetails? _reader;
  GitCommitChanges? _changes;
  GitCommitInfo? _info;
  bool _failed = false, _opening = false;
  bool get _current =>
      mounted &&
      widget.file.isCurrent() &&
      identical(GitBlameHost.of(context).value, widget.file);

  void _enter() {
    _timer?.cancel();
    if (_portal.isShowing || _opening) return;
    _timer = Timer(const Duration(milliseconds: 300), () {
      if (!_current) return;
      _portal.show();
      HardwareKeyboard.instance.addHandler(_escape);
      unawaited(_load());
    });
  }

  void _leave() {
    _timer?.cancel();
    if (_portal.isShowing && !_opening) {
      _timer = Timer(const Duration(milliseconds: 180), _dismiss);
    }
  }

  bool _escape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    _dismiss();
    return true;
  }

  void _clear() {
    _timer?.cancel();
    HardwareKeyboard.instance.removeHandler(_escape);
    _reader?.close();
    _reader = null;
    _changes = null;
    _info = null;
    _failed = _opening = false;
  }

  void _dismiss() {
    _clear();
    if (_portal.isShowing) _portal.hide();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  Future<void> _load() async {
    final reader = _reader = GitCommitDetails(widget.file.git);
    bool live() => identical(_reader, reader) && _current;
    try {
      final info = await reader.read(widget.file.at(widget.line)!.commit!.id);
      if (!live()) return;
      setState(() => _info = info);
      final changes =
          await reader.changes(info, similarity: widget.actions.similarity);
      if (!live()) return;
      setState(() => _changes = changes);
      if (_opening) _open();
    } on Exception {
      if (!live()) return;
      setState(() => _failed = true);
      if (_opening) {
        _dismiss();
        widget.actions.error('无法读取提交，请刷新后重试。');
      }
    } finally {
      reader.close();
      if (identical(_reader, reader)) _reader = null;
    }
  }

  void _open() {
    if (!_current) return;
    _timer?.cancel();
    final changes = _changes;
    if (changes != null) {
      _dismiss();
      widget.actions
          .open(changes, widget.file.at(widget.line)!.path ?? widget.file.path);
      return;
    }
    _opening = true;
    if (!_portal.isShowing) {
      _portal.show();
      HardwareKeyboard.instance.addHandler(_escape);
    }
    if (_reader == null) {
      setState(() => _failed = false);
      unawaited(_load());
    }
  }

  Future<void> _copy() async {
    if (!_current) return;
    final id = widget.file.at(widget.line)!.commit!.id;
    _dismiss();
    try {
      await Clipboard.setData(ClipboardData(text: id));
    } on Exception {
      if (_current) widget.actions.error('无法写入剪贴板。');
    }
  }

  Widget _card(BuildContext context) {
    final line = widget.file.at(widget.line)!;
    final author = line.commit!;
    final changes = _changes;
    final short = widget.actions.shortLength;
    final date =
        formatGitBlame(line, r'${authorDateAgo} · ${authorDate}', short);
    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _leave(),
      child: TapRegion(
        onTapOutside: (_) => _dismiss(),
        child: Material(
          key: const ValueKey('git-blame-hover'),
          elevation: 6,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
              padding: const EdgeInsets.all(10),
              child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${_info?.author ?? author.author} <${_info?.email ?? author.email}>',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(date),
                      const SizedBox(height: 8),
                      Text(_info?.message ?? author.subject,
                          maxLines: 8, overflow: TextOverflow.ellipsis),
                      const Divider(),
                      if (changes != null)
                        Text(
                            '${changes.files.length} 个文件变更 · +${changes.added} −${changes.removed}')
                      else if (_failed)
                        const Text('提交详情不可用')
                      else
                        const Text('正在读取提交…'),
                      Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton.icon(
                                key: const ValueKey('git-blame-open'),
                                onPressed: _open,
                                icon: const Icon(Icons.commit, size: 16),
                                label: Text(formatGitBlame(
                                    line, r'${hashShort}', short))),
                            IconButton(
                                key: const ValueKey('git-blame-copy'),
                                tooltip: '复制提交哈希',
                                onPressed: _copy,
                                icon: const Icon(Icons.copy, size: 16)),
                            IconButton(
                                tooltip: '打开 Git 行归属设置',
                                icon: const Icon(Icons.settings, size: 16),
                                onPressed: () {
                                  if (!_current) return;
                                  _dismiss();
                                  widget.actions.settings();
                                }),
                          ]),
                    ]),
              )),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: (context, info) {
          final anchor = MatrixUtils.transformRect(
              info.childPaintTransform, Offset.zero & info.childSize);
          final size = info.overlaySize;
          final width = math.min(390.0, size.width);
          final above = anchor.top > size.height / 2;
          return Positioned(
            left: anchor.left.clamp(0.0, size.width - width),
            top: above ? null : anchor.bottom,
            bottom: above ? size.height - anchor.top : null,
            width: width,
            child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: math.max(
                        0, above ? anchor.top : size.height - anchor.bottom)),
                child: _card(context)),
          );
        },
        child: MouseRegion(
            opaque: false,
            hitTestBehavior: HitTestBehavior.translucent,
            onEnter: (_) => _enter(),
            onExit: (_) => _leave(),
            child: widget.focus == null
                ? widget.child
                : InkWell(
                    focusNode: widget.focus,
                    onTap: _open,
                    child: widget.child)),
      );
}
