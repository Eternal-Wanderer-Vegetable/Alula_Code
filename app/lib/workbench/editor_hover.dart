import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../bridge/alula_core.dart';
import 'workbench_markdown.dart';

typedef EditorHoverRange = ({int start, int end});

class EditorHoverPart {
  const EditorHoverPart(this.range, this.contents,
      {this.label, this.actions = const {}, this.media});

  final EditorHoverRange range;
  final List<HoverContent> contents;
  final Widget? media;
  final String? label;
  final Map<String, VoidCallback> actions;

  bool contains(int offset) => range.start <= offset && offset <= range.end;
}

/// Interpret only the targets that the workbench's document-link route knows.
Uri? editorHoverLink(String value, String? sourceUri) {
  if (value.isEmpty || RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) return null;
  var uri = Uri.tryParse(value);
  if (uri == null) return null;
  if (!uri.hasScheme) {
    final base = sourceUri == null ? null : Uri.tryParse(sourceUri);
    if (base?.scheme != 'file' || uri.hasAuthority) return null;
    uri = base!.resolveUri(uri);
  }
  if (uri.scheme == 'http' || uri.scheme == 'https') {
    return uri.host.isNotEmpty && uri.userInfo.isEmpty ? uri : null;
  }
  if (uri.scheme != 'file' ||
      uri.authority.isNotEmpty ||
      !uri.path.startsWith('/') ||
      uri.path.startsWith('//')) {
    return null;
  }
  return uri;
}

class EditorHoverInputRegion extends StatelessWidget {
  const EditorHoverInputRegion({
    super.key,
    required this.onHover,
    required this.onExit,
    required this.onPress,
    required this.onScroll,
    required this.child,
  });

  final PointerHoverEventListener onHover;
  final VoidCallback onExit;
  final VoidCallback onPress;
  final VoidCallback onScroll;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollUpdateNotification) onScroll();
          return false;
        },
        child: MouseRegion(
          onHover: onHover,
          onExit: (_) => onExit(),
          child: Listener(onPointerDown: (_) => onPress(), child: child),
        ),
      );
}

class EditorHoverPopup extends StatelessWidget {
  const EditorHoverPopup({
    super.key,
    required this.anchor,
    required this.preferAbove,
    required this.pinned,
    required this.loading,
    required this.parts,
    required this.focusNode,
    required this.onEnter,
    required this.onExit,
    required this.onPin,
    required this.onClose,
    required this.openLink,
  });

  final Rect anchor;
  final bool preferAbove;
  final bool pinned;
  final bool loading;
  final List<EditorHoverPart> parts;
  final FocusNode focusNode;
  final VoidCallback onEnter;
  final VoidCallback onExit;
  final VoidCallback onPin;
  final VoidCallback onClose;
  final VoidCallback? Function(String) openLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      const inset = 8.0;
      const gap = 4.0;
      final width = math.min(460.0, constraints.maxWidth - 2 * inset);
      final above = anchor.top - inset - gap;
      final below = constraints.maxHeight - anchor.bottom - inset - gap;
      final placeAbove = preferAbove
          ? above >= 150 || above >= below && below < 150
          : below < 150 && above > below;
      final height = math.min(300.0, placeAbove ? above : below);
      if (height < 54 ||
          width < 80 ||
          anchor.bottom < 0 ||
          anchor.top > constraints.maxHeight ||
          anchor.right < 0 ||
          anchor.left > constraints.maxWidth) {
        return const SizedBox.shrink();
      }
      final left = anchor.left
          .clamp(inset, constraints.maxWidth - width - inset)
          .toDouble();
      return Stack(children: [
        Positioned(
          left: left,
          top: placeAbove ? null : anchor.bottom + gap,
          bottom: placeAbove ? constraints.maxHeight - anchor.top + gap : null,
          width: width,
          child: MouseRegion(
            key: const ValueKey('editor-hover-popup'),
            onEnter: (_) => onEnter(),
            onExit: (_) => onExit(),
            child: TextFieldTapRegion(
              child: Focus(
                focusNode: focusNode,
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.escape) {
                    onClose();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Material(
                  elevation: 5,
                  color: theme.colorScheme.surfaceContainerHigh,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                    side: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: height),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 2, 8, 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: ExcludeFocus(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _action(
                                      'editor-hover-pin',
                                      pinned ? '取消固定悬停' : '固定悬停',
                                      pinned
                                          ? Icons.push_pin
                                          : Icons.push_pin_outlined,
                                      onPin),
                                  _action('editor-hover-close', '关闭悬停',
                                      Icons.close, onClose),
                                ],
                              ),
                            ),
                          ),
                          Flexible(
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final (index, part)
                                      in parts.indexed) ...[
                                    if (index != 0) const Divider(height: 8),
                                    if (part.label case final label?)
                                      Text(label,
                                          style: theme.textTheme.labelSmall),
                                    if (part.media case final preview?)
                                      preview
                                    else
                                      for (final fragment in part.contents)
                                        if (fragment.format ==
                                            HoverFormat.markdown)
                                          ...workbenchMarkdownBlocks(
                                            context,
                                            fragment.text,
                                            wrapCode: true,
                                            openLink: openLink,
                                          )
                                        else if (fragment.format ==
                                            HoverFormat.code)
                                          workbenchCodeBlock(
                                            context,
                                            fragment.text,
                                            wrap: true,
                                            key: const ValueKey(
                                                'editor-hover-code'),
                                          )
                                        else
                                          Text(fragment.text),
                                    if (part.actions.isNotEmpty)
                                      Wrap(children: [
                                        for (final action
                                            in part.actions.entries)
                                          TextButton(
                                            onPressed: action.value,
                                            child: Text(action.key),
                                          ),
                                      ]),
                                  ],
                                  if (loading) const Text('正在读取悬停内容…'),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]);
    });
  }

  Widget _action(String key, String label, IconData icon, VoidCallback run) =>
      IconButton(
        key: ValueKey(key),
        tooltip: label,
        constraints: const BoxConstraints.tightFor(width: 28, height: 25),
        padding: EdgeInsets.zero,
        iconSize: 15,
        onPressed: run,
        icon: Icon(icon),
      );
}
