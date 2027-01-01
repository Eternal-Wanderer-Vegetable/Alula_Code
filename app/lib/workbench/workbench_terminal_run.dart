part of 'workbench_page.dart';

extension _WorkbenchTerminalRun on _WorkbenchPageState {
  void _registerTerminalRunCommands() {
    for (final (id, title) in const [
      (runTerminalSelection, '在活动终端中运行所选文本'),
      (runTerminalFile, '在活动终端中运行活动文件'),
    ]) {
      _commands.register(Command(
        id: id,
        category: '终端',
        title: title,
        shortcut: _keybindings.shortcutFor(id),
        when: 'terminalProcessSupported',
        enablement: '!terminalStarting',
        run: () => _runEditorInTerminal(file: id == runTerminalFile),
      ));
    }
  }

  PanelTerminal? get _runTarget {
    final sessions = _terminalPanel.allSessions;
    return sessions
            .where((item) => item.id == _terminalRunTarget)
            .firstOrNull ??
        _commandTerminal ??
        sessions.lastOrNull;
  }

  bool _allowTerminalExecution(String? path) {
    final config = _readExplorerSettings().configuration;
    if (config.workspaceTrusted ||
        config
                .forResource(path == null ? null : localFileUri(path))
                .getValue('terminal.integrated.allowInUntrustedWorkspace') ==
            true) {
      return true;
    }
    _profileWarning('受限模式下无法在终端运行编辑器内容，请先管理工作区信任。');
    return false;
  }

  // Use the primary selection in the authoritative document, including when
  // the selection extends beyond the input widget's UTF-16 window.
  String? _terminalSource(OpenDoc doc, TextSelection selection) {
    var start = selection.start, end = selection.end;
    final model = doc.doc;
    final version = model.version;
    if (selection.isCollapsed) {
      final line = model.lineBoundary(start);
      if (line.version != version) return null;
      start = line.startUtf16;
      end = line.endUtf16;
    }
    if (end - start > TerminalPaste.maxUnits) return null;
    final result = StringBuffer();
    while (start < end) {
      final chunk =
          model.readRange(start, maxLenUtf16: (end - start).clamp(1, 65536));
      if (chunk.version != version ||
          chunk.startUtf16 != start ||
          chunk.endUtf16 <= start ||
          chunk.endUtf16 > end) {
        return null;
      }
      result.write(chunk.text);
      start = chunk.endUtf16;
    }
    return result.toString();
  }

  Future<void> _runEditorInTerminal({required bool file}) async {
    if (!Platform.isWindows ||
        _runningTerminalText ||
        _terminalPanel.starting ||
        _terminalConfirmationPending ||
        _disposing ||
        _closingWorkbenchWindow) {
      return;
    }
    final doc = _active;
    if (doc == null) return;
    _flushInput(doc);
    final version = doc.doc.version, selection = doc.selection, path = doc.path;
    if (!selection.isValid) return;
    final profile = _activeProfileId, workspace = _quickOpenWorkspaceGeneration;
    final trust = _workspaceTrustGeneration;
    final original = _runTarget;
    bool current() =>
        mounted &&
        !_disposing &&
        !_closingWorkbenchWindow &&
        !_profileSwitchPending &&
        !_terminalConfirmationPending &&
        profile == _activeProfileId &&
        workspace == _quickOpenWorkspaceGeneration &&
        trust == _workspaceTrustGeneration &&
        identical(doc, _active) &&
        doc.path == path &&
        doc.doc.version == version &&
        doc.selection == selection;
    _runningTerminalText = true;
    try {
      if (_initialWorkspaceTrust != null) await _initialWorkspaceTrust;
      if (!current() || !_allowTerminalExecution(path)) return;
      if (!current() || _runTarget != original) return;
      PanelTerminal? target = original;
      if (target == null || target.controller.closed) {
        target = null;
        await _selectTerminalProfile(
            save: false,
            useDefault: true,
            activate: false,
            targetCurrent: current,
            onCreated: (session) => target = session);
      }
      final item = target;
      if (item == null ||
          !current() ||
          item.controller.closed ||
          !_terminalPanel.allSessions.contains(item) ||
          !_allowTerminalExecution(path)) {
        return;
      }
      if (file) {
        // As in the command contribution, resolve the session before warning
        // about untitled inputs. Never submit an editor's unsaved bytes.
        if (path == null || !p.isAbsolute(path) || !await File(path).exists()) {
          if (current()) _profileWarning('只能在终端中运行磁盘上的文件');
          return;
        }
        if (!current() ||
            item.controller.closed ||
            !_terminalPanel.allSessions.contains(item) ||
            (_runTarget != item && _runTarget != original) ||
            !_allowTerminalExecution(path)) {
          return;
        }
      }
      final source = file
          ? terminalFileCommand(path!, item.shellType,
              windows: Platform.isWindows)
          : _terminalSource(doc, selection);
      if (source == null) {
        _profileWarning(file ? '当前终端无法安全运行此文件路径' : '无法读取所选文本或文本过长');
        return;
      }
      final data = terminalExecution(source,
          currentLine: !file && selection.isCollapsed,
          bracketed: !file && item.controller.screen.modes['paste'] == true);
      if (!item.controller.sendExecution(data)) {
        _profileWarning('终端当前无法接收输入');
        return;
      }
      _terminalRunTarget = item.id;
      // TER-20 owns the accessible buffer. Leave focus alone until it exists.
      if (_terminalSetting('focusAfterRun') == 'terminal') {
        _switchTerminal(item.id);
      } else if (!_terminalPanel.inEditor(item)) {
        _switchTerminal(item.id, focus: false);
      }
    } on AlulaException {
      if (current()) _profileWarning('无法读取编辑器中的文本');
    } finally {
      _runningTerminalText = false;
    }
  }
}
