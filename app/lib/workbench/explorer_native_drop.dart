import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import 'auxiliary_window_transfer.dart';
import 'native_resource_drop.dart';

class ExplorerNativeDropTarget extends StatefulWidget {
  const ExplorerNativeDropTarget({
    super.key,
    required this.canAccept,
    required this.onDrop,
    required this.child,
  });

  final bool Function() canAccept;
  final void Function(List<Uri>) onDrop;
  final Widget child;

  @override
  State<ExplorerNativeDropTarget> createState() =>
      _ExplorerNativeDropTargetState();
}

class _ExplorerNativeDropTargetState extends State<ExplorerNativeDropTarget> {
  static final _handled = Expando<bool>();
  bool _hover = false;

  bool _isResource(DropItem item) =>
      item.canProvide(Formats.fileUri) &&
      (item.localData == null ||
          AuxiliaryTabDragTicket.tryParse(item.localData) != null);

  bool _canDrop(DropSession session) =>
      widget.canAccept() &&
      _handled[session] != true &&
      session.allowedOperations.contains(DropOperation.copy) &&
      session.items.any(_isResource);

  void _showHover(bool value) {
    if (mounted && _hover != value) setState(() => _hover = value);
  }

  Future<void> _performDrop(PerformDropEvent event) async {
    _showHover(false);
    final session = event.session;
    if (event.acceptedOperation != DropOperation.copy || !_canDrop(session)) {
      return;
    }
    _handled[session] = true;
    final canAccept = widget.canAccept;
    final onDrop = widget.onDrop;
    final reads = session.items.where(_isResource).map(readNativeResourceUri);
    final uris = (await Future.wait(reads)).whereType<Uri>().toList();
    if (mounted && canAccept() && uris.isNotEmpty) onDrop(uris);
  }

  @override
  Widget build(BuildContext context) => DropRegion(
        formats: const [Formats.fileUri],
        hitTestBehavior: HitTestBehavior.opaque,
        onDropOver: (event) {
          final accept = _canDrop(event.session);
          _showHover(accept);
          return accept ? DropOperation.copy : DropOperation.none;
        },
        onDropLeave: (_) => _showHover(false),
        onDropEnded: (_) => _showHover(false),
        onPerformDrop: _performDrop,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: _hover
                ? Border.all(color: Theme.of(context).colorScheme.primary)
                : null,
          ),
          child: widget.child,
        ),
      );
}
