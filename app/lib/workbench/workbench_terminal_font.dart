part of 'workbench_page.dart';

extension _WorkbenchTerminalFont on _WorkbenchPageState {
  TerminalFontSettings _readTerminalFont() {
    final settings = _currentExplorerSettings.configuration;
    if (!identical(settings, _terminalFontSource)) {
      final source = settings.forResource();
      final next = TerminalFontSettings.read((key) => source.getValue(key));
      _terminalFontSource = settings;
      if (next.wire != _cachedTerminalFont?.wire) _cachedTerminalFont = next;
    }
    return _cachedTerminalFont!;
  }

  TerminalMetrics get _mainTerminalMetrics => TerminalMetrics.measure(
      _readTerminalFont(), MediaQuery.devicePixelRatioOf(context));

  void _registerTerminalFontCommands() {
    for (final (suffix, title, delta) in [
      ('In', '增大字号', 1),
      ('Out', '减小字号', -1),
      ('Reset', '重置字号', 0),
    ]) {
      _commands.register(Command(
        id: 'workbench.action.terminal.fontZoom$suffix',
        title: title,
        category: '终端',
        run: () => _zoomTerminal(delta),
      ));
    }
  }

  Future<void> _zoomTerminal(int delta) async {
    const key = 'terminal.integrated.fontSize';
    if (!mounted || _disposing || _closingWorkbenchWindow) return;
    final settings = _currentExplorerSettings.configuration.forResource();
    final current = _readTerminalFont().size;
    final value = delta == 0
        ? WorkbenchFonts.terminalFontSize().toInt()
        : (current + delta).clamp(6, 100);
    if (current == value && settings.getValue(key) == value) return;
    final scope = settings.inspect(key).source == ConfigurationLayer.workspace
        ? SettingsJsonScope.workspace
        : SettingsJsonScope.user;
    try {
      final path = _settingsJsonTarget(scope, key: key).path;
      await _updateSettingsJson(
          SettingsJsonWrite(scope, JsoncPropertyEdit.set([key], value)));
      if (mounted && !_disposing && !_closingWorkbenchWindow) {
        _reloadExplorerSettings(paths: {path});
      }
    } on Exception {
      if (mounted && !_disposing) _profileWarning('无法保存终端字号，请检查设置文件或策略');
    }
  }
}
