import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'product_icon_theme.dart';
import 'workbench_colors.dart';

/// The Explorer's collapsible views share one leading chevron and title size.
class ExplorerSection extends StatelessWidget {
  const ExplorerSection({
    super.key,
    required this.title,
    required this.child,
    this.initiallyExpanded = false,
    this.onExpansionChanged,
  });

  final String title;
  final Widget child;
  final bool initiallyExpanded;
  final ValueChanged<bool>? onExpansionChanged;

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    final foreground =
        colors['sideBarSectionHeader.foreground'] ?? colors.foreground;
    return ListTileTheme.merge(
      minLeadingWidth: 16,
      horizontalTitleGap: 2,
      minVerticalPadding: 0,
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        onExpansionChanged: onExpansionChanged,
        tilePadding: const EdgeInsetsDirectional.only(start: 10, end: 8),
        minTileHeight: 28,
        shape: const Border(),
        collapsedShape: const Border(),
        showTrailingIcon: false,
        collapsedBackgroundColor: colors['sideBarSectionHeader.background'],
        textColor: foreground,
        collapsedTextColor: foreground,
        leading: Builder(builder: (context) {
          final controller = ExpansibleController.of(context);
          return ListenableBuilder(
            listenable: controller,
            builder: (context, _) => ProductIcon(
              controller.isExpanded ? 'chevron-down' : 'chevron-right',
              size: 16,
              color: foreground,
            ),
          );
        }),
        title: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: WorkbenchFontSizes.viewTitle,
                fontWeight: FontWeight.w600)),
        children: [child],
      ),
    );
  }
}

class EmptyFolderView extends StatelessWidget {
  const EmptyFolderView({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    return SingleChildScrollView(
      child: ExplorerSection(
        title: '无打开的文件夹',
        initiallyExpanded: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('尚未打开文件夹。',
                  style: TextStyle(
                    color: colors['sideBar.foreground'] ?? colors.foreground,
                    fontSize: WorkbenchFontSizes.base,
                  )),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('explorer-open-folder'),
                onPressed: onOpen,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 26),
                  visualDensity: VisualDensity.standard,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: colors.id == 'Dark Modern'
                      ? const Color(0xff0078d4)
                      : null,
                  foregroundColor:
                      colors.id == 'Dark Modern' ? Colors.white : null,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4)),
                  textStyle: const TextStyle(fontSize: WorkbenchFontSizes.base),
                ),
                child: const Text('打开文件夹'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
