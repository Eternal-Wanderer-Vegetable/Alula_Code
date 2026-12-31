part of 'parity_ter_04_panel_test.dart';

void _dragTests() {
  if (!Platform.isWindows) return;
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder row(PanelTerminal item) => key('terminal-tab-${item.id}');
  Finder pane(PanelTerminal item) => key('terminal-drop-pane-${item.id}');
  final hint = key('terminal-drop-hint');
  final feedback = key('terminal-drag-feedback');

  Future<PanelTerminal> open(_Host host, {bool split = false}) async {
    await host
        .invoke(split ? 'workbench.action.terminal.split' : newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    return item;
  }

  Future<TestGesture> start(WidgetTester tester, PanelTerminal source) async {
    final drag = await tester.startGesture(tester.getCenter(row(source)),
        kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(-28, 0));
    await tester.pump();
    expect(feedback, findsOneWidget);
    return drag;
  }

  Future<void> hover(
      WidgetTester tester, TestGesture drag, Offset point) async {
    await drag.moveTo(point);
    await tester.pump();
    expect(hint, findsOneWidget);
  }

  Future<void> finish(WidgetTester tester, TestGesture drag,
      {bool cancel = false}) async {
    if (cancel) {
      await drag.cancel();
    } else {
      await drag.up();
    }
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(feedback, findsNothing);
  }

  Future<void> drop(WidgetTester tester, PanelTerminal source, Finder target,
      {Alignment at = Alignment.center}) async {
    final drag = await start(tester, source);
    await hover(tester, drag, at.withinRect(tester.getRect(target)));
    await finish(tester, drag);
  }

  testWidgets(
      'parity-ter-05-drag-row and tail moves preserve group order, PIDs and scrollback',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    Future<int> scroll(PanelTerminal item, int lines) async {
      await host.invoke('workbench.action.terminal.setDimensions',
          arguments: {'cols': 48, 'rows': 8});
      final screen = item.controller.screen;
      await tester.runAsync(() => until(
          () => screen.cols == 48 && screen.height == 8,
          () => 'fixed grid for ${item.id}'));
      item.controller.send('huge\r');
      // ConPTY may deliver the last line feed separately from the text.
      await tester.runAsync(() => until(
          () =>
              screen.viewport == screen.base &&
              screen.rows[screen.height - 2].text
                  .trimRight()
                  .endsWith('HUGE') &&
              screen.rows.last.text.trimRight().isEmpty,
          () =>
              'completed HUGE line for ${item.id} at ${screen.viewport}/${screen.base}'));
      final offset = screen.base - lines;
      expect(offset, greaterThan(0));
      item.controller.scroll(-lines);
      await tester.runAsync(() => until(
          () => screen.viewport == offset,
          () =>
              'scroll ${item.id} to $offset, got ${screen.viewport}/${screen.base}'));
      return offset;
    }

    final a = await open(host);
    final first = await scroll(a, 4);
    final b = await open(host, split: true);
    final second = await scroll(b, 9);
    final model = host.model;
    await drop(tester, a, row(b));
    expect(model.activePanes, [b, a]);
    expect(model.active, same(a));
    expect(model.selectedTabs, [a]);
    await drop(tester, a, row(b));
    expect(model.activePanes, [a, b]);
    await drop(tester, a, row(b));
    expect(model.activePanes, [b, a]);
    final c = await open(host);
    final pids = [b.pid, a.pid, c.pid];
    await drop(tester, a, row(c));
    expect(model.items, [c, b, a]);
    expect(model.groupCount, 2);
    expect(model.activePanes, [b, a]);
    expect(model.active, same(a));
    expect(model.selectedTabs, [a]);
    await drop(tester, c, key('terminal-drop-tail'));
    expect(model.items.map((item) => item.pid), pids);
    expect(model.active, same(c));
    expect(model.activePanes, [c]);
    await host.invoke(previousTerminalCommand);
    expect(model.activePanes, [b, a]);
    expect(a.controller.screen.viewport, first);
    expect(b.controller.screen.viewport, second);
    for (final item in [a, b]) {
      item.controller.send('live${item.id}\r');
      await host.see(item, 'ONE=live${item.id}');
    }
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-drag-hover reveals a hidden group and extraction keeps ordered selection',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await open(host);
    final b = await open(host, split: true);
    final c = await open(host, split: true);
    final target = await open(host);
    final model = host.model;
    await tester.tap(row(c), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row(a), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(model.selectedTabs, [a, c]);
    final drag = await start(tester, c);
    await hover(tester, drag, tester.getCenter(row(target)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(pane(target), findsNothing);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(pane(target), findsOneWidget);
    final box = tester.getRect(pane(target));
    await hover(tester, drag, const Alignment(-.5, 0).withinRect(box));
    await finish(tester, drag);
    expect(model.items, [b, a, c, target]);
    expect(model.activePanes, [a, c, target]);
    expect(model.active, same(a));
    expect(model.selectedTabs, [a, c]);
    await drop(tester, c, key('terminal-drop-out'));
    expect(model.items, [b, target, a, c]);
    expect(model.groupCount, 3);
    expect(model.activePanes, [a, c]);
    expect(model.active, same(a));
    expect(model.selectedTabs, [a, c]);
    // B and the A/C group straddle the target. Move each group exactly once.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row(b), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(model.selectedTabs, [b, a, c]);
    await drop(tester, c, row(target));
    expect(model.items, [target, b, a, c]);
    expect(model.active, same(b));
    expect(model.selectedTabs, [b]);
    expect(model.groupCount, 3);
    expect(b.focus.hasFocus, isTrue);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-drag-platform fixed grid keeps horizontal offset on a move out of its split',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await open(host);
    final b = await open(host, split: true);
    await host.invoke(fixedTerminalDimensionsCommand,
        arguments: {'cols': 260, 'rows': 9});
    final scroll = key('terminal-horizontal-${b.id}');
    ScrollController controller() =>
        tester.widget<SingleChildScrollView>(scroll).controller!;
    controller().jumpTo(150);
    await tester.pumpAndSettle();
    expect(controller().offset, 150);
    await drop(tester, b, key('terminal-drop-out'));
    expect(host.model.items, [a, b]);
    expect(host.model.groupCount, 2);
    expect(host.model.active, same(b));
    expect(controller().offset, 150);
    await drop(tester, b, row(a));
    expect(host.model.items, [b, a]);
    expect(controller().offset, 150);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-drag-right half and side panel top and bottom move only one pane',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await open(host);
    final b = await open(host, split: true);
    final c = await open(host, split: true);
    final model = host.model;
    await drop(tester, a, pane(c), at: const Alignment(.5, 0));
    expect(model.activePanes, [b, c, a]);
    await host.invoke('workbench.action.positionPanelRight');
    await drop(tester, a, pane(b), at: const Alignment(0, -.5));
    expect(model.activePanes, [a, b, c]);
    await drop(tester, a, pane(c), at: const Alignment(0, .5));
    expect(model.activePanes, [b, c, a]);
    expect(model.groupCount, 1);
    expect(model.active, same(a));
    expect(model.selectedTabs, [a]);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-drag-escape, pointer cancel and invalid release leave no pending drop',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await open(host);
    final b = await open(host);
    final model = host.model;
    final preview = await start(tester, b);
    await hover(tester, preview, tester.getCenter(row(a)));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pump();
    expect(pane(a), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await finish(tester, preview);
    expect(pane(b), findsOneWidget);
    expect(model.active, same(b));
    expect(b.focus.hasFocus, isTrue);
    for (final reason in ['escape', 'cancel', 'outside']) {
      final drag = await start(tester, a);
      await hover(tester, drag, tester.getCenter(row(b)));
      if (reason == 'escape') {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(hint, findsNothing);
      } else if (reason == 'outside') {
        await drag.moveTo(const Offset(5, 5));
        await tester.pump();
        expect(hint, findsNothing);
      }
      await finish(tester, drag, cancel: reason == 'cancel');
      await tester.pump(const Duration(milliseconds: 650));
      expect(model.items, [a, b], reason: reason);
      expect(model.groupCount, 2);
      expect(hint, findsNothing);
    }
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-drag-boundary actual mouse up is outside the last hovered row',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await open(host);
    final b = await open(host);
    final pointer = TestPointer(851, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.down(tester.getCenter(row(a))));
    await tester.sendEventToBinding(pointer.move(tester.getCenter(row(b))));
    await tester.pump();
    expect(hint, findsOneWidget);
    await tester.sendEventToBinding(
        pointer.up().copyWith(position: const Offset(5, 5)));
    await tester.pumpAndSettle();
    expect(host.model.items, [a, b]);
    expect(host.model.active, same(b));
    expect(hint, findsNothing);
    expect(feedback, findsNothing);
    await host.invoke(killAllTerminalsCommand);
  });

  testWidgets(
      'parity-ter-05-drag-exit of the target or source invalidates the gesture and releases the PID',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    final a = await open(host);
    final b = await open(host);
    final c = await open(host);
    final model = host.model;
    for (final target in [b, c]) {
      final drag = await start(tester, a);
      await hover(tester, drag, tester.getCenter(row(target)));
      final exiting = target == b ? b : a;
      expect(exiting.controller.send('ok\r'), isTrue);
      await tester.runAsync(
          () => exiting.controller.done.timeout(const Duration(seconds: 10)));
      await tester.pumpAndSettle();
      expect(hint, findsNothing);
      await finish(tester, drag);
      expect(model.items, [if (target == b) a, c]);
      expect(await tester.runAsync(() => alive(exiting.pid)), isFalse);
    }
    expect(model.active, same(c));
    c.controller.send('kept\r');
    await host.see(c, 'ONE=kept');
    await host.invoke(closeTerminalCommand);
    expect(await tester.runAsync(() => alive(c.pid)), isFalse);
  });
}
