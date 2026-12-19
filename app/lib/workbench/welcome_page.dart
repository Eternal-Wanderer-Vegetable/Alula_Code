/// 欢迎页与空编辑器组 watermark（docs/11 LAY-19a）。
///
/// 欢迎标签页复用工作台命令、最近项目历史和内置引导。
library;

import 'package:material_ui/material_ui.dart';

import 'commands.dart';
import 'recent_history_store.dart';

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
    required this.onRunCommand,
    required this.onShowWelcome,
  });

  final bool Function(String commandId) isCommandVisible;
  final bool hasRecent;
  final void Function(String commandId) onRunCommand;
  final VoidCallback onShowWelcome;

  @override
  Widget build(BuildContext context) {
    final actions = [
      (id: showCommandsCommandId, label: '显示所有命令'),
      (id: quickOpenCommandId, label: '转到文件…'),
      if (hasRecent) (id: 'file.openRecent', label: '打开最近项目…'),
      (id: 'workbench.action.files.openFile', label: '打开文件…'),
      (id: 'file.openFolder', label: '打开文件夹…'),
      (id: 'workbench.action.files.newUntitledFile', label: '新建文件'),
    ];
    final actionStyle = TextButton.styleFrom(
      alignment: AlignmentDirectional.centerStart,
      minimumSize: const Size.fromHeight(28),
      foregroundColor: const Color(0xFFCCCCCC),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return LayoutBuilder(
      builder: (context, bounds) => Center(
        child: Semantics(
          container: true,
          label: '空编辑器组',
          child: SingleChildScrollView(
            primary: false,
            child: SizedBox(
              width: 310,
              child: Column(
                key: const ValueKey('empty-group-watermark'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.description_outlined,
                    size: (bounds.maxHeight * .33).clamp(32, 220).toDouble(),
                    color: const Color(0xFF181818),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '此编辑器组没有打开的文件',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF9D9D9D)),
                  ),
                  const SizedBox(height: 8),
                  for (final action in actions)
                    if (isCommandVisible(action.id))
                      TextButton(
                        key: ValueKey('watermark-action-${action.id}'),
                        style: actionStyle,
                        onPressed: () => onRunCommand(action.id),
                        child: Text(action.label),
                      ),
                  TextButton(
                    key: const ValueKey('watermark-show-welcome'),
                    style: actionStyle,
                    onPressed: onShowWelcome,
                    child: const Text('显示欢迎页'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
