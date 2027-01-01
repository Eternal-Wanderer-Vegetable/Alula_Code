part of 'workbench_page.dart';

extension _WorkbenchTerminalProfiles on _WorkbenchPageState {
  void _registerTerminalProfileCommands() {
    _commands.register(Command(
      id: selectDefaultTerminalProfile,
      category: '终端',
      title: '选择默认配置文件',
      run: () => _selectTerminalProfile(save: true),
    ));
    _commands.register(Command(
      id: newTerminalWithProfile,
      enablement: widget.onTerminalProfileLaunch != null
          ? '!terminalStarting'
          : 'terminalProcessSupported && !terminalStarting',
      category: '终端',
      title: '新建终端（使用配置文件）',
      showInPalette:
          Platform.isWindows || widget.onTerminalProfileLaunch != null,
      run: () => _selectTerminalProfile(save: false),
      runWithArguments: (arguments) =>
          _selectTerminalProfile(save: false, arguments: arguments),
    ));
  }

  void _profileWarning(String message) {
    _notifications.notify(
        severity: WorkbenchNotificationSeverity.warning,
        source: '终端',
        sourceId: 'alula.terminal',
        message: message);
  }

  Future<void> _selectTerminalProfile(
      {required bool save,
      bool useDefault = false,
      EditorGroup? editorGroup,
      bool editorSide = false,
      bool forcePanel = false,
      Object? arguments,
      PanelTerminal? replace,
      PanelTerminal? parent,
      SplitDirectory? splitDirectory,
      String? explorerCwd,
      bool Function()? targetCurrent,
      ValueChanged<PanelTerminal>? onCreated,
      bool activate = true}) async {
    if (!mounted ||
        _disposing ||
        _closingWorkbenchWindow ||
        _profileSwitchPending) {
      return;
    }
    final profile = _activeProfileId;
    final workspace = _quickOpenWorkspaceGeneration;
    final trust = _workspaceTrustGeneration;
    _terminalProfileDetector?.cancel();
    final detector = _terminalProfileDetector =
        TerminalProfileDetector(probe: widget.terminalProfileProbe);
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        (targetCurrent?.call() ?? true) &&
        identical(detector, _terminalProfileDetector) &&
        profile == _activeProfileId &&
        workspace == _quickOpenWorkspaceGeneration &&
        trust == _workspaceTrustGeneration;
    final location = forcePanel
        ? 'view'
        : arguments is Map
            ? arguments['location']
            : null;
    final requested = arguments is Map ? arguments['profileName'] : null;
    final wait = arguments is Map ? arguments['waitOnExit'] : null;
    if (wait != null &&
        wait is! bool &&
        (wait is! String || wait.length > 1024)) {
      _profileWarning('终端退出提示无效');
      return;
    }
    if (arguments != null &&
        ((!useDefault && requested is! String) ||
            !const [null, 'view', 'editor'].contains(location))) {
      _profileWarning('终端配置名称或位置无效');
      return;
    }
    if (explorerCwd != null && _initialWorkspaceTrust != null) {
      await _initialWorkspaceTrust;
      if (!current()) return;
    }
    final uri = explorerCwd == null
        ? splitDirectory?.resourceUri ?? replace?.resourceUri
        : localFileUri(explorerCwd);
    final config = _readExplorerSettings().configuration;
    if (explorerCwd != null && !_canOpenExplorerTerminal(config, explorerCwd)) {
      return;
    }
    final layers = config.forResource(uri);
    final discovery = await detector.detect(layers);
    if (!mounted || !current() || discovery.state == DetectionState.cancelled) {
      return;
    }
    if (discovery.state == DetectionState.timedOut) {
      _profileWarning('终端配置探测超时，请重试');
      return;
    }
    final menu = TerminalProfileMenu.from(layers, discovery,
        location: location as String?);
    if (menu.problems.isNotEmpty) {
      _profileWarning(menu.problems.take(5).join('\n'));
    }
    TerminalProfileLaunch? selected;
    if (useDefault || requested != null) {
      final name = useDefault ? menu.defaultName : requested;
      selected = menu.entries.where((row) => row.name == name).firstOrNull;
      if (selected == null) {
        _profileWarning('找不到指定的终端配置');
        return;
      }
    } else {
      final theme = WorkbenchColors.of(context).id;
      final rules = layers.getValue(colorCustomizationsSettingKey);
      final colors = resolveTerminalProfileColors(
          theme,
          _syntaxThemeFor(theme)?.colors ?? const {},
          rules is Map<String, Object?> ? rules : const {});
      final items = <QuickItem>[];
      bool? lastGroup;
      for (final item in menu.entries) {
        final detected = item.shell.origin != ShellOrigin.configured &&
            item.shell.origin != ShellOrigin.wsl;
        if (lastGroup != detected) {
          items.add(QuickItem(
              kind: QuickItemKind.separator, label: detected ? '自动检测' : '已配置'));
          lastGroup = detected;
        }
        final color = colors[item.color];
        items.add(QuickItem(
          label: item.name,
          description: item.description,
          leading: ProductIcon(item.icon,
              size: 16, color: color == null ? null : Color(color)),
          initiallyActive: item.name == menu.defaultName,
          onRun: () async {
            selected = item;
          },
        ));
      }
      await QuickInput.show(context,
          position: _quickInputPosition,
          hint: save ? '选择默认终端配置文件' : '选择要创建的终端配置文件',
          emptyMessage: '没有可用的终端配置文件',
          items: items);
    }
    final item = selected;
    if (item == null || !mounted || !current()) return;
    if (item.shell.unsafePath case final path?) {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('可能不安全的终端路径'),
                  content: Text('此路径可能被其他用户修改。确定要使用它吗？\n$path'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('仍要使用')),
                  ]));
      if (confirmed != true || !current()) return;
    }

    // Resolve again after the modal interaction. Do not apply an old choice
    // to another profile, changed policy, or newly untrusted workspace.
    final fresh = _readExplorerSettings();
    if (explorerCwd != null &&
        !_canOpenExplorerTerminal(fresh.configuration, explorerCwd)) {
      return;
    }
    final updated = fresh.configuration.forResource(uri);
    if (layers.workspaceTrusted != updated.workspaceTrusted ||
        [
          menu.profilesKey,
          menu.defaultKey,
          'terminal.integrated.useWslProfiles'
        ].any((key) =>
            jsonEncode(layers.getValue(key)) !=
            jsonEncode(updated.getValue(key)))) {
      _profileWarning('终端配置已变化，请重新选择');
      return;
    }
    if (!save) {
      final launch = widget.onTerminalProfileLaunch;
      if (launch != null && explorerCwd == null) {
        await launch(item);
      } else if (Platform.isWindows) {
        await _launchTerminal(item, fresh.configuration,
            editorGroup: editorGroup,
            editorSide: editorSide,
            replace: replace,
            parent: parent,
            splitDirectory: splitDirectory,
            explorerCwd: explorerCwd,
            targetCurrent: targetCurrent,
            onCreated: onCreated,
            activate: activate,
            waitMessage: wait == true
                ? '按任意键关闭终端'
                : wait is String && wait.isNotEmpty
                    ? wait
                    : null);
      } else {
        _profileWarning('当前平台尚不支持集成终端');
      }
      return;
    }
    try {
      _saveTerminalDefault(menu, item, fresh);
      final effective = _readExplorerSettings()
          .configuration
          .forResource()
          .getValue(menu.defaultKey);
      if (effective != item.name) _profileWarning('用户默认值已保存，当前工作区使用自己的默认配置');
    } on FormatException catch (error) {
      _profileWarning('无法保存终端配置：${error.message}');
    } on FileSystemException {
      _profileWarning('无法写入用户设置文件');
    } on AlulaException {
      _profileWarning('保存终端配置失败');
    }
  }

  void _saveTerminalDefault(TerminalProfileMenu menu,
      TerminalProfileLaunch item, _ExplorerSettings settings) {
    final core = _core;
    if (core == null) throw const FormatException('配置写入服务不可用');
    final files = <String, List<JsoncPropertyEdit>>{};
    for (final edit in menu.defaultEdits(item)) {
      final key = edit.path.first;
      if (widget.readConfigurationPolicy(key) case final policy?) {
        throw FormatException(configurationPolicyLockReason(policy));
      }
      final path = _settingsJsonTarget(SettingsJsonScope.user,
              key: key, sharedProfileKeys: settings.sharedProfileKeys)
          .path;
      if (settings.fileProblems.containsKey(path)) {
        throw const FormatException('请先修复设置文件');
      }
      (files[path] ??= []).add(edit);
    }
    // Stage both properties in memory before one atomic P07 save. A shared
    // key may target another file, in which case publish the name last.
    for (final entry in files.entries) {
      _writeSettingsFile(core, entry.key, (source) {
        var result = source;
        for (final edit in entry.value) {
          result = edit.apply(result) ?? result;
        }
        return result == source ? null : result;
      }, workspaceFile: false);
    }
    _reloadExplorerSettings(paths: files.keys.toSet());
  }
}
