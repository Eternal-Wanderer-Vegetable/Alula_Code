import 'dart:collection';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:material_ui/material_ui.dart';

const auxiliaryWindowBoundsMethod = 'alula_auxiliary_window_bounds';
const auxiliaryWindowBoundsQueryMethod = 'alula_auxiliary_window_bounds_query';
const auxiliaryDocumentTransferPrepareMethod =
    'alula_auxiliary_document_transfer_prepare';
const auxiliaryDocumentTransferCommitMethod =
    'alula_auxiliary_document_transfer_commit';
const auxiliaryDocumentTransferAbortMethod =
    'alula_auxiliary_document_transfer_abort';
const auxiliaryDocumentTransferStatusMethod =
    'alula_auxiliary_document_transfer_status';
const auxiliaryWindowCloseReturnMethod = 'alula_auxiliary_closed';
const auxiliaryWindowCloseWithOwnerMethod =
    'alula_auxiliary_close_with_owner_v1';
const auxiliaryTabReturnPrepareMethod = 'alula_auxiliary_tab_return_prepare';
const auxiliaryTabReturnFinishMethod = 'alula_auxiliary_tab_return_finish';
const maxAuxiliaryWindowBounds = 32;

/// Only a same-application drag can carry this ticket. The document stays in
/// the auxiliary engine until the drop target requests it over the window channel.
class AuxiliaryTabDragTicket {
  const AuxiliaryTabDragTicket(this.windowId, this.sequence);

  static const _kind = 'alula.auxiliaryEditorTab';

  final String windowId;
  final int sequence;

  Map<String, Object?> toLocalData() => {
        'kind': _kind,
        'windowId': windowId,
        'sequence': sequence,
      };

  static AuxiliaryTabDragTicket? tryParse(Object? value) {
    if (value is! Map || value['kind'] != _kind) return null;
    final windowId = value['windowId'];
    final sequence = value['sequence'];
    if (windowId is! String ||
        windowId.isEmpty ||
        sequence is! int ||
        sequence <= 0) {
      return null;
    }
    return AuxiliaryTabDragTicket(windowId, sequence);
  }
}

class AuxiliaryWindowBounds {
  const AuxiliaryWindowBounds({
    required this.windowId,
    required this.sequence,
    required this.bounds,
  });

  final String windowId;
  final int sequence;
  final Rect bounds;

  Map<String, Object?> toMap() => {
        'windowId': windowId,
        'sequence': sequence,
        'left': bounds.left,
        'top': bounds.top,
        'width': bounds.width,
        'height': bounds.height,
      };

  static AuxiliaryWindowBounds? tryParse(Object? value) {
    if (value is! Map) return null;
    final windowId = value['windowId'];
    final sequence = value['sequence'];
    final left = value['left'];
    final top = value['top'];
    final width = value['width'];
    final height = value['height'];
    if (windowId is! String ||
        windowId.isEmpty ||
        sequence is! int ||
        sequence <= 0 ||
        left is! num ||
        top is! num ||
        width is! num ||
        height is! num) {
      return null;
    }
    final x = left.toDouble();
    final y = top.toDouble();
    final w = width.toDouble();
    final h = height.toDouble();
    if (!x.isFinite ||
        !y.isFinite ||
        !w.isFinite ||
        !h.isFinite ||
        w <= 0 ||
        h <= 0) {
      return null;
    }
    return AuxiliaryWindowBounds(
      windowId: windowId,
      sequence: sequence,
      bounds: Rect.fromLTWH(x, y, w, h),
    );
  }
}

/// Event-driven, bounded bounds registry used only to route an editor drop.
/// Ambiguous overlap is rejected so the caller can keep the source document.
class AuxiliaryWindowBoundsRegistry {
  AuxiliaryWindowBoundsRegistry({this.capacity = maxAuxiliaryWindowBounds})
      : assert(capacity > 0);

  final int capacity;
  final LinkedHashMap<String, AuxiliaryWindowBounds> _windows =
      LinkedHashMap<String, AuxiliaryWindowBounds>();

  int get length => _windows.length;

  bool update(AuxiliaryWindowBounds bounds) {
    final existing = _windows[bounds.windowId];
    if (existing != null && bounds.sequence <= existing.sequence) return false;
    if (existing == null && _windows.length >= capacity) return false;
    _windows[bounds.windowId] = bounds;
    return true;
  }

  bool remove(String windowId) => _windows.remove(windowId) != null;

  void clear() => _windows.clear();

  int windowCountAt(Offset pointer) {
    if (!pointer.dx.isFinite || !pointer.dy.isFinite) return 0;
    var matches = 0;
    for (final bounds in _windows.values) {
      if (bounds.bounds.contains(pointer)) matches++;
    }
    return matches;
  }

  String? uniqueWindowAt(Offset pointer) {
    if (!pointer.dx.isFinite || !pointer.dy.isFinite) return null;
    String? match;
    for (final entry in _windows.entries) {
      if (!entry.value.bounds.contains(pointer)) continue;
      if (match != null) return null;
      match = entry.key;
    }
    return match;
  }
}

const auxiliaryEditorGroupsMethod = 'alula_auxiliary_editor_groups_v1';
const auxiliaryReceiveViewMethod = 'alula_auxiliary_receive_view_v1';
const auxiliaryDocumentChangedMethod = 'alula_auxiliary_document_changed_v1';
const auxiliaryViewReadyMethod = 'alula_auxiliary_view_ready_v1';
const auxiliaryDocumentActionMethod = 'alula_auxiliary_document_action_v1';
const auxiliaryViewReleasedMethod = 'alula_auxiliary_view_released_v1';

typedef AuxiliaryGroupTarget = ({WindowController window, String groupId});

Future<AuxiliaryGroupTarget?> chooseAuxiliaryEditorGroup(
  BuildContext context, {
  required ({String? windowId, String groupId}) excludedGroup,
  bool auxiliaryOnly = false,
}) async {
  final List<WindowController> windows;
  try {
    windows =
        await WindowController.getAll().timeout(const Duration(seconds: 1));
  } on Object {
    return null;
  }
  final targets = <({AuxiliaryGroupTarget target, String label})>[];
  var auxiliaryOrdinal = 0;
  for (final window in windows) {
    final isMain = window.arguments.isEmpty;
    if (isMain && auxiliaryOnly) continue;
    final label = isMain ? '主窗口' : '辅助窗口 ${++auxiliaryOrdinal}';
    try {
      final response = await window
          .invokeMethod<List<Object?>>(auxiliaryEditorGroupsMethod)
          .timeout(const Duration(milliseconds: 600));
      for (final item in response ?? const []) {
        if (item is! Map || item['id'] is! String || item['label'] is! String) {
          continue;
        }
        final groupId = item['id'] as String;
        if (window.windowId == excludedGroup.windowId &&
            groupId == excludedGroup.groupId) {
          continue;
        }
        targets.add((
          target: (window: window, groupId: groupId),
          label: '$label · ${item['label']}',
        ));
      }
    } on Object {
      // A window can close while its groups are being enumerated.
    }
  }
  if (!context.mounted) return null;
  return showDialog<AuxiliaryGroupTarget>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('选择目标编辑器组'),
      children: [
        if (targets.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('没有可用的目标组')),
        for (final entry in targets)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(entry.target),
            child: Text(entry.label),
          ),
      ],
    ),
  );
}
