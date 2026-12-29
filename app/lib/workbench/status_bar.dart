/// 状态栏（docs/09 W1）：同步状态 / 详情 + 右侧语言服务信息 + 面板开关。
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'layout_model.dart';
import 'product_icon_theme.dart';
import 'workbench_colors.dart';

enum WbSyncState { idle, synced, mismatch, error }

class ProblemsStatusCounts {
  const ProblemsStatusCounts({
    this.errors = 0,
    this.warnings = 0,
    this.infos = 0,
  });

  factory ProblemsStatusCounts.fromDiagnostics(
    Iterable<Map<String, Object?>> diagnostics,
  ) {
    var errors = 0;
    var warnings = 0;
    var infos = 0;
    for (final diagnostic in diagnostics) {
      switch (diagnostic['severity']) {
        case 1:
          errors++;
        case 2:
          warnings++;
        case 3 || null:
          infos++;
      }
    }
    return ProblemsStatusCounts(
        errors: errors, warnings: warnings, infos: infos);
  }

  final int errors;
  final int warnings;
  final int infos;

  int get total => errors + warnings + infos;

  String get description {
    final parts = [
      if (errors > 0) '错误 $errors',
      if (warnings > 0) '警告 $warnings',
      if (infos > 0) '信息 $infos',
    ];
    return parts.isEmpty ? '没有问题' : parts.join('，');
  }
}

enum StatusBarEntry {
  notification,
  gitBranch,
  gitSync,
  gitBlame,
  problems,
  lockedScrolling,
  position,
  indentation,
  encoding,
  lineEnding,
  language,
  typeScriptVersion,
  detectedLanguage,
  overtype,
  panel,
}

/// Focus owner for a single workbench status bar. The entry nodes outlive a
/// hide/show cycle so the last keyboard-selected item can be restored.
class StatusBarKeyboardFocus {
  final root = FocusNode(debugLabel: 'status bar', skipTraversal: true);
  final _entries = {
    for (final entry in StatusBarEntry.values)
      entry: FocusNode(debugLabel: 'status bar ${entry.name}'),
  };
  FocusNode? _lastEntry;

  FocusNode entry(StatusBarEntry item) => _entries[item]!;

  bool _isAvailable(FocusNode node) =>
      node.context?.mounted == true &&
      node.canRequestFocus &&
      node.ancestors.contains(root);

  void requestFocus() {
    if (root.context == null) return;
    final last = _lastEntry;
    if (last != null && _isAvailable(last)) {
      last.requestFocus();
    } else {
      root.requestFocus();
    }
  }

  KeyEventResult handleKey(
    KeyEvent event, {
    required bool notificationAtStart,
    required VoidCallback? onLeaveFocus,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) {
        if (root.hasPrimaryFocus) {
          onLeaveFocus?.call();
        } else {
          root.requestFocus();
        }
      }
      return KeyEventResult.handled;
    }
    final direction = switch (key) {
      LogicalKeyboardKey.arrowRight ||
      LogicalKeyboardKey.arrowDown ||
      LogicalKeyboardKey.home =>
        1,
      LogicalKeyboardKey.arrowLeft ||
      LogicalKeyboardKey.arrowUp ||
      LogicalKeyboardKey.end =>
        -1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;

    final visible = [
      if (notificationAtStart) StatusBarEntry.notification,
      StatusBarEntry.gitBranch,
      StatusBarEntry.gitSync,
      StatusBarEntry.gitBlame,
      StatusBarEntry.problems,
      StatusBarEntry.lockedScrolling,
      StatusBarEntry.position,
      StatusBarEntry.indentation,
      StatusBarEntry.encoding,
      StatusBarEntry.lineEnding,
      StatusBarEntry.language,
      StatusBarEntry.typeScriptVersion,
      StatusBarEntry.detectedLanguage,
      StatusBarEntry.overtype,
      if (!notificationAtStart) StatusBarEntry.notification,
      StatusBarEntry.panel,
    ].map(entry).where(_isAvailable).toList(growable: false);
    if (visible.isEmpty) return KeyEventResult.ignored;
    final current = visible.indexWhere((node) => node.hasPrimaryFocus);
    final fromEdge =
        key == LogicalKeyboardKey.home || key == LogicalKeyboardKey.end;
    final next = fromEdge || current < 0
        ? (direction > 0 ? 0 : visible.length - 1)
        : (current + direction) % visible.length;
    final target = visible[next];
    _lastEntry = target;
    target.requestFocus();
    return KeyEventResult.handled;
  }

