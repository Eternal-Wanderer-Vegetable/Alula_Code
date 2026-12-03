import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart' as alula;
import 'package:flutter/widgets.dart';

// Build this as a temporary alternate Linux target from app/tool. The normal
// application still owns startup, workspace and window configuration.
Future<void> main(List<String> args) async {
  await alula.main(args);
  final output = Platform.environment['ALULA_VISUAL_GEOMETRY_DIRECTORY'];
  if (output == null) return;

  final binding = WidgetsBinding.instance;
  final request = File('$output/request');
  Timer.periodic(const Duration(milliseconds: 125), (_) {
    if (!request.existsSync()) return;
    final state = request.readAsStringSync();
    final result = File('$output/$state.renderbox.json');
    if (result.existsSync()) return;

    final boxes = <String, List<double>>{};
    final labels = <String>{};
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Text && widget.data != null) labels.add(widget.data!);
      for (final entry in const {
        'tabs': ValueKey('editor-tab-strip-editor'),
        'sidebar': ValueKey('wb-region-sidebar'),
      }.entries) {
        if (widget.key != entry.value) continue;
        final box = element.findRenderObject();
        if (box is RenderBox && box.attached && box.hasSize) {
          final topLeft = box.localToGlobal(Offset.zero);
          final bottomRight = box.localToGlobal(
            box.size.bottomRight(Offset.zero),
          );
          boxes[entry.key] = [
            topLeft.dx,
            topLeft.dy,
            bottomRight.dx,
            bottomRight.dy,
          ];
        }
      }
      element.visitChildren(visit);
    }

    final root = binding.rootElement;
    if (root == null) return;
    visit(root);
    final tabs = boxes['tabs'];
    final sidebar = boxes['sidebar'];
    if (tabs == null || sidebar == null || !labels.contains('sample.txt'))
      return;
    final view = binding.platformDispatcher.views.single;
    final viewport = view.physicalSize / view.devicePixelRatio;
    final expectedSize = state == 'narrow'
        ? const Size(680, 600)
        : const Size(1200, 760);
    final sidebarRight = sidebar.first > tabs.first;
    if (viewport != expectedSize || sidebarRight != (state == 'layout')) return;
    final temporary = File('${result.path}.tmp');
    temporary.writeAsStringSync(
      '${jsonEncode({
        'physicalClientSize': [view.physicalSize.width, view.physicalSize.height],
        'devicePixelRatio': view.devicePixelRatio,
        'sidebarRight': sidebarRight,
        'boxes': boxes,
      })}\n',
    );
    temporary.renameSync(result.path);
  });
}
