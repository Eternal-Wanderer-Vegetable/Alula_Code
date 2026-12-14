part of 'workbench_page.dart';

typedef _TypeScriptSdkState = ({
  String? requested,
  String? actual,
  String version,
  int generation,
  String serverPath,
  TypeScriptAcquisitionOptions acquisition,
});

bool _typeScriptAtLeast(String? version, int major, int minor) {
  if (version == null) return true;
  final match = RegExp(r'^(\d+)\.(\d+)').firstMatch(version);
  if (match == null) return false;
  final sdkMajor = int.tryParse(match[1]!) ?? 0;
  final sdkMinor = int.tryParse(match[2]!) ?? 0;
  return sdkMajor > major || (sdkMajor == major && sdkMinor >= minor);
}

extension _WorkbenchTypeScriptSdk on _WorkbenchTypeScript {
  _TypeScriptSdkState? sdkFor(OpenDoc? doc) {
    final binding = doc == null ? null : _attached[doc.id];
    return binding == null ? null : _sdkStates[binding.root];
  }

  void _updateSdkStatus() => _workbench._typeScriptSdkStatusChanged();

  void _forgetSdkStatus(String root) {
    if (_sdkStates.remove(root) != null) _updateSdkStatus();
  }

  ConfigurationLayers _sdkConfiguration(String root) =>
      _workbench._currentExplorerSettings.configuration
          .forResource(Uri.file(root).toString());

