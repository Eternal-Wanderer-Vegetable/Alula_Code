import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'profile_extension_inventory.dart';
import 'profile_extension_state.dart';
import 'user_data_profile.dart';
import 'user_data_profile_store.dart';

class ProfileExtensionsEditor extends StatefulWidget {
  const ProfileExtensionsEditor({
    super.key,
    required this.store,
    required this.profile,
  });

  final UserDataProfileStore store;
  final UserDataProfile profile;

  @override
  State<ProfileExtensionsEditor> createState() =>
      _ProfileExtensionsEditorState();
}

class _ProfileExtensionsEditorState extends State<ProfileExtensionsEditor> {
  ProfileExtensionState? _state;
  List<ProfileExtensionInstallation> _inventory = const [];
  String _query = '';
  String? _error;
  bool _busy = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load(DefaultAssetBundle.of(context));
  }

  Future<void> _load(AssetBundle assets) async {
    try {
      final inventory = await readProfileExtensionInventory(
        assets,
        widget.store.localExtensionsDirectory,
      );
      final state = await widget.store.loadExtensions(widget.profile.id);
      if (!mounted) return;
      setState(() {
        _inventory = inventory;
        _state = state;
        _busy = false;
      });
    } on Exception catch (error) {
      _showError(error);
    }
  }

  void _showError(Exception error) {
    if (!mounted) return;
    setState(() {
      _error = error is FormatException ? error.message : error.toString();
      _busy = false;
    });
  }

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      final updated = await widget.store.loadExtensions(widget.profile.id);
      if (!mounted) return;
      setState(() {
        _state = updated;
        _busy = false;
      });
    } on Exception catch (error) {
      _showError(error);
    }
  }

  Future<void> _import() async {
    final contents = await showDialog<String>(
      context: context,
      builder: (context) => const _ImportExtensionSelectionDialog(),
    );
    if (!mounted || contents == null) return;
    await _change(
        () => widget.store.importExtensions(widget.profile.id, contents));
  }

  Future<void> _copy() async {
    final state = _state;
    if (state == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: state.toPortableJson()));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已复制档案扩展清单')),
        );
      }
    } on PlatformException catch (error) {
      _showError(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final installed = {
      for (final extension in _inventory) extension.id: extension
    };
    final visible = {
      ...installed.keys,
      ...?state?.ids,
    }.where((id) {
      final name =
          installed[id]?.displayName ?? state?.selection(id)?.displayName;
      return id.contains(_query) ||
          (name?.toLowerCase().contains(_query) ?? false);
    }).toList()
      ..sort();

    return AlertDialog(
      title: Text('扩展 · ${widget.profile.name}'),
      content: SizedBox(
        width: 620,
        height: 390,
        child: Column(
          children: [
            TextField(
              key: const ValueKey('profile-extension-filter'),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '按名称或标识查找扩展',
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(error,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (state == null && _busy)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else
              Expanded(
                child: ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) =>
                      _row(visible[index], installed[visible[index]], state),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('profile-extension-import'),
          onPressed: _busy || state == null ? null : _import,
          child: const Text('导入清单'),
        ),
        TextButton(
          onPressed: _busy || state == null ? null : _copy,
          child: const Text('复制清单'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _row(String id, ProfileExtensionInstallation? local,
      ProfileExtensionState? state) {
    final reference = state?.selection(id);
    final shared = state?.shared.containsKey(id) == true;
    final builtIn = local?.bundled == true;
    final requested = state?.isEnabled(id, builtIn: builtIn) == true;
    final supported =
        local?.available == true && local!.supportsVersion(reference);
    final availability = switch (local) {
      null => '本机缺失 · 待扩展管理服务安装',
      _ when !local.supportsVersion(reference) => '可用版本 ${local.version}',
      _ when local.bundled && !local.available => '固定版清单 · 当前暂无可用贡献',
      _ when !local.available => '本机 ${local.version} · 当前暂无可用贡献',
      _ when local.bundled => '随附片段 · ${local.version}',
      _ => '本机片段 · ${local.version}',
    };
    final status = [
      availability,
      if (reference?.version case final version?) '要求 $version',
      if (reference?.preRelease == true) '预发行',
      if (shared) '所有档案',
      if (supported)
        requested ? '已启用' : '未启用'
      else if (reference != null)
        requested ? '请求启用' : '请求禁用',
    ].join(' · ');
    return ListTile(
      key: ValueKey('profile-extension-$id'),
      title: Text(local?.displayName ?? reference?.displayName ?? id),
      subtitle:
          Text('$id\n$status', maxLines: 3, overflow: TextOverflow.ellipsis),
      trailing: state == null || local == null || (builtIn && !local.available)
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  key: ValueKey('profile-extension-enabled-$id'),
                  value: requested,
                  onChanged: _busy
                      ? null
                      : (enabled) => _change(() => widget.store
                          .setExtensionEnabled(
                              widget.profile.id, local.reference, enabled)),
                ),
                if (local.canShare && (shared || reference != null))
                  PopupMenuButton<bool>(
                    key: ValueKey('profile-extension-actions-$id'),
                    enabled: !_busy,
                    onSelected: (enabled) => _change(
                      () => widget.store.setExtensionShared(
                        widget.profile.id,
                        local.reference,
                        enabled,
                      ),
                    ),
                    itemBuilder: (_) => [
                      CheckedPopupMenuItem(
                        key: ValueKey('profile-extension-share-$id'),
                        checked: shared,
                        value: !shared,
                        child: const Text('将扩展应用于所有配置档案'),
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}

class _ImportExtensionSelectionDialog extends StatefulWidget {
  const _ImportExtensionSelectionDialog();

  @override
  State<_ImportExtensionSelectionDialog> createState() =>
      _ImportExtensionSelectionDialogState();
}

class _ImportExtensionSelectionDialogState
    extends State<_ImportExtensionSelectionDialog> {
  final _contents = TextEditingController();

  @override
  void dispose() {
    _contents.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('导入扩展清单'),
        content: SizedBox(
          width: 540,
          child: TextField(
            key: const ValueKey('profile-extension-import-json'),
            controller: _contents,
            autofocus: true,
            minLines: 6,
            maxLines: 10,
            decoration: const InputDecoration(hintText: '粘贴扩展清单的 JSON 数组'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_contents.text),
            child: const Text('合并清单'),
          ),
        ],
      );
}
