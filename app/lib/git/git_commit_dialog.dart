import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../editor/diff_view_model.dart';
import '../editor/snapshot_compare_preview.dart';
import '../theme/workbench_typography.dart';
import 'git_cli.dart';

DiffViewModelResult _compare(GitCommitSnapshot text) =>
    computeDiffViewModel(text.left!, text.right!);

/// A view of immutable Git objects. Keep the existing editor and all of
/// its selections and dirty buffers underneath this route.
class GitCommitDialog extends StatefulWidget {
  const GitCommitDialog(
      {super.key,
      required this.id,
      required this.details,
      required this.retired,
      this.action,
      this.ref,
      this.expected,
      this.expectedTarget,
      required this.shortLength,
      required this.similarity});
  final String id;
  final GitCommitDetails details;
  final Future<void> retired;
  final GitCompareAction? action;
  final String? ref, expected;
  final GitGraphRef? expectedTarget;
  final int shortLength;
  final num similarity;

  @override
  State<GitCommitDialog> createState() => _GitCommitDialogState();
}

class _GitCommitDialogState extends State<GitCommitDialog> {
  GitCommitInfo? _info;
  GitCommitChanges? _changes;
  GitComparison? _comparison;
  GitCompareMode _mode = GitCompareMode.graph;
  GitCommitFile? _file;
  DiffViewModelResult? _diff;
  String? _text, _error, _parent;
  bool _busy = true;
  int _serial = 0;
  String _short(String id) =>
      id.substring(0, widget.shortLength.clamp(1, id.length));
  bool _valid(int serial) =>
      mounted && !widget.details.closed && _serial == serial;

  @override
  void initState() {
    super.initState();
    widget.retired.then((_) {
      if (!mounted) return;
      setState(() {
        _serial++;
        _busy = false;
        _changes = null;
        _comparison = null;
        _info = null;
        _file = null;
        _diff = null;
        _text = null;
        _error = '提交选择已失效，请关闭后重新选择。';
      });
    });
    unawaited(_read());
  }

  @override
  void dispose() {
    widget.details.close();
    super.dispose();
  }

  Future<void> _read() async {
    final serial = ++_serial;
    try {
      final info = await widget.details.read(widget.id);
      if (!_valid(serial)) return;
      _info = info;
      if (widget.action != null) {
        await _compareMode(GitCompareMode.graph);
      } else {
        await _select(info.parents.firstOrNull);
      }
    } catch (_) {
      if (!_valid(serial)) return;
      setState(() {
        _busy = false;
        _error = '无法读取提交对象，提交可能已不存在。';
      });
    }
  }

  Future<void> _compareMode(GitCompareMode mode) async {
    final serial = ++_serial;
    setState(() {
      _mode = mode;
      _busy = true;
      _error = null;
      _changes = null;
    });
    try {
      final result = await widget.details.compare(_info!, widget.action!,
          ref: widget.ref,
          expected: _comparison?.source.tip ?? widget.expected,
          expectedTarget: widget.expectedTarget,
          mode: mode,
          similarity: widget.similarity);
      if (!_valid(serial)) return;
      setState(() {
        _comparison = result;
        _changes = result.changes;
      });
    } catch (error) {
      if (_valid(serial)) {
        setState(
            () => _error = error is GitError ? error.message : '无法比较所选版本。');
      }
    } finally {
      if (_valid(serial)) setState(() => _busy = false);
    }
  }

  Future<void> _select(String? parent) async {
    final serial = ++_serial;
    setState(() {
      _parent = parent;
      _changes = null;
      _error = null;
      _busy = true;
    });
    try {
      final changes = await widget.details
          .changes(_info!, parent: parent, similarity: widget.similarity);
      if (!_valid(serial)) return;
      setState(() => _changes = changes);
    } catch (error) {
      if (_valid(serial)) {
        setState(() => _error = '无法读取变更，请检查父提交对象是否存在。$error');
      }
    } finally {
      if (_valid(serial)) setState(() => _busy = false);
    }
  }

