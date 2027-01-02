// Each main workbench keeps at most two snapshots (panel and editor).
// Theme switches and configuration reloads also refresh a detached view
// whose shell may have been idle since before the change.
part of 'workbench_page.dart';

extension _WorkbenchTerminalColors on _WorkbenchPageState {
  Future<void> _disableTerminalPasteWarning() => _saveTerminalPreference(
      'terminal.integrated.enableMultiLinePasteWarning', 'never', '粘贴警告');

  Future<void> _changeTerminalDecorations(String value) async {
    if (!TerminalAppearance.decorationModes.contains(value)) return;
    await _saveTerminalPreference(
        'terminal.integrated.shellIntegration.decorationsEnabled',
        value,
        '命令装饰');
  }

  Future<void> _toggleTerminalSticky() {
    const key = 'terminal.integrated.stickyScroll.enabled';
    final settings = _currentExplorerSettings.configuration.forResource();
    return _saveTerminalPreference(
        key, settings.getValue(key) == false, '粘性滚动');
  }

  Future<void> _saveTerminalPreference(
      String key, Object value, String label) async {
    if (!mounted || _disposing || _closingWorkbenchWindow) return;
    try {
      if (widget.readConfigurationPolicy(key) != null) {
        throw const FormatException('配置由策略管理');
      }
      final settings = _currentExplorerSettings.configuration.forResource();
      final scope = settings.inspect(key).source == ConfigurationLayer.workspace
          ? SettingsJsonScope.workspace
          : SettingsJsonScope.user;
      final path = _settingsJsonTarget(scope, key: key).path;
      await _updateSettingsJson(
          SettingsJsonWrite(scope, JsoncPropertyEdit.set([key], value)));
      if (mounted && !_disposing && !_closingWorkbenchWindow) {
        _reloadExplorerSettings(paths: {path});
      }
    } on Exception {
      if (mounted && !_disposing) {
        _profileWarning('无法保存终端$label设置，请检查配置文件或策略');
      }
    }
  }

  TerminalAppearance _readTerminalColors(PanelTerminal item) {
    final settings = _currentExplorerSettings.configuration;
    if (!identical(_terminalColorSource, settings)) {
      final tabConfig =
          settings.forResource().getValue('editor.tabFocusMode') == true;
      if (tabConfig != _terminalTabConfig) _terminalTabOverride = null;
      _terminalTabConfig = tabConfig;
      _terminalColorSource = settings;
      _terminalAppearances.clear();
    }
    final editor =
        _terminalPanel.inEditor(item) || _windowForTerminal(item) != null;
    return _terminalAppearances.putIfAbsent(editor, () {
      final theme = _terminalColorThemeId;
      final source = settings.forResource();
      final rules = source.getValue(colorCustomizationsSettingKey);
      final tokens = resolveTerminalGridColors(
          theme,
          _syntaxThemeFor(theme)?.colors ?? const {},
          rules is Map<String, Object?> ? rules : const {});
      return TerminalAppearance.read(
          tokens,
          (key) => key == 'editor.tabFocusMode'
              ? _terminalTabOverride ?? _terminalTabConfig
              : source.getValue(key),
          editor: editor,
          toggleSticky: _toggleTerminalSticky,
          changeDecorations: _changeTerminalDecorations,
          neverWarn: _disableTerminalPasteWarning);
    });
  }
}
