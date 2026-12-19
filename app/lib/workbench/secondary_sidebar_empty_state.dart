import 'package:material_ui/material_ui.dart';

import 'workbench_colors.dart';

class SecondarySidebarEmptyState extends StatelessWidget {
  const SecondarySidebarEmptyState({super.key, this.title = '次侧栏'});

  static const semanticsLabel = '次侧栏为空。当前没有分配的视图。';
  final String title;

  String get _semanticsLabel =>
      title == '次侧栏' ? semanticsLabel : '$title为空。当前没有分配的视图。';

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    return ColoredBox(
      color: colors['sideBar.background'] ?? Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 34,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: colors['sideBarTitle.background'],
              border: Border(bottom: colors.borderSide('sideBarTitle.border')),
            ),
            child: Text(
              title,
              style: TextStyle(
                color: colors['sideBarTitle.foreground'] ??
                    colors['sideBar.foreground'] ??
                    colors.foreground,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Semantics(
                container: true,
                liveRegion: true,
                label: _semanticsLabel,
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.inbox_outlined,
                        size: 28,
                        color: colors['descriptionForeground'],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '此侧栏暂时没有视图',
                        style: TextStyle(
                          color: colors['descriptionForeground'],
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
