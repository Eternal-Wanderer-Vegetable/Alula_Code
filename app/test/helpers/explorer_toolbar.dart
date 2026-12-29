import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'material_tooltip.dart';

/// The folder toolbar appears on hover and can share labels with other panes.
Future<void> tapExplorerToolbarAction(WidgetTester tester, String tooltip) async {
  final header = find.byKey(const ValueKey('explorer-folder-heading'));
  final action = find.descendant(
    of: header,
    matching: find.byMaterialTooltip(tooltip),
  );
  const outside = Offset(-1, -1);
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  // Prior context clicks may already have registered this mouse device.
  try {
    await mouse.moveTo(tester.getCenter(header));
    await tester.pump();
    expect(action.hitTestable(), findsOneWidget, reason: tooltip);
    final point = tester.getCenter(action);
    await mouse.moveTo(point);
    await tester.pump();
    await mouse.down(point);
    await mouse.up();
  } finally {
    await mouse.moveTo(outside);
    await mouse.removePointer();
    await tester.pump();
  }
}
