import 'package:material_ui/material_ui.dart';

import 'product_icon_theme.dart';

/// Close action for an ordinary, closeable editor tab.
///
/// The action slot stays in the layout when the glyph is transparent, matching
/// Code-OSS's default reserved action area. A disabled action is also removed
/// from pointer and keyboard focus navigation.
class EditorTabCloseAction extends StatefulWidget {
  const EditorTabCloseAction({
    super.key,
    required this.actionKey,
    required this.enabled,
    required this.emphasized,
    required this.onPressed,
    this.dirty = false,
    this.useProductIcon = false,
    this.width = 12,
  });

  final Key actionKey;
  final bool enabled;
  final bool emphasized;
  final VoidCallback onPressed;
  final bool dirty;
  final bool useProductIcon;
  final double width;

  @override
  State<EditorTabCloseAction> createState() => _EditorTabCloseActionState();
}

class _EditorTabCloseActionState extends State<EditorTabCloseAction> {
  late final FocusNode _focusNode = FocusNode(
    debugLabel: 'editor tab close action',
  );
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant EditorTabCloseAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    _focusNode.canRequestFocus = widget.enabled;
    if (!widget.enabled && _focusNode.hasFocus) _focusNode.unfocus();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showDirty = widget.dirty &&
        (!widget.enabled || (!_hovered && !_focusNode.hasFocus));
    final showGlyph = showDirty ||
        widget.enabled && (widget.emphasized || _focusNode.hasFocus);
    return SizedBox(
      width: widget.width,
      height: 20,
      child: ExcludeSemantics(
        excluding: !widget.enabled,
        child: Semantics(
          label: '关闭',
          button: true,
          enabled: widget.enabled,
          onTap: widget.enabled ? widget.onPressed : null,
          child: IgnorePointer(
            ignoring: !widget.enabled,
            child: Opacity(
              opacity: showGlyph ? 1 : 0,
              child: InkWell(
                key: widget.actionKey,
                focusNode: _focusNode,
                canRequestFocus: widget.enabled,
                excludeFromSemantics: true,
                onFocusChange: (_) {
                  if (mounted) setState(() {});
                },
                onTap: widget.enabled ? widget.onPressed : null,
                onHover: (hovered) => setState(() => _hovered = hovered),
                child: showDirty
                    ? const Icon(Icons.circle, size: 8, color: Colors.white)
                    : widget.useProductIcon
                        ? const ProductIcon('close', size: 12)
                        : const Icon(Icons.close, size: 12, color: Colors.grey),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
