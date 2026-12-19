import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'profile_export_dialog.dart';
import 'profile_extensions_editor.dart';
import 'profile_import_dialog.dart';
import 'profile_import_payload.dart';
import 'profile_url_import_picker.dart';
import 'user_data_profile.dart';
import 'user_data_profile_store.dart';

const profilesEditorName = '配置档案';
const profilesEditorUri = 'alula://profiles';

const _profileIcons = {
  UserDataProfile.defaultIcon: (Icons.settings_outlined, '默认'),
  'code': (Icons.code, '代码'),
  'terminal': (Icons.terminal, '终端'),
  'book': (Icons.menu_book_outlined, '书本'),
  'beaker': (Icons.science_outlined, '实验'),
  'cloud': (Icons.cloud_outlined, '云'),
  'database': (Icons.storage, '数据库'),
  'star-empty': (Icons.star_border, '星标'),
};

IconData _iconFor(String icon) =>
    (_profileIcons[icon] ?? _profileIcons[UserDataProfile.defaultIcon]!).$1;

String _profileError(Exception error) => switch (error) {
      FormatException(:final message) => message,
      FileSystemException(:final message) => '无法写入或读取配置档案：$message',
      _ => error.toString(),
    };

class UserDataProfilesEditor extends StatefulWidget {
  const UserDataProfilesEditor({
    super.key,
    required this.store,
    required this.settingsPath,
    required this.keybindingsPath,
    required this.onOpenResource,
    required this.chooseExportPath,
    required this.writeExportFile,
    required this.onSelect,
    this.onProfileSaved,
    required this.selectedId,
    required this.activeId,
    this.workspace,
    this.onSwitch,
    this.focusNode,
  });

  final UserDataProfileStore store;
  final String Function() settingsPath;
  final String Function() keybindingsPath;
  final Future<void> Function(UserDataProfile profile)? onProfileSaved;
  final ValueChanged<bool> onOpenResource;
  final Future<String?> Function(String suggestedPath) chooseExportPath;
  final void Function(String path, String contents) writeExportFile;
  final ValueChanged<String> onSelect;
  final String selectedId;
  final String activeId;
  final String? workspace;
  final Future<void> Function(UserDataProfile profile)? onSwitch;
  final FocusNode? focusNode;

  @override
  State<UserDataProfilesEditor> createState() => _UserDataProfilesEditorState();
}

class _UserDataProfilesEditorState extends State<UserDataProfilesEditor> {
  final _selectionFocus = FocusNode(debugLabel: 'Selected profile');
  late List<UserDataProfile> _profiles;
  String _selectedId = UserDataProfile.defaultId;
  String? _readError;
  String? _actionError;
  bool _busy = true;
  bool _showUrlImport = false;

  @override
  void initState() {
    super.initState();
    _profiles = [widget.store.defaultProfile];
    _reload(select: widget.selectedId);
  }

  @override
  void dispose() {
    _selectionFocus.dispose();
    super.dispose();
  }

