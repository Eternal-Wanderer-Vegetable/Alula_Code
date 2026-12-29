import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'product_icon_theme.dart';
import 'workbench_colors.dart';

/// Keep each visible view usable in short sidebars and docked panels.
/// Give the lists a share of the available space, then scroll the stack
/// only when even the headers and minimum list heights no longer fit.
class ExplorerPanes extends StatelessWidget {
  const ExplorerPanes({
    super.key,
    required this.openEditorsExpanded,
    required this.flexibleViews,
    required this.headerCount,
    required this.builder,
  });

  final bool openEditorsExpanded;
  final int flexibleViews;
  final int headerCount;
  final List<Widget> Function(double openEditorsHeight, double timelineHeight)
      builder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      // Title, bottom inset and section headers. Leave space for find bars
      // inside flex views and for Timeline's source filters and first row.
      final reserved = 44.0 + 28 * headerCount + 80 * flexibleViews;
      final minimum = reserved + 120 + (openEditorsExpanded ? 44 : 0);
      final height = constraints.maxHeight.clamp(minimum, double.infinity);
      final available = height - reserved;
      final openHeight = openEditorsExpanded
          ? (available / 3).clamp(44.0, available - 120).clamp(44.0, 220.0)
          : 0.0;
      final timelineHeight = (available - openHeight).clamp(120.0, 240.0);
      return SingleChildScrollView(
        primary: false,
        child: SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: builder(openHeight, timelineHeight),
          ),
        ),
      );
    });
  }
}

/// Section dividers are inset and occupy one device pixel without changing
/// the height of either adjacent pane.
class ExplorerDivider extends StatelessWidget {
  const ExplorerDivider({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = WorkbenchColors.of(context)['sideBarSectionHeader.border'];
    return Stack(
      children: [
        child,
        if (color != null)
          PositionedDirectional(
            top: 0,
            start: 9,
            end: 9,
            height: 1 / MediaQuery.devicePixelRatioOf(context),
            child: IgnorePointer(child: ColoredBox(color: color)),
          ),
      ],
    );
  }
}

/// A toolbar belongs to its folder pane. Keep it keyboard reachable while
/// letting the title use the whole row when the pointer is elsewhere.
class ExplorerPaneHeader extends StatefulWidget {
  const ExplorerPaneHeader({
    super.key,
    required this.title,
    required this.expanded,
    required this.onToggle,
    this.showActions = false,
    this.actions = const [],
  });

  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final bool showActions;
  final List<Widget> actions;

  @override
  State<ExplorerPaneHeader> createState() => _ExplorerPaneHeaderState();
}

class _ExplorerPaneHeaderState extends State<ExplorerPaneHeader> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    final foreground =
        colors['sideBarSectionHeader.foreground'] ?? colors.foreground;
    final show = widget.showActions || _hovered || _focused;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) {
          if (mounted) setState(() => _focused = value);
        },
        child: ColoredBox(
          color:
              colors['sideBarSectionHeader.background'] ?? Colors.transparent,
          child: LayoutBuilder(builder: (context, constraints) {
            final count = ((constraints.maxWidth - 76) / 24)
                .floor()
                .clamp(0, widget.actions.length);
            return Stack(alignment: AlignmentDirectional.centerEnd, children: [
              Semantics(
                expanded: widget.expanded,
                child: InkWell(
                  onTap: widget.onToggle,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 28),
                    padding: EdgeInsetsDirectional.only(
                      start: 11,
                      end: show ? count * 24.0 + 6 : 8,
                    ),
                    child: Row(children: [
                      ProductIcon(
                          widget.expanded ? 'chevron-down' : 'chevron-right',
                          size: 16,
                          color: foreground),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text(widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: foreground,
                              fontSize: WorkbenchFontSizes.viewTitle,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                            )),
                      ),
                    ]),
                  ),
                ),
              ),
              if (count > 0)
                Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: IgnorePointer(
                      ignoring: !show,
                      child: Opacity(
                        opacity: show ? 1 : 0,
                        alwaysIncludeSemantics: true,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          for (final action in widget.actions.take(count))
                            SizedBox.square(dimension: 24, child: action),
                        ]),
                      ),
                    )),
            ]);
          }),
        ),
      ),
    );
  }
}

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
        tilePadding: const EdgeInsetsDirectional.only(start: 11, end: 8),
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
                letterSpacing: 0,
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
          padding: const EdgeInsets.fromLTRB(21, 13, 21, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('尚未打开文件夹。',
                  style: TextStyle(
                    color: colors['sideBar.foreground'] ?? colors.foreground,
                    fontSize: WorkbenchFontSizes.base,
                    letterSpacing: 0,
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
                  textStyle: const TextStyle(
                      fontSize: WorkbenchFontSizes.base, letterSpacing: 0),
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
