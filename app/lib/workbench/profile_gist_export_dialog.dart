import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'profile_gist_export.dart';

class ProfileGistExportDialog extends StatefulWidget {
  const ProfileGistExportDialog({
    super.key,
    required this.filename,
    required this.contents,
    required this.exporter,
  });

  final String filename;
  final String contents;
  final ProfileGistExporter exporter;

  @override
  State<ProfileGistExportDialog> createState() =>
      _ProfileGistExportDialogState();
}

class _ProfileGistExportDialogState extends State<ProfileGistExportDialog> {
  String? _login;
  String? _error;
  ProfileGistExportResult? _result;
  bool _submitting = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSession());
  }

  @override
  void dispose() {
    widget.exporter.close();
    super.dispose();
  }

  Future<void> _loadSession() async {
    try {
      final login = await widget.exporter.authorize();
      if (mounted) setState(() => _login = login);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _create() async {
    if (_submitting || _result != null || _error != null) return;
    setState(() => _submitting = true);
    try {
      final created =
          await widget.exporter.create(widget.filename, widget.contents);
      if (mounted) setState(() => _result = created);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _copyLink(Uri link) async {
    await Clipboard.setData(ClipboardData(text: link.toString()));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final error = _error;
    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        title: const Text('导出到 GitHub Gist'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    key: const ValueKey('profile-gist-export-error'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                )
              else if (result != null) ...[
                const Text('已创建非公开列出的 Gist。'),
                SelectableText(
                  'Gist ID  ${result.id}',
                  key: const ValueKey('profile-gist-export-id'),
                ),
                SelectableText(
                  result.shareUrl.toString(),
                  key: const ValueKey('profile-gist-export-link'),
                ),
              ] else if (_submitting)
                const Text('正在提交所选资源…')
              else if (_login case final login?) ...[
                Text('GitHub 账号  @$login',
                    key: const ValueKey('profile-gist-export-account')),
                const Text('所选资源将保存到非公开列出的 Gist。知道链接的人可以读取。'),
              ] else
                const Text('正在检查 GitHub 会话…'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _submitting ? null : () => Navigator.of(context).pop(),
            child: Text(result == null && error == null ? '取消' : '关闭'),
          ),
          if (result != null)
            FilledButton(
              onPressed: () => _copyLink(result.shareUrl),
              child: Text(_copied ? '已复制分享链接' : '复制分享链接'),
            )
          else if (error == null && _login != null)
            FilledButton(
              key: const ValueKey('profile-gist-export-submit'),
              onPressed: _submitting ? null : _create,
              child: const Text('创建非公开 Gist'),
            ),
        ],
      ),
    );
  }
}
