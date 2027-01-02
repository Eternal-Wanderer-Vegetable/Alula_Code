part of 'terminal_viewport.dart';

double _decorationScale(TerminalMetrics metrics) =>
    (metrics.fontSize / WorkbenchFonts.terminalFontSize()).clamp(0.0, 1.0);

String terminalDuration(int ms) {
  if (ms <= 0) return '0ms';
  if (ms < 1000) return '${ms}ms';
  if (ms < 60000) return ms % 1000 == 0 ? '${ms ~/ 1000}s' : '${ms / 1000}s';
  if (ms < 3600000) return '${(ms / 60000).round()} 分钟';
  if (ms < 86400000) return '${(ms / 3600000).round()} 小时';
  return '${(ms / 86400000).round()} 天';
}

String terminalDecorationLabel(Map<String, Object?> d, {int? now}) {
  final start = d['start'] as int?;
  final running = d['status'] == 'running';
  final elapsed = running && start != null
      ? (now ?? DateTime.now().millisecondsSinceEpoch) - start
      : d['duration'] as int?;
  final status = switch (d['status']) {
    'running' => '运行中',
    'success' => '成功（退出码 0）',
    'error' => d['exit'] == -1 ? '失败' : '失败（退出码 ${d['exit']}）',
    'mark' => '终端标记',
    _ => '退出状态未知',
  };
  return [
    if (d['index'] != null) '显示命令操作',
    status,
    if (start != null)
      '开始于 ${DateTime.fromMillisecondsSinceEpoch(start).toString().split('.').first}',
    if (elapsed != null) '耗时 ${terminalDuration(elapsed)}',
  ].join('\n');
}

Color _decorationColor(_MarkData d, TerminalAppearance? appearance) {
  final (kind, fallback) = switch (d['status']) {
    'success' => ('success', 0xff1b81a8),
    'error' => ('error', 0xfff14c4c),
    _ => ('default', 0x40ffffff),
  };
  return Color(
      appearance?.colors['terminalCommandDecoration.${kind}Background'] ??
          fallback);
}

class _Overview extends CustomPainter {
  _Overview(this.items, this.total, this.appearance);
  final List<_MarkData> items;
  final int total;
  final TerminalAppearance? appearance;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || total <= 0) return;
    final paint = Paint();
    for (final d in items) {
      final y = (d['row'] as int) * size.height / total;
      final half = size.width / 2;
      final left = d['status'] == 'error' ? half : 0.0;
      paint.color = _decorationColor(d, appearance);
      canvas.drawRect(
          Rect.fromLTWH(left, y.floorToDouble().clamp(0.0, size.height), half,
              (size.height / total).clamp(2.0, 6.0)),
          paint);
    }
  }

  @override
  bool shouldRepaint(_Overview old) =>
      old.items != items || old.total != total || old.appearance != appearance;
}

