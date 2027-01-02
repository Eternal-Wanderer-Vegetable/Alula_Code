part of 'parity_ter_04_panel_test.dart';

void _terminalFontTests() {
  if (!Platform.isWindows) return;
  const zoom = 'workbench.action.terminal.fontZoom';
  testWidgets('parity-ter-09-font live zoom, wheel and reset keep a single PTY',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'terminal.integrated.fontFamily': '"Example Mono", monospace',
      'terminal.integrated.fontSize': 16,
      'terminal.integrated.letterSpacing': 2,
      'terminal.integrated.lineHeight': 1.25,
      'terminal.integrated.fontWeight': '500',
      'terminal.integrated.fontWeightBold': 800,
      'terminal.integrated.mouseWheelZoom': true,
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    final pane = find.byWidgetPredicate(
        (w) => w is TerminalViewport && w.controller == item.controller);
    TerminalViewport view() => tester.widget<TerminalViewport>(pane);
    Future<void> verify(int expected) async {
      final metrics = view().metrics;
      expect(metrics.font!.size, expected);
      expect(metrics.font!.normal.value, 500);
      expect(metrics.font!.bold.value, 800);
      expect(metrics.fontFamily, 'Example Mono');
      expect(metrics.font!.spacing, 2);
      final grid = metrics.fit(_terminalGridRect(tester, pane).size);
      final screen = item.controller.screen;
      await tester.runAsync(() => until(
          () => screen.cols == grid.cols && screen.height == grid.rows,
          () => 'expected $grid, got ${screen.cols}x${screen.height}'));
      expect(item.controller.send('size\r'), isTrue);
      await host.see(item, 'SIZE=${grid.cols}x${grid.rows}');
      expect(host.model.allSessions.single, same(item));
      final saved =
          File(p.join(host.dir.path, 'settings.json')).readAsStringSync();
      expect(jsonDecode(saved)['terminal.integrated.fontSize'], expected);
    }

    await verify(16);
    final before = view().metrics.width;
    await host.invoke('${zoom}In');
    await verify(17);
    expect(view().metrics.width, greaterThan(before));
    await host.invoke('${zoom}Out');
    await verify(16);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(PointerScrollEvent(
        position: tester.getCenter(pane), scrollDelta: const Offset(0, 120)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await verify(15);
    await host.invoke('${zoom}Reset');
    await verify(14);
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-09-font floating view receives settings before and after zoom',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    await f.move();
    final pid = f.item.pid;
    int size() => jsonDecode(f.lastFrame!['font'] as String)['size'] as int;
    expect(size(), 14);
    expect(await f.request('zoom', {'delta': 1}), isFalse);
    await f.host.invoke('${zoom}In');
    await f.wait(() => size() == 15, 'updated remote font');
    expect(f.lastFrame!['pid'], pid);
    expect(await f.settle(f.request('restore')), isTrue);
    final pane = tester.widget<TerminalViewport>(find.byWidgetPredicate(
        (w) => w is TerminalViewport && w.controller == f.item.controller));
    expect(pane.metrics.font!.size, 15);
    await f.host.invoke('workbench.action.terminal.killEditor');
  });
}
