/// 欢迎页与空编辑器组 watermark（docs/11 LAY-19a）。
///
/// 欢迎标签页复用工作台命令、最近项目历史和内置引导。
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'commands.dart';
import 'product_icon_theme.dart';
import 'recent_history_store.dart';
import 'workbench_colors.dart';

class WelcomePage extends StatelessWidget {
  const WelcomePage({
    super.key,
    required this.isCommandVisible,
    required this.onRunCommand,
    required this.recentFiles,
    required this.recentWorkspaces,
    required this.onOpenRecent,
    required this.showOnStartup,
    required this.onShowOnStartupChanged,
    required this.walkthroughCompletedSteps,
    required this.walkthroughStepCount,
    required this.onOpenWalkthrough,
    required this.walkthroughCardContentKey,
    required this.onClose,
  });

  /// 命令存在且可见（`when` 通过）时才渲染对应条目。
  final bool Function(String commandId) isCommandVisible;
  final void Function(String commandId) onRunCommand;
  final List<RecentHistoryEntry> recentFiles;
  final List<RecentHistoryEntry> recentWorkspaces;
  final void Function(RecentHistoryEntry entry) onOpenRecent;
  final bool showOnStartup;
  final ValueChanged<bool> onShowOnStartupChanged;
  final int walkthroughCompletedSteps;
  final int walkthroughStepCount;
  final VoidCallback onOpenWalkthrough;
  final GlobalKey walkthroughCardContentKey;
  final VoidCallback onClose;

  static const List<({String id, IconData icon, String label})> startActions = [
    (
      id: 'workbench.action.files.newUntitledFile',
      icon: Icons.note_add_outlined,
      label: '新建文本文件',
    ),
    (
      id: 'workbench.action.files.openFile',
      icon: Icons.description_outlined,
      label: '打开文件…',
    ),
    (
      id: 'file.openFolder',
      icon: Icons.folder_open_outlined,
      label: '打开文件夹…',
    ),
    (
      id: 'view.quickOpen',
      icon: Icons.search_outlined,
      label: '快速打开文件…',
    ),
    (
      id: 'workbench.action.quickOpenTerm',
      icon: Icons.terminal_outlined,
      label: '切换或新建终端…',
    ),
    (
      id: 'view.commandPalette',
      icon: Icons.terminal_outlined,
      label: '命令面板',
    ),
  ];