extension _TerminalDecorations on _TerminalViewportState {
  Widget _decorate(Widget grid, EdgeInsets insets) {
    final screen = _screen;
    final rows = <int, _MarkData>{};
    final mode = widget.appearance?.decorations ?? 'both';
    final offset = 17 * _decorationScale(widget.metrics);
    if (mode == 'both' || mode == 'gutter') {
      for (final d in screen.decorations) {
        final row = (d['row'] as int) - screen.viewport;
        if (row < 0 || row >= screen.height) continue;
        if (d['status'] == 'mark' && rows.containsKey(row)) continue;
        rows[row] = d;
      }
    }
    final enabled = widget.appearance?.showCommandGuide != false &&
        screen.integration.commands &&
        !screen.alternate &&
        !widget.controller.closed &&
        _resumed &&
        TickerMode.valuesOf(context).enabled;
    if (!enabled) _guideY = null;
    return MouseRegion(
        opaque: false,
        hitTestBehavior: HitTestBehavior.translucent,
        onHover: enabled ? (e) => _hoverGuide(e.localPosition.dy) : null,
        onExit: enabled ? (_) => _hoverGuide(null) : null,
        child: Stack(fit: StackFit.passthrough, children: [
          Padding(padding: insets, child: grid),
          if (mode == 'both' || mode == 'overviewRuler')
            Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: insets.right,
                child: IgnorePointer(
                    child: ClipRect(
                        child: CustomPaint(
                            key: const ValueKey('terminal-command-overview'),
                            painter: _Overview(
                                screen.decorations,
                                screen.base + screen.height,
                                widget.appearance))))),
          for (final entry in rows.entries)
            Positioned(
                left: insets.left - offset,
                top: entry.key * widget.metrics.height,
                width: offset,
                height: widget.metrics.height,
                child: _decorationIcon(entry.value)),
          if (enabled)
            if (_commandGuide(
                    screen, _guideY, widget.metrics, widget.appearance)
                case final guide?)
              guide,
        ]));
  }

  Widget _decorationIcon(_MarkData d) {
    final name = switch (d['status']) {
      'success' => 'success',
      'error' => 'error',
      'mark' => 'mark',
      _ => 'incomplete'
    };
    final icon = ProductIcon('terminal-decoration-$name',
        size: 16 * _decorationScale(widget.metrics),
        color: _decorationColor(d, widget.appearance));
    final label = terminalDecorationLabel(d);
    final enabled = d['index'] != null && !widget.controller.closed;
    return Tooltip(
        message: label,
        child: Builder(builder: (context) {
          void open(bool secondary) {
            final box = context.findRenderObject() as RenderBox?;
            if (box == null || !box.attached) return;
            unawaited(_decorationMenu(
                d,
                box.localToGlobal(Offset(box.size.width, box.size.height)),
                secondary));
          }

          return Focus(
            canRequestFocus: enabled,
            debugLabel: 'terminal decoration ${d['row']}',
            onKeyEvent: (_, e) {
              final key = e.logicalKey;
              if (key == LogicalKeyboardKey.escape) {
                _focus.requestFocus();
                return KeyEventResult.handled;
              }
              final secondary = key == LogicalKeyboardKey.contextMenu ||
                  key == LogicalKeyboardKey.f10 &&
                      HardwareKeyboard.instance.isShiftPressed;
              if (!secondary &&
                  key != LogicalKeyboardKey.enter &&
                  key != LogicalKeyboardKey.space) {
                return KeyEventResult.ignored;
              }
              if (e is KeyDownEvent) open(secondary);
              return KeyEventResult.handled;
            },
            child: Builder(
                builder: (context) => MouseRegion(
                      onEnter: d['status'] == 'running'
                          ? (_) => _refreshMarks()
                          : null,
                      cursor: enabled
                          ? SystemMouseCursors.click
                          : MouseCursor.defer,
                      child: GestureDetector(
                        key: ValueKey('terminal-decoration-${d['row']}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: enabled ? () => open(false) : null,
                        onSecondaryTap: enabled ? () => open(true) : null,
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                border: Focus.of(context).hasPrimaryFocus
                                    ? Border.all(
                                        color: Color(widget.appearance
                                                ?.colors['focusBorder'] ??
                                            0xff007fd4))
                                    : null),
                            child: Center(child: icon)),
                      ),
                    )),
          );
        }));
  }

  Future<void> _decorationMenu(
      _MarkData d, Offset point, bool secondary) async {
    final owner = widget.controller;
    if (_menuOpen ||
        owner is! TerminalSelectionSource ||
        _prompt != null ||
        _ime?.composing == true) {
      return;
    }
    final source = owner as TerminalSelectionSource;
    final content = _screen.content;
    final index = d['index'] as int;
    final view = _screen.viewport;
    final mode = widget.appearance?.decorations;
    bool same() =>
        mounted &&
        identical(widget.controller, owner) &&
        widget.visible &&
        !owner.closed &&
        (widget.isWindowActive?.call() ?? true) &&
        _resumed;
    bool valid() =>
        same() &&
        !_screen.alternate &&
        _screen.content == content &&
        _screen.viewport == view &&
        mode == widget.appearance?.decorations;
    _menuOpen = true;
    try {
      _focus.requestFocus();
      await WidgetsBinding.instance.endOfFrame;
      if (!valid() || !_acceptsInput) return;
      final data =
          await source.selection({'commands': true, 'content': content});
      if (!mounted ||
          !valid() ||
          !_acceptsInput ||
          data == null ||
          data['content'] != content) {
        return;
      }
      final list = (data['commands'] as List).cast<_MarkData>();
      if (index < 0 || index >= list.length) return;
      final record = list[index];
      if (_row(record['input']) != d['row'] || record['exit'] != d['exit']) {
        return;
      }
      final command = record['command'] as String? ?? '';
      final first = _row(record['executed']), end = _row(record['end']);
      final output = first != null && end != null && first < end;
      final overlay =
          Overlay.of(context).context.findRenderObject()! as RenderBox;
      final position = RelativeRect.fromRect(
          overlay.globalToLocal(point) & Size.zero, Offset.zero & overlay.size);
      final action = await showMenu<String>(
          context: context,
          position: position,
          requestFocus: true,
          items: [
            if (secondary && widget.appearance?.changeDecorations != null)
              const PopupMenuItem(value: 'visibility', child: Text('切换装饰位置')),
            if (command.isNotEmpty) ...[
              const PopupMenuItem(value: 'run', child: Text('重新运行命令')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: terminalCopyLast, child: Text('复制命令')),
            ],
            if (output) ...[
              const PopupMenuItem(
                  value: terminalCopyBoth, child: Text('复制命令和输出')),
              const PopupMenuItem(
                  value: terminalCopyOutput, child: Text('复制输出')),
              const PopupMenuItem(value: 'html', child: Text('复制输出为 HTML')),
            ],
            const PopupMenuDivider(),
            if (widget.onRecent != null) ...[
              const PopupMenuItem(
                  value: terminalRecentCommand, child: Text('运行最近的命令')),
              const PopupMenuItem(
                  value: terminalRecentDirectory, child: Text('转到最近的目录')),
              const PopupMenuDivider(),
            ],
            const PopupMenuItem(value: 'learn', child: Text('了解 Shell 集成')),
          ]);
      if (!mounted || action == null || !valid()) return;
      if (action == 'visibility') {
        final choice = await showMenu<String>(
            context: context,
            position: position,
            requestFocus: true,
            items: [
              for (final item in const {
                'both': '两侧',
                'gutter': '仅左侧',
                'overviewRuler': '仅概览标尺',
                'never': '不显示'
              }.entries)
                PopupMenuItem(
                    value: item.key,
                    child: Text((item.key == mode ? '✓ ' : '') + item.value)),
            ]);
        if (choice != null && valid()) {
          widget.appearance?.changeDecorations?.call(choice);
        }
        return;
      }
      if (terminalRecentCommands.containsKey(action)) {
        widget.onRecent?.call(action == terminalRecentDirectory);
        return;
      }
      if (action == 'learn') {
        await _learnShellIntegration();
        return;
      }
      if (action == 'run' && record['trusted'] != true) {
        final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: const Text('运行未验证的命令？'),
                  content: SingleChildScrollView(child: Text(command)),
                  actions: [
                    TextButton(
                        autofocus: true,
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('运行')),
                  ],
                ));
        if (ok != true || !valid()) return;
      }
      _focus.requestFocus();
      await WidgetsBinding.instance.endOfFrame;
      if (!valid() || !_acceptsInput || !_canUseClipboard) return;
      if (action == 'run') {
        if (command.isEmpty ||
            RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(command)) {
          return;
        }
        _sendInput(terminalExecution(command,
            bracketed: _screen.modes['paste'] == true));
      } else if (action == 'html' && output) {
        final styled = await source.selection({
          'content': content,
          'from': [0, first],
          'to': [_screen.cols - 1, end - 1],
          'unit': 'character',
          'extract': true,
          'styled': true
        });
        if (!valid() || !_canUseClipboard || styled?['content'] != content) {
          return;
        }
        final text = styled?['text'], styles = styled?['styles'];
        if (text is! String || styles is! List) return;
        final html = TerminalClipboard.html(text, styles,
            TerminalPalette(_screen.palette, widget.appearance, true));
        if (html != null) await TerminalClipboard.writeRich(text, html);
      } else if (_copyCommand(action)) {
        final text = await _commandText(source, record, action, content);
        if (valid() && _canUseClipboard && text != null && text.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: text))
              .timeout(TerminalClipboard.timeout);
        }
      }
    } on Exception {
      // The original session may have been released while a menu was open.
      return;
    } finally {
      _menuOpen = false;
      if (same()) _focus.requestFocus();
    }
  }
}

// Fixed destination only. Terminal-provided text never reaches the opener.
Future<void> _learnShellIntegration() async {
  const url = 'https://code.visualstudio.com/docs/terminal/shell-integration';
  if (Platform.isWindows) {
    await Process.run(
        path.join(Platform.environment['SystemRoot'] ?? r'C:\Windows',
            'System32', 'rundll32.exe'),
        ['url.dll,FileProtocolHandler', url]);
  } else {
    await Process.run(Platform.isMacOS ? '/usr/bin/open' : 'xdg-open', [url]);
  }
}
