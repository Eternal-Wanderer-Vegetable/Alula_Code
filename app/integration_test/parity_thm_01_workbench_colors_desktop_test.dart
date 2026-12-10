import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;

import '../test/parity_thm_01_workbench_colors_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerWorkbenchThemeTests(capture: _capture);
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String theme,
) async {
  const destination = String.fromEnvironment('ALULA_THM01_CAPTURE_DIR');
  if (destination.isEmpty) return;

  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1);
  try {
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final raw = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final expected = switch (theme) {
      'Dark 2026' => (0xff191a1b, 0xff202122, 0xff297aa0),
      'Light 2026' => (0xfffafafd, 0xfffafafd, 0xff0069cc),
      'Default High Contrast' => (0xff000000, 0xff0c141f, 0xfff38518),
      _ => throw ArgumentError.value(theme),
    };

    Rect rect(String id) => tester.getRect(find.byKey(ValueKey(id)));
    final title = rect('workbench-title-surface');
    final activity = rect('workbench-activity-surface');
    final sidebar = rect('primary-sidebar-surface');
    final panel = rect('workbench-panel-surface');
    final status = rect('workbench-status-surface');
    final picker = rect('quick-input');
    final row = rect('qi-sample.txt');
    final positions = {
      'title': Offset(title.left + 4, title.top + 10),
      'activity': Offset(activity.left + 9, activity.bottom - 150),
      'sidebar': Offset(sidebar.left + 135, sidebar.top + 225),
      'panel': Offset(panel.right - 66, panel.bottom - 26),
      'status': Offset(status.left + 600, status.bottom - 4),
      'picker': Offset(picker.left + 3, picker.center.dy),
      'selected': Offset(row.right - 25, row.center.dy),
      'selectionOutline': Offset(row.right - 25, row.top + 0.5),
    };
    final samples = <String, Object>{};
    for (final entry in positions.entries) {
      final x = entry.value.dx.floor();
      final y = entry.value.dy.floor();
      final index = 4 * (y * image.width + x);
      final red = raw.getUint8(index);
      final green = raw.getUint8(index + 1);
      final blue = raw.getUint8(index + 2);
      samples[entry.key] = {
        'x': x,
        'y': y,
        'rgb': [red, green, blue],
      };
    }
    final directory = Directory(destination)..createSync(recursive: true);
    final basename = theme.toLowerCase().replaceAll(' ', '-');
    File(p.join(directory.path, '$basename.png')).writeAsBytesSync(
      png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
    );
    File(p.join(directory.path, '$basename.json')).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'theme': theme,
        'width': image.width,
        'height': image.height,
        'devicePixelRatio': 1,
        'referenceArgb': [expected.$1, expected.$2, expected.$3],
        'samples': samples,
      }),
    );
  } finally {
    image.dispose();
  }
}
