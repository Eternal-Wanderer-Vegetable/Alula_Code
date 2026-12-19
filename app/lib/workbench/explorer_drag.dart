import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'workspace_state.dart';

class ExplorerResourceDrag extends ChangeNotifier {
  ExplorerResourceDrag(this.roots);

  final WorkspaceRoots roots;
  List<String> paths = const [];
  bool cancelled = false;

  bool get copy => defaultTargetPlatform == TargetPlatform.macOS
      ? HardwareKeyboard.instance.isAltPressed
      : HardwareKeyboard.instance.isControlPressed;

  bool handleKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      cancelled = true;
      notifyListeners();
      return true;
    }
    notifyListeners();
    return false;
  }
}

Widget explorerDragSource({
  required WorkspaceRoots roots,
  required String label,
  required List<String> Function() selection,
  required Widget child,
}) {
  final drag = ExplorerResourceDrag(roots);
  return Draggable<ExplorerResourceDrag>(
    data: drag,
    allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
    maxSimultaneousDrags: 1,
    dragAnchorStrategy: pointerDragAnchorStrategy,
    onDragStarted: () {
      drag.cancelled = false;
      drag.paths = selection();
    },
    feedback: _ExplorerDragFeedback(drag: drag, label: label),
    child: child,
  );
}

class _ExplorerDragFeedback extends StatefulWidget {
  const _ExplorerDragFeedback({required this.drag, required this.label});

  final ExplorerResourceDrag drag;
  final String label;

  @override
  State<_ExplorerDragFeedback> createState() => _ExplorerDragFeedbackState();
}

class _ExplorerDragFeedbackState extends State<_ExplorerDragFeedback> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(widget.drag.handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(widget.drag.handleKey);
    widget.drag.paths = const [];
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.drag,
        builder: (context, _) {
          final drag = widget.drag;
          if (drag.cancelled) return const SizedBox.shrink();
          final label =
              drag.paths.length > 1 ? '${drag.paths.length} 项资源' : widget.label;
          return Material(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text('${drag.copy ? '复制' : '移动'} · $label'),
            ),
          );
        },
      );
}

Widget explorerDropTarget({
  required bool Function(ExplorerResourceDrag) canDrop,
  required void Function(ExplorerResourceDrag) onDrop,
  required Widget child,
}) =>
    DragTarget<ExplorerResourceDrag>(
      // Keep the candidate when the copy modifier changes without pointer motion.
      onAcceptWithDetails: (details) {
        if (canDrop(details.data)) onDrop(details.data);
      },
      builder: (context, candidates, _) {
        final drag = candidates.firstOrNull;
        return ListenableBuilder(
          listenable: Listenable.merge([drag]),
          child: child,
          builder: (context, child) => DecoratedBox(
            decoration: BoxDecoration(
              border: drag != null && canDrop(drag)
                  ? Border.all(color: Theme.of(context).colorScheme.primary)
                  : null,
            ),
            position: DecorationPosition.foreground,
            child: child,
          ),
        );
      },
    );

Directory moveReplacingExplorerEntry(
  String source,
  String destination,
  void Function(String, String) move,
) {
  final backup =
      Directory(p.dirname(destination)).createTempSync('.alula-move-');
  final previous = p.join(backup.path, p.basename(destination));
  try {
    move(destination, previous);
  } catch (_) {
    backup.deleteSync();
    rethrow;
  }
  try {
    move(source, destination);
  } catch (error) {
    try {
      move(previous, destination);
    } catch (restoreError) {
      throw FileSystemException('$error\n还原失败：$restoreError', previous);
    }
    backup.deleteSync();
    rethrow;
  }
  return backup;
}
