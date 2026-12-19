import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'code_profile_export.dart';
import 'profile_gist_export.dart';
import 'profile_gist_export_dialog.dart';
import 'user_data_profile.dart';
import 'user_data_profile_store.dart';
import '../theme/workbench_typography.dart';

class ProfileExportDialog extends StatefulWidget {
  const ProfileExportDialog({
    super.key,
    required this.store,
    required this.profile,
    required this.choosePath,
    required this.writeFile,
    this.createGistExporter = ProfileGistExporter.new,
  });

  final UserDataProfileStore store;
  final UserDataProfile profile;
  final Future<String?> Function(String suggestedPath) choosePath;
  final void Function(String path, String contents) writeFile;
  final ProfileGistExporter Function() createGistExporter;

  @override
  State<ProfileExportDialog> createState() => _ProfileExportDialogState();
}

class _ProfileExportDialogState extends State<ProfileExportDialog> {
  final _selected = ProfileResource.values.toSet();
  String? _contents;
  String? _error;
  bool _busy = false;

  void _updateSelection(VoidCallback update) {
    setState(() {
      update();
      _contents = null;
      _error = null;
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _error = switch (error) {
            FormatException(:final message) => message,
            FileSystemException(:final message) => message,
            _ => error.toString(),
          };
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() => _perform(() async {
        final contents = await renderCodeProfile(
          widget.store,
          widget.profile.id,
          _selected,
        );
        if (mounted) setState(() => _contents = contents);
      });

  Future<void> _save() => _perform(() async {
        final contents = _contents;
        if (contents == null) return;
        final home = p.dirname(widget.store.defaultProfile.location);
        final chose = await widget.choosePath(
          p.join(home, codeProfileFilename(widget.profile.name)),
        );
        if (!mounted || chose == null) return;
        final path = chose.toLowerCase().endsWith(codeProfileExtension)
            ? chose
            : '$chose$codeProfileExtension';
        widget.writeFile(path, contents);
        if (mounted) Navigator.of(context).pop(path);
      });

  Future<void> _exportGist(String contents) => _perform(() async {
        final exporter = widget.createGistExporter();
        try {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => ProfileGistExportDialog(
              filename: codeProfileFilename(widget.profile.name),
              contents: contents,
              exporter: exporter,
            ),
          );
        } finally {
          exporter.close();
        }
      });

  @override
  Widget build(BuildContext context) {
    final contents = _contents;
    final preview = contents == null
        ? null
        : String.fromCharCodes(contents.runes.take(6000));
    final all = _selected.length == ProfileResource.values.length;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text('导出配置档案 · ${widget.profile.name}'),
        content: SizedBox(
          width: 530,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckboxListTile(
                key: const ValueKey('profile-export-all'),
                contentPadding: EdgeInsets.zero,
                title: const Text('全选'),
                controlAffinity: ListTileControlAffinity.leading,
                value: all,
                onChanged: _busy
                    ? null
                    : (enabled) {
                        _updateSelection(() {
                          _selected.clear();
                          if (enabled == true) {
                            _selected.addAll(ProfileResource.values);
                          }
                        });
                      },
              ),
              for (final resource in ProfileResource.values)
                CheckboxListTile(
                  key: ValueKey('profile-export-${resource.name}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(resource.label),
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _selected.contains(resource),
                  onChanged: _busy
                      ? null
                      : (enabled) {
                          _updateSelection(() {
                            if (enabled == true) {
                              _selected.add(resource);
                            } else {
                              _selected.remove(resource);
                            }
                          });
                        },
                ),
              if (preview != null) ...[
                const Divider(),
                SizedBox(
                  height: 200,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      preview,
                      key: const ValueKey('profile-export-preview'),
                      style: WorkbenchFonts.monospaceText(),
                    ),
                  ),
                ),
                if (preview.length < contents!.length)
                  const Text('预览显示前 6,000 个字符。保存包含全部所选资源。'),
              ],
              if (_error case final error?)
                Text(
                  error,
                  key: const ValueKey('profile-export-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey('profile-export-prepare'),
            onPressed: _busy || _selected.isEmpty ? null : _preview,
            child: const Text('预览'),
          ),
          FilledButton.tonal(
            key: const ValueKey('profile-export-gist'),
            onPressed:
                _busy || contents == null ? null : () => _exportGist(contents),
            child: const Text('导出到 GitHub Gist'),
          ),
          FilledButton(
            key: const ValueKey('profile-export-save'),
            onPressed: _busy || contents == null ? null : _save,
            child: const Text('保存 .code-profile'),
          ),
        ],
      ),
    );
  }
}
