import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;

import '../test/parity_thm_04_workbench_color_customizations_test.dart';

final _activityByTheme = <String, int>{};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  colorCustomizationTests(capture: _capture);
}

Future<int> _capture(
  WidgetTester tester,
  GlobalKey key,
  String stage,
  int expectedTitle,
) async {
  const destination = String.fromEnvironment('ALULA_THM04_CAPTURE_DIR');
  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1);
  try {
    final raw = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final titleFinder = find.byKey(const ValueKey('workbench-title-surface'));
    final title = tester.getRect(titleFinder);
    final activity = tester.getRect(
      find.byKey(const ValueKey('workbench-activity-surface')),
    );
    final theme = WorkbenchColors.of(tester.element(titleFinder)).id;
    final points = {
      'title': Offset(title.left + 4, title.top + 10),
      'activity': Offset(activity.left + 9, activity.bottom - 150),
    };
    final samples = <String, ({int x, int y, int argb})>{};
    for (final MapEntry(:key, :value) in points.entries) {
      final x = value.dx.floor();
      final y = value.dy.floor();
      final offset = 4 * (y * image.width + x);
      final red = raw.getUint8(offset);
      final green = raw.getUint8(offset + 1);
      final blue = raw.getUint8(offset + 2);
      final alpha = raw.getUint8(offset + 3);
      samples[key] = (
        x: x,
        y: y,
        argb: (alpha << 24) | (red << 16) | (green << 8) | blue,
      );
    }
    final capturedTitle = samples['title']!.argb;
    final activityArgb = samples['activity']!.argb;
    expect(
        activityArgb, _activityByTheme.putIfAbsent(theme, () => activityArgb));
    if (expectedTitle >> 24 == 0xff) expect(capturedTitle, expectedTitle);
    if (destination.isNotEmpty) {
      final directory = Directory(destination)..createSync(recursive: true);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File(p.join(directory.path, '$stage.png')).writeAsBytesSync(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
      File(p.join(directory.path, '$stage.json')).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'stage': stage,
          'theme': theme,
          'width': image.width,
          'height': image.height,
          'configuredTitleArgb': expectedTitle,
          'samples': {
            for (final MapEntry(:key, :value) in samples.entries)
              key: {'x': value.x, 'y': value.y, 'argb': value.argb},
          },
        }),
      );
    }
    return capturedTitle;
  } finally {
    image.dispose();
  }
}