  Future<void> _reload({String? select}) async {
    try {
      final loaded =
          await widget.store.load(activeTemporaryId: widget.activeId);
      if (!mounted) return;
      final requested = select ?? _selectedId;
      setState(() {
        _profiles = loaded;
        _selectedId = loaded.any((profile) => profile.id == requested)
            ? requested
            : UserDataProfile.defaultId;
        _readError = null;
        _busy = false;
      });
      if (select != null) {
        widget.onSelect(_selectedId);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _selectionFocus.requestFocus();
        });
      }
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _readError = _profileError(error);
        _busy = false;
      });
    }
  }

  Future<void> _edit(
    UserDataProfile? profile, {
    bool retain = false,
    UserDataProfile? copyFrom,
  }) async {
    final route = DialogRoute<UserDataProfile>(
      context: context,
      builder: (context) => _ProfileDetailsDialog(
        store: widget.store,
        profile: profile,
        retain: retain,
        workspace: widget.workspace,
        copyFrom: copyFrom,
        sources: _profiles,
      ),
    );
    final saved = await Navigator.of(context).push(route);
    await route.completed;
    if (!mounted || saved == null) return;
    setState(() {
      _actionError = null;
      _busy = true;
    });
    await widget.onProfileSaved?.call(saved);
    if (mounted) await _reload(select: saved.id);
  }

  Future<void> _export(UserDataProfile profile) async {
    final path = await showDialog<String>(
      context: context,
      builder: (_) => ProfileExportDialog(
        store: widget.store,
        profile: profile,
        choosePath: widget.chooseExportPath,
        writeFile: widget.writeExportFile,
      ),
    );
    if (!mounted || path == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已导出配置档案到 $path')),
    );
  }

  Future<void> _import({ProfileImportDraft? draft}) async {
    final saved = await showDialog<UserDataProfile>(
      context: context,
      builder: (_) => ProfileImportDialog(
        store: widget.store,
        profiles: _profiles,
        draft: draft,
      ),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _busy = true;
      if (draft != null) _showUrlImport = false;
    });
    await widget.onProfileSaved?.call(saved);
    if (mounted) await _reload(select: saved.id);
  }

  Future<void> _remove(UserDataProfile profile) async {
    final route = DialogRoute<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除配置档案'),
        content: Text('删除「${profile.name}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    final confirmed = await Navigator.of(context).push(route);
    await route.completed;
    if (!mounted || confirmed != true) return;
    setState(() {
      _actionError = null;
      _busy = true;
    });
    try {
      await widget.store.remove(profile.id);
      if (mounted) await _reload(select: UserDataProfile.defaultId);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _actionError = _profileError(error);
        _busy = false;
      });
    }
  }

  Future<void> _switch(UserDataProfile profile) async {
    setState(() => _busy = true);
    try {
      await widget.onSwitch?.call(profile);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _selectionFocus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _profiles.firstWhere((item) => item.id == _selectedId);
    return Focus(
      focusNode: widget.focusNode,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Wrap(
                alignment: WrapAlignment.end,
                children: [
                  if (_readError != null)
                    TextButton(onPressed: _reload, child: const Text('重试')),
                  TextButton(
                    key: const ValueKey('profile-import-open'),
                    onPressed: _busy || _readError != null ? null : _import,
                    child: const Text('导入配置档案'),
                  ),
                  if (!_showUrlImport)
                    TextButton(
                      key: const ValueKey('profile-import-url-open'),
                      onPressed: _busy || _readError != null
                          ? null
                          : () => setState(() => _showUrlImport = true),
                      child: const Text('从 URL 导入'),
                    ),
                  TextButton(
                    key: const ValueKey('profile-copy-open'),
                    onPressed: _busy || _readError != null
                        ? null
                        : () => _edit(null, copyFrom: selected),
                    child: const Text('复制配置档案'),
                  ),
                  FilledButton(
                    onPressed:
                        _busy || _readError != null ? null : () => _edit(null),
                    child: const Text('新建空白档案'),
                  ),
                ],
              ),
            ),
            if (_showUrlImport)
              ProfileUrlImportPicker(
                enabled: !_busy && _readError == null,
                onPreview: (draft) => _import(draft: draft),
                onClose: () => setState(() => _showUrlImport = false),
              ),
            const Divider(height: 1),
            Expanded(
                child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: ListView(
                    children: [
                      for (final profile in _profiles)
                        ListTile(
                          key: ValueKey(profile.id),
                          focusNode: selected.id == profile.id
                              ? _selectionFocus
                              : null,
                          enabled: !_busy,
                          selected: selected.id == profile.id,
                          leading: Icon(_iconFor(profile.icon)),
                          title: Text(profile.name),
                          subtitle:
                              profile.isTemporary ? const Text('临时档案') : null,
                          trailing: profile.id == widget.activeId
                              ? const Tooltip(
                                  message: '当前配置档案',
                                  child: Icon(Icons.check),
                                )
                              : null,
                          onTap: () => setState(() {
                            _selectedId = profile.id;
                            _actionError = null;
                            widget.onSelect(profile.id);
                          }),
                        ),
                    ],
                  ),
                ),
                const VerticalDivider(),
                Expanded(
                  flex: 3,
                  child: ListView(
                    children: [
                      if (widget.onSwitch != null &&
                          selected.id != widget.activeId)
                        ListTile(
                          title: const Text('在此窗口使用'),
                          leading: const Icon(Icons.swap_horiz),
                          enabled: !_busy && _readError == null,
                          onTap: () => _switch(selected),
                        ),
                      if (selected.id == widget.activeId) ...[
                        ListTile(
                          title: const Text('用户设置'),
                          subtitle: Text(widget.settingsPath()),
                          onTap: () => widget.onOpenResource(false),
                        ),
                        ListTile(
                          title: const Text('用户键盘快捷方式'),
                          subtitle: Text(widget.keybindingsPath()),
                          onTap: () => widget.onOpenResource(true),
                        ),
                      ],
                      ListTile(
                        key: const ValueKey('profile-manage-extensions'),
                        title: const Text('扩展'),
                        subtitle: selected.useDefaultResources
                                .contains(ProfileResource.extensions)
                            ? const Text('使用默认档案的扩展')
                            : null,
                        leading: const Icon(Icons.extension_outlined),
                        enabled: !_busy && _readError == null,
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => ProfileExtensionsEditor(
                            store: widget.store,
                            profile: selected,
                          ),
                        ),
                      ),
                      if (!selected.isDefault) ...[
                        ListTile(
                          title: const Text('编辑名称和图标'),
                          subtitle: const Text('可分别共享默认档案的资源'),
                          leading: const Icon(Icons.edit_outlined),
                          enabled: !_busy,
                          onTap: () => _edit(selected),
                        ),
                      ],
                      if (selected.isTemporary)
                        ListTile(
                          title: const Text('保留配置档案'),
                          leading: const Icon(Icons.save_outlined),
                          enabled: !_busy,
                          onTap: () => _edit(selected, retain: true),
                        )
                      else if (!selected.isDefault)
                        ListTile(
                          title: const Text('删除配置档案'),
                          leading: const Icon(Icons.delete_outline),
                          subtitle: selected.id == widget.activeId
                              ? const Text('切换到其他配置档案后可删除')
                              : null,
                          enabled: !_busy && selected.id != widget.activeId,
                          onTap: () => _remove(selected),
                        ),
                      ListTile(
                        key: const ValueKey('profile-export-open'),
                        title: const Text('导出配置档案'),
                        leading: const Icon(Icons.file_download_outlined),
                        enabled: !_busy && _readError == null,
                        onTap: () => _export(selected),
                      ),
                      if ((_readError ?? _actionError) case final error?)
                        Text(error,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                    ],
                  ),
                ),
              ],
            )),
          ],
        ),
      ),
    );
  }
}

