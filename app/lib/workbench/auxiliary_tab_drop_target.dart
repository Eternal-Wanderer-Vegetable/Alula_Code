import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import 'auxiliary_window_transfer.dart';
import 'editor_drop_overlay.dart';

/// Presents a native drop target for auxiliary tabs and, where enabled, files.
class AuxiliaryTabDropTarget extends StatefulWidget {
  const AuxiliaryTabDropTarget({
    super.key,
    required this.keyPrefix,
    required this.mode,
    required this.canAccept,
    required this.onDrop,
    required this.child,
    this.bodyOverlayAt,
    this.acceptsResources,
    this.onResourceDrop,
  });

  final String keyPrefix;
  final EditorDropOverlayMode mode;
  final EditorDropOverlayMode Function(Offset, bool disableSplit)?
      bodyOverlayAt;
  final bool Function(AuxiliaryTabDragTicket) canAccept;
  final Future<void> Function(
    AuxiliaryTabDragTicket,
    bool insertAfter,
    Offset position,
    bool disableSplit,
    bool copy,
  ) onDrop;
  final bool Function()? acceptsResources;
  final void Function(List<Uri>, EditorDropOverlayMode)? onResourceDrop;
  final Widget child;

  @override
  State<AuxiliaryTabDropTarget> createState() => _AuxiliaryTabDropTargetState();
}

class _AuxiliaryTabDropTargetState extends State<AuxiliaryTabDropTarget> {
  static const _inputChannel = MethodChannel('alula/drag_input');
  static final _handledResourceDrops = Expando<bool>();

  EditorDropOverlayMode? _hoverMode;
  int _hoverRevision = 0;

  DropOperation _dropOperation(DropSession session) {
    final keyboard = HardwareKeyboard.instance;
    final copy = defaultTargetPlatform == TargetPlatform.macOS
        ? keyboard.isAltPressed
        : keyboard.isControlPressed;
    final operation = copy ? DropOperation.copy : DropOperation.move;
    return session.allowedOperations.contains(operation)
        ? operation
        : DropOperation.none;
  }

  AuxiliaryTabDragTicket? _acceptedTicket(DropSession session) {
    if (session.items.length != 1) return null;
    final ticket =
        AuxiliaryTabDragTicket.tryParse(session.items.single.localData);
    return ticket != null && widget.canAccept(ticket) ? ticket : null;
  }

  bool _acceptsResources(DropSession session) =>
      widget.onResourceDrop != null &&
      widget.acceptsResources?.call() == true &&
      _handledResourceDrops[session] != true &&
      session.allowedOperations.contains(DropOperation.copy) &&
      session.items.isNotEmpty &&
      session.items.every(
        (item) => item.localData == null && item.canProvide(Formats.fileUri),
      );

  Future<Uri?> _readResource(DropItem item) async {
    final reader = item.dataReader;
    if (reader == null || !reader.canProvide(Formats.fileUri)) return null;
    final result = Completer<Uri?>();
    final progress = reader.getValue<Uri>(
      Formats.fileUri,
      result.complete,
      onError: (_) => result.complete(null),
    );
    if (progress == null) return null;
    return result.future.timeout(const Duration(seconds: 10), onTimeout: () {
      progress.cancel();
      return null;
    });
  }

  Future<void> _performResourceDrop(PerformDropEvent event) async {
    final session = event.session;
    _handledResourceDrops[session] = true;
    final onDrop = widget.onResourceDrop!;
    final bodyOverlayAt = widget.bodyOverlayAt;
    final reads = Future.wait(session.items.map(_readResource));
    final disableSplit = bodyOverlayAt != null && await _splitTogglePressed();
    if (!mounted || widget.acceptsResources?.call() != true) return;
    final mode =
        bodyOverlayAt?.call(event.position.global, disableSplit) ?? widget.mode;
    final resources = (await reads).whereType<Uri>().toList();
    if (mounted && resources.isNotEmpty) onDrop(resources, mode);
  }

  void _setHoverMode(EditorDropOverlayMode? mode) {
    if (mounted && _hoverMode != mode) setState(() => _hoverMode = mode);
  }

  void _clearHover() {
    _hoverRevision++;
    _setHoverMode(null);
  }

  Future<bool> _splitTogglePressed() async {
    try {
      final pressed = await _inputChannel
          .invokeMethod<bool>('splitTogglePressed')
          .timeout(const Duration(milliseconds: 150), onTimeout: () => null);
      if (pressed != null) return pressed;
    } on MissingPluginException {
      // The native runner is absent in widget tests and embedded workbenches.
    } on PlatformException {
      // Fall back to the available Flutter keyboard state.
    }
    final keyboard = HardwareKeyboard.instance;
    return defaultTargetPlatform == TargetPlatform.macOS
        ? keyboard.isShiftPressed
        : keyboard.isAltPressed;
  }

  @override
  Widget build(BuildContext context) {
    final hoverMode = _hoverMode;
    return DropRegion(
      formats:
          widget.onResourceDrop == null ? const [] : const [Formats.fileUri],
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) async {
        final session = event.session;
        final operation = _acceptsResources(session)
            ? DropOperation.copy
            : _acceptedTicket(session) == null
                ? DropOperation.none
                : _dropOperation(session);
        if (operation == DropOperation.none) {
          _clearHover();
          return DropOperation.none;
        }
        final bodyOverlayAt = widget.bodyOverlayAt;
        final revision = ++_hoverRevision;
        final disableSplit =
            bodyOverlayAt != null && await _splitTogglePressed();
        if (!mounted || revision != _hoverRevision) return DropOperation.none;
        _setHoverMode(
            bodyOverlayAt?.call(event.position.global, disableSplit) ??
                widget.mode);
        return operation;
      },
      onDropLeave: (_) => _clearHover(),
      onDropEnded: (_) => _clearHover(),
      onPerformDrop: (event) async {
        _clearHover();
        if (event.acceptedOperation == DropOperation.copy &&
            _acceptsResources(event.session)) {
          await _performResourceDrop(event);
          return;
        }
        final ticket = _acceptedTicket(event.session);
        final operation = event.acceptedOperation;
        if (ticket == null ||
            (operation != DropOperation.move &&
                operation != DropOperation.copy)) {
          return;
        }
        final insertAfter = widget.mode == EditorDropOverlayMode.tab &&
            event.position.local.dx > (context.size?.width ?? 0) / 2;
        final disableSplit =
            widget.bodyOverlayAt != null && await _splitTogglePressed();
        if (!mounted || !widget.canAccept(ticket)) return;
        await widget.onDrop(
          ticket,
          insertAfter,
          event.position.global,
          disableSplit,
          operation == DropOperation.copy,
        );
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (hoverMode != null)
            Positioned.fill(
              child: IgnorePointer(
                child: EditorDropOverlay(
                  keyPrefix: widget.keyPrefix,
                  mode: hoverMode,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