  Future<void> _open(GitCommitFile file) async {
    if (_busy || _changes == null) return;
    final serial = ++_serial;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await widget.details.snapshot(_changes!, file);
      if (!_valid(serial)) return;
      if (text.left != null && text.right != null) {
        final diff = text.left!.length + text.right!.length > 32768
            ? await compute(_compare, text)
            : _compare(text);
        if (!_valid(serial)) return;
        if (diff.fallbackReason != null) throw GitError('文件超过逐行比较上限。');
        _diff = diff;
      } else {
        _text = text.left ?? text.right;
      }
      setState(() => _file = file);
    } catch (error) {
      if (_valid(serial)) setState(() => _error = '无法读取文件快照。$error');
    } finally {
      if (_valid(serial)) setState(() => _busy = false);
    }
  }

  void _back() => setState(() {
        _file = null;
        _text = null;
        _diff = null;
      });

  Future<void> _copy(String value) async {
    if (widget.details.closed) return;
    try {
      await Clipboard.setData(ClipboardData(text: value));
    } catch (_) {
      if (mounted && !widget.details.closed) {
        setState(() => _error = '无法写入剪贴板。');
      }
    }
  }

  Widget _header(GitCommitInfo? info) => Row(children: [
        const SizedBox(width: 16),
        Expanded(
            child: Text(
                widget.action != null
                    ? (_comparison?.title ?? widget.action!.title)
                    : info == null
                        ? '提交详情'
                        : '${_short(info.id)} - ${info.subject}',
                key: const ValueKey('git-details-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium)),
        if (info != null) ...[
          IconButton(
              key: const ValueKey('git-details-copy-id'),
              tooltip: '复制提交 ID',
              onPressed: () => _copy(info.id),
              icon: const Icon(Icons.copy, size: 16)),
          IconButton(
              key: const ValueKey('git-details-copy-message'),
              tooltip: '复制提交消息',
              onPressed: () => _copy(info.message),
              icon: const Icon(Icons.content_copy, size: 16)),
        ],
        IconButton(
            key: const ValueKey('git-details-close'),
            tooltip: '关闭提交详情',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, size: 18))
      ]);

  Widget _summary(GitCommitInfo info, GitCommitChanges? changes) {
    if (widget.action != null) {
      final comparison = _comparison;
      return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              for (final mode in GitCompareMode.values)
                ChoiceChip(
                    key: ValueKey('git-compare-${mode.name}'),
                    label: Text(mode.label),
                    selected: _mode == mode,
                    onSelected: _busy ? null : (_) => _compareMode(mode)),
            ]),
            const SizedBox(height: 8),
            if (comparison != null && changes != null) ...[
              SelectableText('左侧  ${comparison.left}',
                  key: const ValueKey('git-compare-left')),
              SelectableText('右侧  ${comparison.right}',
                  key: const ValueKey('git-compare-right')),
              if (comparison.ancestor != null)
                SelectableText('共同祖先  ${comparison.ancestor}',
                    key: const ValueKey('git-compare-ancestor-id')),
              const SizedBox(height: 6),
              if (_mode == GitCompareMode.graph)
                const Text('按共同祖先列出更改，文件预览使用左右两端。'),
              Text(
                  '${changes.files.length} 个文件  +${changes.added}  −${changes.removed}',
                  key: const ValueKey('git-details-count')),
            ],
          ]));
    }
    final date = info.timestamp.toLocal().toString().split('.').first;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SelectableText('${info.author} <${info.email}>  ·  $date',
              key: const ValueKey('git-details-author')),
          SelectableText(info.id, key: const ValueKey('git-details-id')),
          const SizedBox(height: 8),
          SelectableText(info.message,
              key: const ValueKey('git-details-message')),
          const SizedBox(height: 8),
          Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (info.parents.isEmpty)
                  const Text('初始提交 · 与空树比较')
                else
                  PopupMenuButton<String>(
                      key: const ValueKey('git-details-parent'),
                      tooltip: '选择父提交',
                      initialValue: _parent,
                      onSelected: _select,
                      itemBuilder: (_) => [
                            for (final (i, id) in info.parents.indexed)
                              PopupMenuItem(
                                  value: id,
                                  child: Text('父提交 ${i + 1} · ${_short(id)}')),
                          ],
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                              '父提交 ${info.parents.indexOf(_parent!) + 1} · ${_short(_parent!)} ▾'))),
                if (changes != null)
                  Text(
                      '${changes.files.length} 个文件  +${changes.added}  −${changes.removed}',
                      key: const ValueKey('git-details-count')),
              ])
        ]));
  }

  Widget _overview() {
    final info = _info;
    final changes = _changes;
    final error = _error;
    return Dialog(
        key: const ValueKey('git-details'),
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
            width: 760,
            height: 570,
            child: Column(children: [
              _header(info),
              const Divider(height: 1),
              if (_busy) const LinearProgressIndicator(),
              if (info != null)
                Flexible(
                    flex: 2,
                    child: SingleChildScrollView(
                        child: SizedBox(
                            width: double.infinity,
                            child: _summary(info, changes)))),
              if (error != null)
                Flexible(
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: Text(error,
                            key: const ValueKey('git-details-error')))),
              if (changes != null) ...[
                const Divider(height: 1),
                Expanded(
                    flex: 3,
                    child: changes.files.isEmpty
                        ? Center(
                            child: Text(widget.action == null
                                ? '此提交没有文件更改。'
                                : '所选版本之间没有更改。'))
                        : ListView.builder(
                            key: ValueKey('git-details-files-$_parent'),
                            itemExtent: 32,
                            itemCount: changes.files.length,
                            itemBuilder: (context, i) {
                              final file = changes.files[i];
                              return InkWell(
                                  key:
                                      ValueKey('git-details-file-${file.path}'),
                                  onTap: _busy ? null : () => _open(file),
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16),
                                      child: Row(children: [
                                        SizedBox(
                                            width: 24, child: Text(file.kind)),
                                        Expanded(
                                            child: Tooltip(
                                                message: file.label,
                                                child: Text(file.label,
                                                    maxLines: 1,
                                                    overflow: TextOverflow
                                                        .ellipsis))),
                                        Text(file.submodule
                                            ? '子模块'
                                            : file.binary
                                                ? '二进制'
                                                : '+${file.added}  −${file.removed}'),
                                      ])));
                            }))
              ]
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file == null) return _overview();
    final diff = _diff;
    String label(GitFileVersion version) =>
        '${version.path} (${_short(version.commit)})';
    if (diff != null) {
      return SnapshotComparePreview(
          title: file.label,
          originalLabel: label(file.before!),
          modifiedLabel: label(file.after!),
          diff: diff,
          onClose: _back,
          closeTooltip: '返回提交详情',
          keyPrefix: 'git-details-diff');
    }
    return Dialog(
        key: const ValueKey('git-details-snapshot'),
        child: SizedBox(
            width: 920,
            height: 640,
            child: Column(children: [
              Row(children: [
                IconButton(
                    key: const ValueKey('git-details-back'),
                    tooltip: '返回提交详情',
                    onPressed: _back,
                    icon: const Icon(Icons.arrow_back, size: 18)),
                Expanded(
                    child: Text('${label(file.after ?? file.before!)} · 只读',
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
              ]),
              const Divider(height: 1),
              Expanded(
                  child: Align(
                      alignment: Alignment.topLeft,
                      child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(_text!,
                              key: const ValueKey('git-details-text'),
                              style: TextStyle(
                                  fontFamily: WorkbenchFonts.editorFamily(),
                                  fontFamilyFallback:
                                      WorkbenchFonts.editorFallback())))))
            ])));
  }
}
