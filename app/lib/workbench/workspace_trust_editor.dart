import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../workspace/local_file_uri.dart';
import 'workspace_state.dart';
import 'workspace_trust.dart';

const manageWorkspaceTrustCommandId = 'workbench.trust.manage';
const manageWorkspaceTrustTitle = '管理工作区信任';

enum TrustChoice { allow, always, never }

Future<TrustChoice?> showTrustConfirmation(
  BuildContext context,
  String title,
  String message,
  String action, {
  bool parentPreferences = false,
}) =>
    showDialog<TrustChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          if (parentPreferences) ...[
            TextButton(
              onPressed: () => Navigator.pop(context, TrustChoice.never),
              child: const Text('从不提示父仓库'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, TrustChoice.always),
              child: const Text('始终打开父仓库'),
            ),
          ],
          FilledButton(
            onPressed: () => Navigator.pop(context, TrustChoice.allow),
            child: Text(action),
          ),
        ],
      ),
    );

class WorkspaceTrustEditor extends StatefulWidget {
  const WorkspaceTrustEditor({
    super.key,
    required this.roots,
    required this.workspaceFilePath,
    required this.store,
    required this.pickFolder,
    required this.isCurrentWorkspace,
    this.reloadTrust,
    required this.isTrusted,
  });

  final WorkspaceRoots roots;
  final String? workspaceFilePath;
  final WorkspaceTrustStore store;
  final Future<String?> Function() pickFolder;
  final bool Function() isCurrentWorkspace;
  final Future<WorkspaceTrustSnapshot> Function()? reloadTrust;
  final bool Function(WorkspaceTrustSnapshot) isTrusted;

  @override
  State<WorkspaceTrustEditor> createState() => _WorkspaceTrustEditorState();
}

class _WorkspaceTrustEditorState extends State<WorkspaceTrustEditor> {
  final _addFolderFocus = FocusNode();
  WorkspaceTrustSnapshot? _snapshot;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _addFolderFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final snapshot = await widget.store.load();
    if (mounted) setState(() => _snapshot = snapshot);
  }

  Future<void> _applyTrustChange(Future<void> change) async {
    final reloadTrust = widget.reloadTrust ?? widget.store.load;
    await change;
    final snapshot = await reloadTrust();
    if (mounted) setState(() => _snapshot = snapshot);
  }

  List<String> get _workspacePaths => [
        ...widget.roots.paths,
        if (widget.workspaceFilePath case final path?) path,
      ];

  Future<void> _runChange(Future<void> Function() change) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await change();
    } on FileSystemException {
      _error = '无法更新信任设置，请检查文件夹和应用数据目录后重试。';
    } on FormatException {
      _error = '路径或信任记录格式无效。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final accepted =
        await showTrustConfirmation(context, title, message, action);
    return accepted == TrustChoice.allow && mounted;
  }

  Future<void> _addFolder() => _runChange(() async {
        final path = await widget.pickFolder();
        if (!mounted || path == null) return;
        if (!p.isAbsolute(path) || !await Directory(path).exists()) {
          _error = '请输入存在的本地文件夹的绝对路径。';
          return;
        }
        if (!mounted) return;
        await _applyTrustChange(widget.store.setTrust(path, trusted: true));
      });

  Future<void> _removeGrant(String path) => _runChange(() async {
        if (!await _confirm(
          '移除信任条目？',
          '$path\n\n依赖此条目的工作区及子文件夹可能失去信任。',
          '移除',
        )) {
          return;
        }
        await _applyTrustChange(widget.store.setTrust(path, trusted: false));
        if (mounted) _addFolderFocus.requestFocus();
      });

  Future<void> _setWorkspaceTrust(bool trusted, List<String> paths) =>
      _runChange(() async {
        if (!await _confirm(
          trusted ? '信任当前工作区？' : '撤销当前文件夹的信任？',
          trusted
              ? '以下路径将加入信任列表。请确认你信任这些路径的内容。\n\n'
                  '${paths.join('\n')}'
              : '${paths.single}\n\n依赖此条目的工作区及子文件夹可能失去信任。',
          trusted ? '信任' : '撤销信任',
        )) {
          return;
        }
        if (!widget.isCurrentWorkspace()) {
          _error = '当前工作区已变化。请重新打开信任管理。';
          return;
        }
        await _applyTrustChange(
          widget.store.setTrustForPaths(paths, trusted: trusted),
        );
        if (mounted) _addFolderFocus.requestFocus();
      });

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final paths = _workspacePaths;
    final trusted = snapshot == null ? null : widget.isTrusted(snapshot);
    final canChangeTrust = snapshot != null &&
        paths.isNotEmpty &&
        (trusted == false ||
            (widget.workspaceFilePath == null &&
                !widget.roots.isUntitled &&
                paths.length == 1 &&
                snapshot.canRevokeFolder(paths.single)));
    void changeTrust() => _setWorkspaceTrust(trusted == false, paths);

    final entries =
        snapshot?.trustedUris.map(localPathFromFileUri).toList() ?? [];
    entries.sort();
    final isMacOS = defaultTargetPlatform == TargetPlatform.macOS;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        child: SizedBox(
          width: 720,
          height: 540,
          child: CallbackShortcuts(
            bindings: {
              if (canChangeTrust)
                SingleActivator(
                  LogicalKeyboardKey.enter,
                  control: !isMacOS,
                  meta: isMacOS,
                ): changeTrust,
            },
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          manageWorkspaceTrustTitle,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭信任管理',
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (snapshot == null)
                    const LinearProgressIndicator()
                  else
                    Expanded(
                      child: ListView.builder(
                        itemCount: 1 + entries.length,
                        itemBuilder: (context, index) {
                          if (index > 0) {
                            final path = entries[index - 1];
                            return ListTile(
                              key: ValueKey(path),
                              title: Text(path),
                              trailing: IconButton(
                                tooltip: '移除 $path',
                                onPressed: () => _removeGrant(path),
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  paths.isEmpty
                                      ? '当前没有打开工作区'
                                      : trusted == true
                                          ? '当前工作区受信任'
                                          : '当前工作区未受信任',
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              for (final path in paths)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(_describeSource(snapshot, path)),
                                ),
                              if (canChangeTrust)
                                FilledButton(
                                  onPressed: changeTrust,
                                  child: Text(trusted == true
                                      ? '撤销当前文件夹的信任'
                                      : '信任当前工作区'),
                                ),
                              if (trusted == true &&
                                  paths.isNotEmpty &&
                                  !canChangeTrust)
                                const Text('可在下方移除授予信任的条目。'),
                              const Divider(),
                              Text('可信文件夹和工作区',
                                  style: theme.textTheme.titleMedium),
                              OutlinedButton(
                                autofocus: true,
                                focusNode: _addFolderFocus,
                                onPressed: _addFolder,
                                child: const Text('添加可信文件夹'),
                              ),
                              if (entries.isEmpty) const Text('尚无信任条目。'),
                            ],
                          );
                        },
                      ),
                    ),
                  if (_error case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _describeSource(WorkspaceTrustSnapshot snapshot, String path) {
    final source = snapshot.sourceForUri(localFileUri(path));
    return '$path\n信任来源：${source == null ? '无' : localPathFromFileUri(source)}';
  }
}
