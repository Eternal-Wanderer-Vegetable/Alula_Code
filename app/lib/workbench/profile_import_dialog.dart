import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'code_profile_export.dart';
import 'code_profile_import.dart';
import 'profile_import_payload.dart';
import 'profile_import_progress.dart';
import 'user_data_profile.dart';
import 'user_data_profile_store.dart';

class ProfileImportDialog extends StatefulWidget {
  const ProfileImportDialog({
    super.key,
    required this.store,
    required this.profiles,
    this.draft,
  });

  final UserDataProfileStore store;
  final List<UserDataProfile> profiles;
  final ProfileImportDraft? draft;

  @override
  State<ProfileImportDialog> createState() => _ProfileImportDialogState();
}

class _ProfileImportDialogState extends State<ProfileImportDialog> {
  late final _home = p.dirname(widget.store.defaultProfile.location);
  late final _path = TextEditingController(text: _home);
  late final _name = TextEditingController(text: widget.draft?.payload.name);
  late final _selected = <ProfileResource>{...?widget.draft?.payload.resources};
  late Future<List<FileSystemEntity>> _files = _list(_home);
  late ProfileImportPayload? _payload = widget.draft?.payload;
  String? _error;
  ProfileImportProgress? _progress;
  bool _busy = false;

  @override
  void dispose() {
    _path.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<List<FileSystemEntity>> _list(String folder) async {
    final entries = await Directory(folder)
        .list(followLinks: false)
        .where((entry) =>
            entry is Directory ||
            entry.path.toLowerCase().endsWith(codeProfileExtension))
        .take(256)
        .toList();
    return entries
      ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      await action();
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _error = switch (error) {
            ProfileImportException() => error.toString(),
            _ when _progress != null =>
              ProfileImportException(_progress!, error).toString(),
            FormatException(:final message) => message,
            FileSystemException(:final message, :final path) =>
              path == null ? message : '$message ($path)',
            _ => error.toString(),
          };
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(String value) => _perform(() async {
        final path = value.trim();
        if (path.isEmpty) throw const FormatException('请选择本地配置档案文件。');
        if (await FileSystemEntity.type(path) ==
            FileSystemEntityType.directory) {
          if (mounted) {
            setState(() {
              _path.text = path;
              _files = _list(path);
            });
          }
          return;
        }
        if (!path.toLowerCase().endsWith(codeProfileExtension)) {
          throw const FormatException('请选择 .code-profile 文件。');
        }
        final payload = await readCodeProfile(path);
        if (!mounted) return;
        setState(() {
          _path.text = path;
          _payload = payload;
          _name.text = payload.name;
          _selected
            ..clear()
            ..addAll(payload.resources);
        });
      });

  void _trackProgress(ProfileImportProgress progress) {
    if (mounted) setState(() => _progress = progress);
  }

  Future<void> _apply() => _perform(() async {
        _trackProgress(
            (phase: ProfileImportPhase.confirmation, resource: null));
        final payload = _payload;
        if (payload == null) return;
        final name = _name.text.trim();
        if (name == widget.store.defaultProfile.name) {
          throw const FormatException('请输入其他名称，以保留默认档案。');
        }
        final current = await widget.store.load();
        if (!mounted) return;
        final existing =
            current.where((profile) => profile.name == name).firstOrNull;
        if (existing != null) {
          final selected = _selected.difference(existing.useDefaultResources);
          if (selected.isEmpty) {
            throw const FormatException('请选择至少一项可导入的资源。');
          }
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('更新档案「$name」？'),
              content: Text(
                '将应用 ${selected.map((resource) => resource.label).join('、')}。',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  key: const ValueKey('profile-import-replace'),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('更新选中资源'),
                ),
              ],
            ),
          );
          if (!mounted || confirmed != true) return;
        }
        final imported = await widget.store.importCodeProfile(
          payload,
          name: name,
          selected: _selected,
          replaceId: existing?.id,
          onProgress: _trackProgress,
        );
        if (mounted) Navigator.of(context).pop(imported);
      });

  void _view(ProfileImportPayload payload, ProfileResource resource) {
    final content = switch (resource) {
      ProfileResource.snippets =>
        const JsonEncoder.withIndent('  ').convert(payload.snippets),
      ProfileResource.globalState =>
        const JsonEncoder.withIndent('  ').convert(payload.uiState),
      ProfileResource.extensions => const JsonEncoder.withIndent('  ').convert(
          payload.extensions.values.map((value) => value.toJson()).toList(),
        ),
      _ => payload.documents[resource] ?? '此资源没有正文。',
    };
    final preview = String.fromCharCodes(content.runes.take(4000));
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(resource.label),
        content: SizedBox(
          width: 510,
          height: 280,
          child: SingleChildScrollView(child: SelectableText(preview)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final payload = _payload;
    final inherited = widget.profiles
            .where((profile) => profile.name == _name.text.trim())
            .firstOrNull
            ?.useDefaultResources ??
        const <ProfileResource>{};
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(payload == null ? '打开 .code-profile' : '导入配置档案'),
        scrollable: true,
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (payload == null) ...[
                TextField(
                  key: const ValueKey('profile-import-path'),
                  controller: _path,
                  enabled: !_busy,
                  decoration: const InputDecoration(labelText: '文件或目录路径'),
                  onSubmitted: _open,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 220,
                  child: FutureBuilder<List<FileSystemEntity>>(
                    future: _files,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) return const Text('无法读取当前目录。');
                      final entries = snapshot.data;
                      if (entries == null) {
                        return const Center(child: LinearProgressIndicator());
                      }
                      return ListView(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.arrow_upward),
                            title: const Text('上一级'),
                            onTap: _busy
                                ? null
                                : () => _open(p.dirname(_path.text)),
                          ),
                          for (final entry in entries)
                            ListTile(
                              leading: Icon(entry is Directory
                                  ? Icons.folder_outlined
                                  : Icons.description_outlined),
                              title: Text(p.basename(entry.path)),
                              onTap: _busy ? null : () => _open(entry.path),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ] else ...[
                Text(widget.draft?.source ?? p.basename(_path.text)),
                TextField(
                  key: const ValueKey('profile-import-name'),
                  controller: _name,
                  enabled: !_busy,
                  decoration: const InputDecoration(labelText: '档案名称'),
                  onChanged: (_) => setState(() => _error = null),
                ),
                if (payload.unknownFields.isNotEmpty)
                  Text('已忽略 ${payload.unknownFields.length} 个未知字段。'),
                for (final resource in payload.resources)
                  CheckboxListTile(
                    key: ValueKey('profile-import-${resource.name}'),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: Text(resource.label),
                    subtitle: inherited.contains(resource)
                        ? const Text('沿用默认档案')
                        : null,
                    secondary: IconButton(
                      tooltip: '查看${resource.label}',
                      icon: const Icon(Icons.visibility_outlined),
                      onPressed: _busy ? null : () => _view(payload, resource),
                    ),
                    value: _selected.contains(resource) &&
                        !inherited.contains(resource),
                    onChanged: _busy || inherited.contains(resource)
                        ? null
                        : (enabled) {
                            setState(() {
                              if (enabled == true) {
                                _selected.add(resource);
                              } else {
                                _selected.remove(resource);
                              }
                            });
                          },
                  ),
              ],
              if (_busy)
                if (_progress case final progress?)
                  Text(
                    [
                      progress.phase.label,
                      if (progress.resource case final resource?) resource,
                    ].join(' · '),
                    key: const ValueKey('profile-import-progress'),
                  ),
              if (_error case final error?)
                Text(
                  error,
                  key: const ValueKey('profile-import-error'),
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
          if (payload != null && widget.draft == null)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _payload = null;
                        _error = null;
                      }),
              child: const Text('重新选择文件'),
            ),
          FilledButton(
            key: ValueKey(payload == null
                ? 'profile-import-preview'
                : 'profile-import-apply'),
            onPressed: _busy
                ? null
                : payload == null
                    ? () => _open(_path.text)
                    : _selected.difference(inherited).isEmpty
                        ? null
                        : _apply,
            child: Text(payload == null ? '打开' : '导入所选资源'),
          ),
        ],
      ),
    );
  }
}