  String? _sdkSetting(String root, ConfigurationLayer layer) {
    final configuration = _sdkConfiguration(root);
    final preferred =
        configuration.inspect('js/ts.tsdk.path').layerValues[layer];
    final fallback =
        configuration.inspect('typescript.tsdk').layerValues[layer];
    final value = preferred is String ? preferred : fallback;
    if (value is! String || value.trim().isEmpty) return null;
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && (value.startsWith('~/') || value.startsWith('~\\'))) {
      return p.normalize(p.join(home, value.substring(2)));
    }
    return p.normalize(p.isAbsolute(value) ? value : p.join(root, value));
  }

  ({String? directory, bool suppressPrompt}) _sdkPreference(String root) =>
      _workbench.widget.layoutStore.loadTypeScriptSdk(
        root,
        _workbench._workspaceFile?.path,
      );

  String? _requestedSdk(String root) =>
      _sdkPreference(root).directory ??
      _sdkSetting(root, ConfigurationLayer.user);

  String? _sdkVersion(String directory) {
    try {
      if (!File(p.join(directory, 'tsserver.js')).existsSync()) return null;
      final file =
          File(p.join(p.dirname(directory), 'package.json')).openSync();
      try {
        const limit = 64 * 1024;
        final bytes = file.readSync(limit + 1);
        if (bytes.length > limit) return null;
        final metadata = jsonDecode(utf8.decode(bytes));
        final version = metadata is Map ? metadata['version'] : null;
        return version is String && version.isNotEmpty && version.length <= 96
            ? version
            : null;
      } finally {
        file.closeSync();
      }
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  TypeScriptAcquisitionOptions _acquisitionOptions(String root) {
    final config = _sdkConfiguration(root);
    final enabled = config.inspect('js/ts.tsserver.automaticTypeAcquisition.enabled');
    final legacyEnabled = config.getValue('typescript.tsserver.automaticTypeAcquisition.enabled');
    final legacyDisabled = config.getValue('typescript.disableAutomaticTypeAcquisition') == true;
    final value = enabled.source == ConfigurationLayer.defaults
        ? legacyEnabled
        : enabled.value;
    final npm = config.inspect('js/ts.tsserver.npm.path');
    final path = npm.source == ConfigurationLayer.defaults
        ? config.getValue('typescript.npm')
        : npm.value;
    return (
      enabled: value is bool ? value : !legacyDisabled,
      npmPath: path is String && path.trim().isNotEmpty ? path.trim() : null,
    );
  }

  Future<(Map<String, Object?>, String?)?> _attachSdk(
    int id,
    int owner,
    TypeScriptDocumentBinding binding,
    String runtime,
    String? requested,
    TypeScriptAcquisitionOptions acquisition,
    int epoch,
  ) async {
    final root = binding.root;
    final running = _sdkStates[root];
    final directory = running != null
        ? running.actual
        : _failedSdks[root] == requested
            ? null
            : requested;
    try {
      final status = await attachTypeScriptDocument(
        id,
        owner,
        binding,
        runtime,
        sdkDirectory: directory,
        typeAcquisition: acquisition,
      );
      return (status, directory);
    } on AlulaException {
      if (directory == null || running != null) rethrow;
      if (!_available ||
          epoch != _epoch ||
          !_workbench._workspaceRoots.paths.contains(root)) {
        return null;
      }
      _failSdk(root, directory, '启动检查失败');
      return (
        await attachTypeScriptDocument(
          id, owner, binding, runtime, typeAcquisition: acquisition,
        ),
        null
      );
    }
  }

  void _failSdk(String root, String directory, String detail) {
    if (_failedSdks[root] == directory) return;
    _failedSdks[root] = directory;
    _workbench._notifications.notify(
      severity: WorkbenchNotificationSeverity.warning,
      message: '无法运行 TypeScript SDK $directory（$detail），将使用随附版本。',
      source: 'TypeScript',
      sourceId: 'alula.typescript.sdk',
    );
  }

  bool _currentSdkWorkspace(String root, String? workspaceFile) =>
      _available &&
      _workbench._workspaceFile?.path == workspaceFile &&
      _workbench._workspaceRoots.paths.contains(root);

  Future<void> _selectSdk(
    String root,
    String? workspaceFile,
    String? directory,
  ) async {
    if (!_currentSdkWorkspace(root, workspaceFile)) return;
    final previous = _sdkPreference(root);
    if (previous.directory == directory && _failedSdks[root] == null) return;
    if (!_workbench.widget.layoutStore.saveTypeScriptSdk(
      root,
      workspaceFile,
      directory: directory,
      suppressPrompt: previous.suppressPrompt,
    )) {
      _projectMessage('无法保存 TypeScript SDK 选择。');
      return;
    }
    _failedSdks.remove(root);
    _recoveredRoots.remove(root);
    _stoppedRoots.remove(root);
    final bridge = _bridge;
    if (bridge != null) {
      ++_epoch;
      _detachRoot(bridge, root);
      refresh();
      await _refreshing;
    }
  }

  Future<void> pickSdk() async {
    final active = _workbench._active;
    final root = (active == null ? null : _binding(active)?.root) ??
        _workbench._workspaceRoots.primary;
    if (root == null || !_workbench.mounted || _workbench._disposing) return;
    if (!_available) {
      _workbench._notifications.notify(
        severity: WorkbenchNotificationSeverity.info,
        message: '信任此工作区后可使用工作区 TypeScript SDK。',
        source: 'TypeScript',
        sourceId: 'alula.typescript.sdk',
        actions: [
          WorkbenchNotificationAction(
            label: '管理工作区信任',
            run: _workbench._openWorkspaceTrustEditor,
          ),
        ],
      );
      return;
    }
    final workspaceFile = _workbench._workspaceFile?.path;
    final selected = _sdkPreference(root).directory;
    final running = _sdkStates[root];
    final activeWorkspaceSdk =
        running == null || running.actual == selected ? selected : null;
    final userSdk = _sdkSetting(root, ConfigurationLayer.user);
    final runtime = _runtime;
    final bundledSdk =
        runtime == null ? null : p.join(runtime, 'typescript', 'lib');
    final defaultSdk =
        userSdk != null && _sdkVersion(userSdk) != null ? userSdk : bundledSdk;
    final configured = _sdkSetting(root, ConfigurationLayer.workspace);
    final discovered = p.join(root, 'node_modules', 'typescript', 'lib');
    final versions = <String, String?>{
      if (configured != null) configured: _sdkVersion(configured),
      if (selected != null) selected: _sdkVersion(selected),
    };
    final detected = _sdkVersion(discovered);
    if (detected != null) versions[discovered] = detected;

    await QuickInput.show(
      _workbench.context,
      topInset: _workbench._quickAccessTopInset,
      position: _workbench._quickInputPosition,
      hint: '选择用于 JavaScript 和 TypeScript 语言功能的版本',
      items: [
        QuickItem(
          label: defaultSdk == bundledSdk ? '使用 Alula 随附版本' : '使用默认版本',
          description: defaultSdk == null ? null : _sdkVersion(defaultSdk),
          detail: defaultSdk,
          initiallyActive: activeWorkspaceSdk == null,
          enabled: defaultSdk != null,
          onRun: () => _selectSdk(root, workspaceFile, null),
        ),
        for (final entry in versions.entries)
          QuickItem(
            label: '使用工作区版本',
            description: entry.value ?? '无法读取 SDK',
            detail: entry.key,
            initiallyActive: entry.key == activeWorkspaceSdk,
            enabled: entry.value != null,
            onRun: () => _selectSdk(root, workspaceFile, entry.key),
          ),
      ],
    );
  }

  void _maybeOfferWorkspaceSdk(String root) {
    final active = _workbench._active;
    if (active == null ||
        _binding(active)?.root != root ||
        !_available ||
        _promptedSdkRoots.contains(root)) {
      return;
    }
    final preference = _sdkPreference(root);
    if (preference.directory != null || preference.suppressPrompt) return;
    final configuration = _sdkConfiguration(root);
    final prompt =
        configuration.inspect('js/ts.tsdk.promptToUseWorkspaceVersion');
    final enabled = prompt.source != ConfigurationLayer.defaults
        ? prompt.value == true
        : configuration.getValue('typescript.enablePromptUseWorkspaceTsdk') ==
            true;
    if (!enabled) return;
    final directory = _sdkSetting(root, ConfigurationLayer.workspace);
    if (directory == null || _sdkVersion(directory) == null) return;
    _promptedSdkRoots.add(root);
    final workspaceFile = _workbench._workspaceFile?.path;
    _workbench._notifications.notify(
      severity: WorkbenchNotificationSeverity.info,
      message: '此工作区配置了专用 TypeScript SDK。是否用于 JavaScript 和 TypeScript？',
      source: 'TypeScript',
      sourceId: 'alula.typescript.sdk',
      actions: [
        WorkbenchNotificationAction(
          label: '允许',
          run: () => _selectSdk(root, workspaceFile, directory),
        ),
        WorkbenchNotificationAction(label: '取消', run: () async {}),
        WorkbenchNotificationAction(
          label: '此工作区不再提示',
          run: () async {
            if (!_currentSdkWorkspace(root, workspaceFile)) return;
            _workbench.widget.layoutStore.saveTypeScriptSdk(
              root,
              workspaceFile,
              directory: _sdkPreference(root).directory,
              suppressPrompt: true,
            );
          },
        ),
      ],
    );
  }
}
