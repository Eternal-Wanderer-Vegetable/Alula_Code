// Each main workbench keeps at most two snapshots (panel and editor).
// Theme switches and configuration reloads also refresh a detached view
// whose shell may have been idle since before the change.
part of 'workbench_page.dart';

extension _WorkbenchTerminalColors on _WorkbenchPageState {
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
          editor: editor);
    });
  }
}