  void dispose() {
    for (final node in _entries.values) {
      node.dispose();
    }
    root.dispose();
  }
}

class AlulaStatusBar extends StatelessWidget {
  const AlulaStatusBar({
    super.key,
    required this.state,
    required this.detail,
    this.detailIsDefault = false,
    required this.lspStatus,
    this.lspIsIdle = false,
    required this.problems,
    this.onToggleProblems,
    this.gitStatus,
    this.gitBlame,
    required this.tabCount,
    required this.abiVersion,
    this.resourcePressure,
    this.availableBytes,
    this.totalBytes,
    this.resourceSource,
    required this.syncCount,
    required this.panelCollapsed,
    required this.onTogglePanel,
    this.lockedScrolling = false,
    this.onToggleLockedScrolling,
    this.positionLabel,
    this.onPositionTap,
    this.indentationLabel,
    this.onIndentationTap,
    this.encodingLabel,
    this.encodingTooltip,
    this.lineEndingLabel,
    this.onEncodingTap,
    this.onLineEndingTap,
    this.languageLabel,
    this.onLanguageTap,
    this.typeScriptVersion,
    this.typeScriptServerPath,
    this.onTypeScriptVersionTap,
    this.detectedLanguageTooltip,
    this.onDetectedLanguageTap,
    this.overtypeMode = false,
    this.onToggleOvertype,
    this.notificationButton,
    this.notificationAtStart = false,
    this.keyboardFocus,
    this.onLeaveFocus,
    this.layoutDensity = WorkbenchLayoutDensity.standard,
    this.hasWorkspace = false,
  });

  final WbSyncState state;
  final String detail;
  final bool detailIsDefault;
  final String lspStatus;
  final bool lspIsIdle;
  final ProblemsStatusCounts problems;
  final VoidCallback? onToggleProblems;
  final int tabCount;
  final int abiVersion;
  final String? resourcePressure;
  final int? availableBytes;
  final int? totalBytes;
  final String? resourceSource;
  final int syncCount;
  final bool panelCollapsed;
  final VoidCallback onTogglePanel;
  final bool lockedScrolling;
  final VoidCallback? onToggleLockedScrolling;
  final Widget? positionLabel;
  final VoidCallback? onPositionTap;
  final String? indentationLabel;
  final VoidCallback? onIndentationTap;
  final String? encodingLabel;
  final String? encodingTooltip;
  final String? lineEndingLabel;
  final VoidCallback? onEncodingTap;
  final VoidCallback? onLineEndingTap;
  final String? languageLabel;
  final VoidCallback? onLanguageTap;
  final String? typeScriptVersion;
  final String? typeScriptServerPath;
  final VoidCallback? onTypeScriptVersionTap;
  final String? detectedLanguageTooltip;
  final VoidCallback? onDetectedLanguageTap;
  final bool overtypeMode;
  final VoidCallback? onToggleOvertype;

  final Widget? gitStatus;
  final Widget? gitBlame;
  final Widget? notificationButton;
  final bool notificationAtStart;
  final StatusBarKeyboardFocus? keyboardFocus;
  final VoidCallback? onLeaveFocus;
  final WorkbenchLayoutDensity layoutDensity;
  final bool hasWorkspace;