  static const List<({String id, IconData icon, String label})> helpActions = [
    (
      id: 'help.about',
      icon: Icons.info_outline,
      label: '关于 Alula Code',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final start = startActions
        .where((action) => isCommandVisible(action.id))
        .toList(growable: false);
    final help = helpActions
        .where((action) => isCommandVisible(action.id))
        .toList(growable: false);
    return Material(
      key: const ValueKey('welcome-page'),
      color: const Color(0xFF14161A),
      child: Stack(
        children: [
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      header: true,
                      child: const Text(
                        'Alula Code',
                        style: TextStyle(
                            fontSize: 26, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (start.isNotEmpty) ...[
                      _WelcomeSection(
                        title: '开始',
                        actions: start,
                        onRunCommand: onRunCommand,
                      ),
                      const SizedBox(height: 18),
                    ],
                    _WelcomeRecentSection(
                      files: recentFiles,
                      workspaces: recentWorkspaces,
                      onOpenRecent: onOpenRecent,
                      onShowAll: () => onRunCommand('file.openRecent'),
                    ),
                    const SizedBox(height: 18),
                    _WelcomeWalkthroughSection(
                      completedSteps: walkthroughCompletedSteps,
                      stepCount: walkthroughStepCount,
                      onOpen: onOpenWalkthrough,
                      contentKey: walkthroughCardContentKey,
                    ),
                    const SizedBox(height: 18),
                    if (help.isNotEmpty) ...[
                      _WelcomeSection(
                        title: '帮助',
                        actions: help,
                        onRunCommand: onRunCommand,
                      ),
                      const SizedBox(height: 18),
                    ],
                    CheckboxListTile(
                      key: const ValueKey('welcome-show-on-startup'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('启动时显示欢迎页'),
                      value: showOnStartup,
                      onChanged: (value) =>
                          onShowOnStartupChanged(value ?? showOnStartup),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 6,
            right: 10,
            child: IconButton(
              key: const ValueKey('welcome-close'),
              tooltip: '关闭欢迎页',
              onPressed: onClose,
              icon: Icon(Icons.close, size: 16, color: Colors.grey.shade400),
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomeWalkthroughSection extends StatelessWidget {
  const _WelcomeWalkthroughSection({
    required this.completedSteps,
    required this.stepCount,
    required this.onOpen,
    required this.contentKey,
  });

  final int completedSteps;
  final int stepCount;
  final VoidCallback onOpen;
  final GlobalKey contentKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Walkthroughs',
          key: const ValueKey('welcome-section-Walkthroughs'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.grey.shade300,
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          key: const ValueKey('welcome-walkthrough-open'),
          style: TextButton.styleFrom(
            foregroundColor: Colors.lightBlueAccent,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onOpen,
          child: Column(
            key: contentKey,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '开始使用 Alula Code',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 3),
              Text(
                '$completedSteps / $stepCount 个步骤已完成',
                key: const ValueKey('welcome-walkthrough-progress'),
                style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WelcomeRecentSection extends StatelessWidget {
  const _WelcomeRecentSection({
    required this.files,
    required this.workspaces,
    required this.onOpenRecent,
    required this.onShowAll,
  });

  final List<RecentHistoryEntry> files;
  final List<RecentHistoryEntry> workspaces;
  final void Function(RecentHistoryEntry entry) onOpenRecent;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    const previewLimit = 5;
    final workspaceCount = workspaces.take(previewLimit).length;
    final entries = <RecentHistoryEntry>[
      ...workspaces.take(previewLimit),
      ...files.take(previewLimit),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '最近',
          key: const ValueKey('welcome-section-最近'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.grey.shade300,
          ),
        ),
        const SizedBox(height: 6),
        if (entries.isEmpty)
          Text(
            '暂无最近项目',
            key: const ValueKey('welcome-recent-empty'),
            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
          )
        else ...[
          for (var index = 0; index < entries.length; index++)
            _WelcomeRecentButton(
              entry: entries[index],
              index: index < workspaceCount ? index : index - workspaceCount,
              onOpen: () => onOpenRecent(entries[index]),
            ),
          TextButton(
            key: const ValueKey('welcome-recent-more'),
            onPressed: onShowAll,
            child: const Text('更多最近项目…'),
          ),
        ],
      ],
    );
  }
}

class _WelcomeRecentButton extends StatelessWidget {
  const _WelcomeRecentButton({
    required this.entry,
    required this.index,
    required this.onOpen,
  });

  final RecentHistoryEntry entry;
  final int index;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final isWorkspace = entry.kind == RecentHistoryKind.workspace;
    final basename = entry.label.isEmpty ? entry.path : entry.label;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: TextButton.icon(
        key: ValueKey(
          'welcome-recent-${isWorkspace ? 'workspace' : 'file'}-$index',
        ),
        style: TextButton.styleFrom(
          foregroundColor: Colors.lightBlueAccent,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          minimumSize: const Size(0, 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 12),
        ),
        onPressed: onOpen,
        icon: Icon(
          isWorkspace ? Icons.folder_outlined : Icons.description_outlined,
          size: 15,
        ),
        label: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(basename, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              entry.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeSection extends StatelessWidget {
  const _WelcomeSection({
    required this.title,
    required this.actions,
    required this.onRunCommand,
  });

  final String title;
  final List<({String id, IconData icon, String label})> actions;
  final void Function(String commandId) onRunCommand;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          key: ValueKey('welcome-section-$title'),
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade300),
        ),
        const SizedBox(height: 6),
        for (final action in actions)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: TextButton.icon(
              key: ValueKey('welcome-action-${action.id}'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.lightBlueAccent,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12),
              ),
              onPressed: () => onRunCommand(action.id),
              icon: Icon(action.icon, size: 15),
              label: Text(action.label),
            ),
          ),
      ],
    );
  }
}

/// 空编辑器组 watermark：没有标签时提示并给出入口（上游空组 watermark）。
class EmptyEditorGroupWatermark extends StatelessWidget {
  const EmptyEditorGroupWatermark({
    super.key,
    required this.isCommandVisible,
    required this.hasRecent,
    required this.shortcutFor,
    required this.onRunCommand,
    required this.onShowWelcome,
  });

  final bool Function(String commandId) isCommandVisible;
  final bool hasRecent;
  final String? Function(String commandId) shortcutFor;
  final void Function(String commandId) onRunCommand;
  final VoidCallback onShowWelcome;

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    final muted = colors['descriptionForeground'] ?? colors.foreground;
    final background = colors['editorGroup.emptyBackground'] ??
        colors['editor.background'] ??
        colors.background;
    final dark =
        ThemeData.estimateBrightnessForColor(background) == Brightness.dark;
    final recent = hasRecent && isCommandVisible('file.openRecent');
    const quickOpen = (quickOpenCommandId, '转到文件', 'watermark-quick-open');
    const newFile = 'workbench.action.files.newUntitledFile';
    final actions = [
      (showCommandsCommandId, '显示所有命令', 'watermark-commands'),
      if (recent)
        ('file.openRecent', '打开最近项目', 'watermark-open-recent')
      else
        quickOpen,
      ('workbench.action.files.openFile', '打开文件', 'watermark-open-file'),
      ('file.openFolder', '打开文件夹', 'watermark-open-folder'),
    ].where((action) => isCommandVisible(action.$1)).toList();
    final actionStyle = TextButton.styleFrom(
      minimumSize: const Size(0, 28),
      foregroundColor: colors.foreground,
      visualDensity: VisualDensity.standard,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontSize: WorkbenchFontSizes.base,
            fontWeight: FontWeight.normal,
            letterSpacing: 0,
          ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );

    Widget extra(Key key, String label, String icon, VoidCallback run) {
      return SizedBox.square(
        dimension: 28,
        child: IconButton(
          key: key,
          tooltip: label,
          padding: EdgeInsets.zero,
          onPressed: run,
          icon: ProductIcon(icon, size: 16, color: muted),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, bounds) {
        final width = math.min(
            bounds.maxWidth, (bounds.maxWidth - 48).clamp(200.0, 320.0));
        // Reserve the commands, gap and footer first in a short split group.
        final mark = math.min(math.min(256.0, width),
            bounds.maxHeight - 28 * actions.length - 24 - 36);
        return Center(
          child: Semantics(
            container: true,
            label: '空编辑器组',
            child: SingleChildScrollView(
              primary: false,
              child: SizedBox(
                width: width,
                child: Column(
                  key: const ValueKey('empty-group-watermark'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (mark >= 32) ...[
                      CustomPaint(
                        key: const ValueKey('watermark-letterpress'),
                        size: Size.square(mark),
                        painter: _LetterpressPainter(Color.alphaBlend(
                          Colors.black.withValues(alpha: dark ? .3 : .1),
                          background,
                        )),
                      ),
                      const SizedBox(height: 24),
                    ],
                    for (final (id, label, icon) in actions)
                      TextButton(
                        key: ValueKey('watermark-action-$id'),
                        style: actionStyle,
                        onPressed: () => onRunCommand(id),
                        child: Row(
                          children: [
                            if (width >= 64) ...[
                              ProductIcon(icon, size: 16, color: muted),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                                child: Text(label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis)),
                            if (shortcutFor(id) case final shortcut?)
                              _WatermarkKeys(shortcut,
                                  dark: dark, showKeys: width >= 256),
                          ],
                        ),
                      ),
                    // Keep Alula's extra actions available without moving the
                    // primary shortcuts when a recent workspace is added.
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('此编辑器组没有打开的文件',
                            style: TextStyle(
                              fontSize: WorkbenchFontSizes.statusBar,
                              color: muted,
                            )),
                        if (recent && isCommandVisible(quickOpenCommandId))
                          extra(
                              const ValueKey(
                                  'watermark-action-$quickOpenCommandId'),
                              quickOpen.$2,
                              quickOpen.$3,
                              () => onRunCommand(quickOpenCommandId)),
                        if (isCommandVisible(newFile))
                          extra(
                              const ValueKey('watermark-action-$newFile'),
                              '新建无标题文件',
                              'watermark-new-file',
                              () => onRunCommand(newFile)),
                        extra(const ValueKey('watermark-show-welcome'), '显示欢迎页',
                            'home', onShowWelcome),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WatermarkKeys extends StatelessWidget {
  const _WatermarkKeys(this.shortcut,
      {required this.dark, required this.showKeys});

  final String shortcut;
  final bool dark;
  final bool showKeys;

  @override
  Widget build(BuildContext context) {
    // Flutter labels Space with a literal blank. Preserve it separately from
    // the space between strokes, including when keycaps are hidden.
    final label = shortcut.replaceAllMapped(
        RegExp(r'(^|[+ ]) (?= |$)'), (match) => '${match[1]}Space');
    if (!showKeys) {
      return Semantics(label: label, child: const SizedBox.shrink());
    }
    final colors = WorkbenchColors.of(context);
    final decoration = BoxDecoration(
      borderRadius: BorderRadius.circular(3),
      color: dark ? const Color(0x2C808080) : const Color(0x66EEEEEE),
      border: Border.all(
          color: colors['contrastBorder'] ??
              (dark ? const Color(0x99333333) : const Color(0x66CCCCCC))),
    );
    // Keep multi-word key labels together and distinguish chord boundaries.
    final strokes = label.split(RegExp(r'(?<!Page)(?<!Arrow) '));
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 152),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (index, stroke) in strokes.indexed) ...[
              if (index > 0) const SizedBox(width: 6),
              for (final (position, key)
                  in stroke.split(RegExp(r'(?<!\+)\+(?=.)')).indexed) ...[
                if (position > 0)
                  const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 2),
                      child: Text('+')),
                Container(
                  constraints:
                      const BoxConstraints(minWidth: 24, minHeight: 18),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: decoration,
                  child: Text(key,
                      style: const TextStyle(
                          fontSize: WorkbenchFontSizes.keybinding, height: 1)),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}

/// Editor outline measured on the pinned 256 px square watermark.
class _LetterpressPainter extends CustomPainter {
  const _LetterpressPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 256);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          const Rect.fromLTRB(6, 22, 250, 234), const Radius.circular(34)),
      pen,
    );
    canvas.drawLine(const Offset(80, 22), const Offset(80, 234), pen);
    for (final dy in const [57.0, 199.0]) {
      canvas.drawLine(Offset(116, dy), Offset(184, dy), pen);
    }
    for (final dy in const [93.0, 128.0, 163.0]) {
      canvas.drawLine(Offset(145, dy), Offset(213, dy), pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LetterpressPainter oldDelegate) =>
      oldDelegate.color != color;
}
