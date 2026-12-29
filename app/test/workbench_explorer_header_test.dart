import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/product_icons.dart';
import 'package:alula_app/workbench/secondary_sidebar_layout.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final sidebar in ['sidebar', secondarySidebarRegion]) {
    testWidgets('Explorer heading and folder action fit in $sidebar',
        (tester) async {
      final temp =
          Directory.systemTemp.createTempSync('alula-explorer-header-');
      addTearDown(() => temp.deleteSync(recursive: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 760);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final layout = WorkbenchLayout();
      if (sidebar == secondarySidebarRegion) {
        expect(layout.moveSidebarView('explorer', secondarySidebarViewLocation),
            isTrue);
        layout.setRegionCollapsed(secondarySidebarRegion, false);
      }
      final layoutStore = LayoutStore(path: '${temp.path}/layout.json');
      layoutStore.save(layout.root);
      layout.dispose();

      await tester.pumpWidget(AlulaApp(
        layoutStore: layoutStore,
        sessionStore: SessionStore(path: '${temp.path}/session.json'),
        keybindingsStore: KeybindingsStore(path: '${temp.path}/keys.json'),
      ));
      await tester.pumpAndSettle();

      final region = find.byKey(ValueKey('wb-region-$sidebar'));
      final header = find.descendant(
        of: region,
        matching: find.byKey(const ValueKey('explorer-header')),
      );
      final title = find.descendant(of: header, matching: find.text('资源管理器'));
      final button =
          find.descendant(of: header, matching: find.byType(IconButton));
      final icon =
          find.descendant(of: button, matching: find.byIcon(ProductIcons.resolve('toolbar-more')));
      final wide = tester.getRect(header);
      tester.view.physicalSize = const Size(680, 600);
      await tester.pumpAndSettle();

      final narrow = tester.getRect(header);
      expect(narrow.height, wide.height);
      expect(narrow.height, 32);
      expect(narrow.left - tester.getRect(region).left, 13);
      expect(narrow.width, lessThanOrEqualTo(wide.width));
      expect(tester.widget<Text>(title).maxLines, 1);
      expect(tester.getRect(title).right,
          lessThanOrEqualTo(tester.getRect(button).left));
      expect(tester.getRect(button).right, lessThanOrEqualTo(narrow.right));
      expect(tester.takeException(), isNull);

      final actionFocus = Focus.of(tester.element(icon));
      actionFocus.requestFocus();
      await tester.pump();
      expect(actionFocus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final action = find.widgetWithText(PopupMenuItem<String>, '打开文件夹');
      expect(action, findsOneWidget);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AlertDialog, '打开文件夹'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(actionFocus.hasPrimaryFocus, isTrue);

      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(1200, 760);
      dispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      final scaled = tester.getRect(header);
      final scaledTitle = tester.getRect(title);
      expect(scaled.height, greaterThan(narrow.height));
      expect(scaledTitle.top, greaterThanOrEqualTo(scaled.top));
      expect(scaledTitle.bottom, lessThanOrEqualTo(scaled.bottom));
      expect(tester.getSize(button).height, 32);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