  @override
  Widget build(BuildContext context) {
    final compact = layoutDensity == WorkbenchLayoutDensity.compact;
    final combinedCount =
        onToggleProblems == null ? ' · 诊断 ${problems.total}' : '';
    final connectionInfo = '$detail\n$lspStatus$combinedCount · 标签 $tabCount · '
        'ABI v$abiVersion · 同步 $syncCount 次';
    final focus = keyboardFocus;
    final colors = WorkbenchColors.of(context);
    // The main window's floating panels already draw their own bottom edges.
    // Keep contrast and explicit theme overrides separate from keyboard focus.
    final borderId =
        hasWorkspace ? 'statusBar.border' : 'statusBar.noFolderBorder';
    final showBorder = colors['contrastBorder'] != null ||
        colors.overrides.containsKey(borderId);
    final foreground = colors[hasWorkspace
            ? 'statusBar.foreground'
            : 'statusBar.noFolderForeground'] ??
        colors.foreground;
    final bar = Container(
      key: const ValueKey('workbench-status-surface'),
      height: compact ? 22 : 28,
      padding: EdgeInsets.only(left: compact ? 6 : 12, right: 1),
      decoration: BoxDecoration(
        color: colors[hasWorkspace
                ? 'statusBar.background'
                : 'statusBar.noFolderBackground'] ??
            colors.background,
      ),
      foregroundDecoration: showBorder
          ? BoxDecoration(border: Border(top: colors.borderSide(borderId)))
          : null,
      child: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: foreground,
            fontSize: WorkbenchFontSizes.statusBar,
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: foreground),
            child: Row(
              children: [
                if (notificationButton != null && notificationAtStart) ...[
                  notificationButton!,
                  const SizedBox(width: 8),
                ],
                Tooltip(
                  message: connectionInfo,
                  child: SizedBox(
                    width: 28,
                    child: Center(child: _stateIcon()),
                  ),
                ),
                if (gitStatus != null) Expanded(flex: 2, child: gitStatus!),
                if (gitBlame != null) Expanded(flex: 2, child: gitBlame!),
                if (onToggleProblems case final toggleProblems?) ...[
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: problems.description,
                    child: Tooltip(
                      message: problems.description,
                      excludeFromSemantics: true,
                      child: _StatusBarItem(
                        itemKey: const ValueKey('status-problems'),
                        focusNode: focus?.entry(StatusBarEntry.problems),
                        onTap: toggleProblems,
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _problemCount('error', problems.errors),
                              const SizedBox(width: 4),
                              _problemCount('warning', problems.warnings),
                              if (problems.infos > 0) ...[
                                const SizedBox(width: 4),
                                _problemCount('info', problems.infos),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                Expanded(
                  flex: 8,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 16),
                    child: _messagesAndActions(compact),
                  ),
                ),
                if (notificationButton != null && !notificationAtStart)
                  notificationButton!,
                const SizedBox(width: 1),
                _StatusBarItem(
                  itemKey: const ValueKey('status-panel'),
                  focusNode: focus?.entry(StatusBarEntry.panel),
                  onTap: onTogglePanel,
                  child: Icon(
                    panelCollapsed
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (focus == null) return bar;

    return Focus(
      key: const ValueKey('status-bar-keyboard-focus'),
      focusNode: focus.root,
      skipTraversal: true,
      onKeyEvent: (_, event) => focus.handleKey(
        event,
        notificationAtStart: notificationAtStart,
        onLeaveFocus: onLeaveFocus,
      ),
      child: ListenableBuilder(
        listenable: focus.root,
        child: bar,
        builder: (context, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: focus.root.hasPrimaryFocus
                ? Border.fromBorderSide(
                    colors.borderSide('statusBar.focusBorder'))
                : null,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _messagesAndActions(bool compact) {
    final showDetail = !detailIsDefault ||
        state == WbSyncState.error ||
        state == WbSyncState.mismatch;
    final actions = _editorActions(compact);
    // Give the editor entries their natural widths as one right-aligned group.
    // Reserve space for active messages, never for idle connection counters.
    return LayoutBuilder(
      builder: (context, constraints) {
        final actionWidth = showDetail || !lspIsIdle
            ? constraints.maxWidth * 0.8
            : constraints.maxWidth;
        return Row(
          children: [
            if (showDetail) Expanded(child: _message(detail)),
            if (!lspIsIdle) Expanded(child: _message(lspStatus)),
            if (!showDetail && lspIsIdle) const Spacer(),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: actionWidth),
              child: FittedBox(fit: BoxFit.scaleDown, child: actions),
            ),
          ],
        );
      },
    );
  }

  Widget _message(String text) => Tooltip(
        message: text,
        excludeFromSemantics: true,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        ),
      );

  Widget _editorActions(bool compact) {
    final focus = keyboardFocus;
    final pressureAlert =
        resourcePressure == 'warn' || resourcePressure == 'critical';
    final pressureColor = pressureAlert ? _resourceColor : null;
    Widget action(
      StatusBarEntry entry,
      String key,
      VoidCallback onTap,
      String tooltip,
      Widget child,
    ) =>
        _StatusBarItem(
          itemKey: ValueKey(key),
          focusNode: focus?.entry(entry),
          onTap: onTap,
          child: Tooltip(message: tooltip, child: child),
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: compact ? 8 : 16,
      children: [
        if (lockedScrolling && onToggleLockedScrolling != null)
          LockedScrollingStatusItem(
            onToggle: onToggleLockedScrolling!,
            focusNode: focus?.entry(StatusBarEntry.lockedScrolling),
          ),
        if (positionLabel != null && onPositionTap != null)
          action(
            StatusBarEntry.position,
            'status-position',
            onPositionTap!,
            '转到行/列',
            positionLabel!,
          ),
        if (indentationLabel != null && onIndentationTap != null)
          action(
            StatusBarEntry.indentation,
            'status-indentation',
            onIndentationTap!,
            '选择缩进',
            Text(indentationLabel!),
          ),
        if (encodingLabel != null && onEncodingTap != null)
          action(
            StatusBarEntry.encoding,
            'status-encoding',
            onEncodingTap!,
            encodingTooltip ?? '文件编码',
            Text(encodingLabel!),
          ),
        if (lineEndingLabel != null && onLineEndingTap != null)
          action(
            StatusBarEntry.lineEnding,
            'status-line-ending',
            onLineEndingTap!,
            '行尾格式',
            Text(lineEndingLabel!),
          ),
        if (languageLabel != null && onLanguageTap != null)
          action(
            StatusBarEntry.language,
            'status-language',
            onLanguageTap!,
            '更改语言模式（$languageLabel）',
            Text(languageLabel!),
          ),
        if (typeScriptVersion != null && onTypeScriptVersionTap != null)
          action(
            StatusBarEntry.typeScriptVersion,
            'status-typescript-version',
            onTypeScriptVersionTap!,
            typeScriptServerPath ?? '选择 TypeScript 版本',
            Text('TS $typeScriptVersion'),
          ),
        if (detectedLanguageTooltip != null && onDetectedLanguageTap != null)
          action(
            StatusBarEntry.detectedLanguage,
            'status-detected-language',
            onDetectedLanguageTap!,
            detectedLanguageTooltip!,
            const Icon(Icons.lightbulb_outline, size: 14),
          ),
        if (overtypeMode && onToggleOvertype != null)
          action(
            StatusBarEntry.overtype,
            'status-overtype',
            onToggleOvertype!,
            '启用插入模式',
            const Text('OVR'),
          ),
        if (resourcePressure != null)
          Tooltip(
            message: _resourceDetails,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text(
                  pressureAlert ? _resourceLabel : '资源',
                  style: TextStyle(color: pressureColor),
                ),
                ProductIcon('chip', size: 16, color: pressureColor),
              ],
            ),
          ),
      ],
    );
  }

  Widget _problemCount(String icon, int count) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        ProductIcon(icon, size: 16),
        Text(_packProblemCount(count)),
      ],
    );
  }

  static String _packProblemCount(int count) {
    if (count >= 10000) return '10K+';
    if (count >= 1000) return '${count ~/ 1000}K';
    return '$count';
  }

  String get _resourceLabel => switch (resourcePressure) {
        'warn' => '资源告警',
        'critical' => '资源紧张',
        _ => '资源正常',
      };

  Color get _resourceColor => switch (resourcePressure) {
        'warn' => Colors.orangeAccent,
        'critical' => Colors.redAccent,
        _ => Colors.greenAccent,
      };

  String get _resourceDetails {
    final available = availableBytes;
    final total = totalBytes;
    if (available == null || total == null) return _resourceLabel;
    return '$_resourceLabel · 可用 ${_formatBytes(available)} / '
        '${_formatBytes(total)} · ${resourceSource ?? 'system'}';
  }

  static String _formatBytes(int bytes) {
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  Widget _stateIcon() => switch (state) {
        WbSyncState.idle => const ProductIcon('remote', size: 16),
        WbSyncState.synced =>
          const ProductIcon('pass', size: 16, color: Colors.greenAccent),
        WbSyncState.mismatch =>
          const ProductIcon('warning', size: 16, color: Colors.orangeAccent),
        WbSyncState.error =>
          const ProductIcon('error', size: 16, color: Colors.redAccent),
      };
}

/// The state colors on status actions track the same hover, press, and focus
/// states used by the underlying InkWell.
class _StatusBarItem extends StatefulWidget {
  const _StatusBarItem({
    this.itemKey,
    this.focusNode,
    required this.onTap,
    required this.child,
    this.prominent = false,
  });

  final Key? itemKey;
  final FocusNode? focusNode;
  final VoidCallback onTap;
  final Widget child;
  final bool prominent;

  @override
  State<_StatusBarItem> createState() => _StatusBarItemState();
}

class _StatusBarItemState extends State<_StatusBarItem> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    return ValueListenableBuilder(
      valueListenable: _states,
      child: widget.child,
      builder: (context, states, child) {
        final pressed = states.contains(WidgetState.pressed);
        final hovered = states.contains(WidgetState.hovered);
        final focused = states.contains(WidgetState.focused);
        final background = pressed
            ? colors['statusBarItem.activeBackground']
            : widget.prominent
                ? colors[hovered
                    ? 'statusBarItem.prominentHoverBackground'
                    : 'statusBarItem.prominentBackground']
                : (hovered ? colors['statusBarItem.hoverBackground'] : null);
        final foreground = widget.prominent
            ? colors[hovered
                ? 'statusBarItem.prominentHoverForeground'
                : 'statusBarItem.prominentForeground']
            : (hovered ? colors['statusBarItem.hoverForeground'] : null);
        return InkWell(
          key: widget.itemKey,
          focusNode: widget.focusNode,
          statesController: _states,
          onTap: widget.onTap,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: Container(
            decoration: BoxDecoration(color: background),
            foregroundDecoration: focused
                ? BoxDecoration(
                    border: Border.fromBorderSide(
                    colors.borderSide('statusBarItem.focusBorder'),
                  ))
                : const BoxDecoration(),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: foreground),
              child: IconTheme.merge(
                data: IconThemeData(color: foreground),
                child: child!,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The same active-only status action is used by each workbench window.
class LockedScrollingStatusItem extends StatelessWidget {
  const LockedScrollingStatusItem({
    super.key,
    required this.onToggle,
    this.focusNode,
  });

  final VoidCallback onToggle;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        child: _StatusBarItem(
          itemKey: const ValueKey('status-bar-locked-scrolling'),
          prominent: true,
          focusNode: focusNode,
          onTap: onToggle,
          child: const Tooltip(
            message: '滚动锁定已开启',
            excludeFromSemantics: true,
            child: SizedBox(
              height: 20,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    '滚动已锁定',
                    style: TextStyle(fontSize: 12),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