class _ProfileDetailsDialog extends StatefulWidget {
  const _ProfileDetailsDialog({
    required this.store,
    required this.profile,
    required this.retain,
    required this.workspace,
    required this.copyFrom,
    required this.sources,
  });

  final UserDataProfileStore store;
  final UserDataProfile? profile;
  final bool retain;
  final String? workspace;
  final UserDataProfile? copyFrom;
  final List<UserDataProfile> sources;

  @override
  State<_ProfileDetailsDialog> createState() => _ProfileDetailsDialogState();
}

class _ProfileDetailsDialogState extends State<_ProfileDetailsDialog> {
  late UserDataProfile? _source = widget.copyFrom;
  late final _name = TextEditingController(
    text: _source == null ? widget.profile?.name : _copyName(_source!),
  );
  late String _icon =
      _source?.icon ?? widget.profile?.icon ?? UserDataProfile.defaultIcon;
  final _copyChoices = {
    for (final resource in ProfileResource.values)
      resource: ProfileCopyChoice.copy,
  };

  late final _initialResources =
      widget.profile?.useDefaultResources ?? const <ProfileResource>{};
  late final _sharedResources = Set<ProfileResource>.of(_initialResources);
  String? _error;
  bool _saving = false;

  String _copyName(UserDataProfile source) => '${source.name}（副本）';

