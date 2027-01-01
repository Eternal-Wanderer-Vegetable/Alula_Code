part of 'parity_ter_04_panel_test.dart';

void _contentTests() {
  if (!Platform.isWindows) return;

  Future<void> pumpUntil(
      WidgetTester tester, bool Function() condition, String reason) async {
    for (var i = 0; i < 400 && !condition(); i++) {
      await tester.pump(const Duration(milliseconds: 25));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    expect(condition(), isTrue, reason: reason);
    await tester.pumpAndSettle();
  }

  Future<void> sendWide(_Host host, PanelTerminal session,
      {bool huge = false}) async {
    final value = huge ? 'huge' : 'wide';
    expect(session.controller.send('$value\r'), isTrue);
    await pumpUntil(
        host.tester,
        () => session.controller.screen.visibleText
            .replaceAll('\n', '')
            .contains(value.toUpperCase()),
        value);
  }

  testWidgets(
      'parity-ter-05-dimensions-normal Alt+Z toggles an independent horizontal scroll area',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      // Keep the 314-column line below the physical 4096 px scroll cap.
      'terminal.integrated.fontSize': 10,
      'terminal.integrated.tabs.description': r'${fixedDimensions}'
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    final original = item.controller.screen.cols;
    await host.invoke(terminalContentWidthCommand);
    expect(item.fixedCols, isNull);
    await sendWide(host, item);
    Future<void> chord() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    await chord();
    final scroll = find.byKey(ValueKey('terminal-horizontal-${item.id}'));
    await pumpUntil(tester, () => item.controller.screen.cols == 314, 'width');
    expect(item.fixedCols, 314);
    expect(host.commands.context['terminalHasFixedWidth'], true);
    expect(item.identity.description, '↔314');
    expect(scroll, findsOneWidget);
    final controller = tester.widget<SingleChildScrollView>(scroll).controller!;
    expect(controller.position.maxScrollExtent, greaterThan(1000));
    final point = tester.getTopLeft(scroll) + const Offset(15, 15);
    await tester.sendEventToBinding(
        PointerScrollEvent(position: point, scrollDelta: const Offset(160, 0)));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    expect(item.controller.send('size\r'), true);
    await host.see(item, 'SIZE=314x');
    await chord();
    await pumpUntil(tester, () => item.controller.screen.cols == original,
        'automatic width');
    expect(scroll, findsNothing);
    expect(item.fixedCols, isNull);
    expect(item.identity.description, isEmpty);
    expect(host.commands.context['terminalHasFixedWidth'], false);
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-05-dimensions-boundary tab menu caps cross-page wraps and respects overlay setting',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'terminal.integrated.resizeDimensionsOverlay.enabled': false,
      'terminal.integrated.tabs.hideCondition': 'never',
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    await tester.pump(const Duration(milliseconds: 1100));
    final cell = tester
        .widget<TerminalViewport>(find.byType(TerminalViewport).first)
        .metrics;
    final limit = (4096 / cell.width).floor().clamp(1, 512);
    await sendWide(host, item, huge: true);
    expect(item.controller.screen.base, greaterThan(0));
    Future<void> menu() async {
      await tester.tap(find.byKey(ValueKey('terminal-tab-${item.id}')),
          kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('设置固定尺寸'), findsOneWidget);
    }

    await menu();
    await tester.tap(find.text('按内容调整宽度'));
    await pumpUntil(tester, () => item.controller.screen.cols == limit,
        '4096 / measured width');
    expect(item.fixedCols, limit);
    expect(item.fixedRows, isNull);
    expect(
        find.byKey(ValueKey('terminal-dimensions-${item.id}')), findsNothing);
    await host.invoke(relaunchTerminalCommand);
    final fresh = host.model.active!;
    expect(fresh.id, item.id);
    expect(fresh.pid, isNot(item.pid));
    expect(fresh.fixedCols, limit);
    await host.see(fresh, 'START-ONE');
    await menu();
    await tester.tap(find.text('恢复自动尺寸'));
    await pumpUntil(
        tester, () => fresh.controller.screen.cols < limit, 'reset');
    expect(fresh.fixedCols, isNull);
    await host.invoke(closeTerminalCommand);
  });
}