  void _changeSource(String? id) {
    if (id == null) return;
    final source = widget.sources.firstWhere((profile) => profile.id == id);
    setState(() {
      if (_name.text == _copyName(_source!)) _name.text = _copyName(source);
      if (_icon == _source!.icon) _icon = source.icon;
      _source = source;
      _error = null;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final source = _source;
      final saved = source == null
          ? await widget.store.save(
              id: widget.profile?.id,
              name: _name.text,
              icon: _icon,
              retainTemporary: widget.retain,
              workspace: widget.workspace,
              resourceInheritance: {
                for (final resource in ProfileResource.values)
                  if (_sharedResources.contains(resource) !=
                      _initialResources.contains(resource))
                    resource: _sharedResources.contains(resource),
              },
            )
          : await widget.store.copyProfile(
              sourceId: source.id,
              name: _name.text,
              icon: _icon,
              choices: _copyChoices,
            );
      if (mounted) Navigator.of(context).pop(saved);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _profileError(error);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          source != null
              ? '复制配置档案'
              : widget.retain
                  ? '保留配置档案'
                  : widget.profile == null
                      ? '新建空白档案'
                      : '编辑配置档案',
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (source != null) ...[
                DropdownButtonFormField<String>(
                  key: const ValueKey('profile-copy-source'),
                  initialValue: source.id,
                  decoration: const InputDecoration(labelText: '复制来源'),
                  isExpanded: true,
                  items: [
                    for (final item in widget.sources)
                      DropdownMenuItem(value: item.id, child: Text(item.name)),
                  ],
                  onChanged: _saving ? null : _changeSource,
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const ValueKey('profile-name'),
                controller: _name,
                autofocus: true,
                enabled: !_saving,
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(labelText: '名称', errorText: _error),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('profile-icon'),
                initialValue: _icon,
                decoration: const InputDecoration(labelText: '图标'),
                items: [
                  for (final MapEntry(key: id, value: (icon, label))
                      in _profileIcons.entries)
                    DropdownMenuItem(
                      value: id,
                      child: Row(
                        children: [
                          Icon(icon),
                          const SizedBox(width: 8),
                          Text(label)
                        ],
                      ),
                    ),
                  if (!_profileIcons.containsKey(_icon))
                    DropdownMenuItem(value: _icon, child: Text(_icon)),
                ],
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value != null) setState(() => _icon = value);
                      },
              ),
              const SizedBox(height: 8),
              for (final resource in ProfileResource.values)
                if (source != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: DropdownButtonFormField<ProfileCopyChoice>(
                      key: ValueKey('profile-copy-${resource.name}'),
                      initialValue: _copyChoices[resource],
                      decoration: InputDecoration(labelText: resource.label),
                      items: [
                        for (final choice in ProfileCopyChoice.values)
                          DropdownMenuItem(
                              value: choice, child: Text(choice.label)),
                      ],
                      onChanged: _saving
                          ? null
                          : (choice) {
                              if (choice != null) {
                                setState(() => _copyChoices[resource] = choice);
                              }
                            },
                    ),
                  )
                else
                  CheckboxListTile(
                    key: ValueKey('profile-use-default-${resource.name}'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text('使用默认档案的${resource.label}'),
                    value: _sharedResources.contains(resource),
                    onChanged: _saving
                        ? null
                        : (enabled) => setState(() {
                              if (enabled == true) {
                                _sharedResources.add(resource);
                              } else {
                                _sharedResources.remove(resource);
                              }
                            }),
                  ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(source == null ? '保存' : '创建副本'),
          ),
        ],
      ),
    );
  }
}
