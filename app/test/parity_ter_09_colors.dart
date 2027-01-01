part of 'parity_ter_04_panel_test.dart';

void _terminalColorTests() {
  if (!Platform.isWindows) return;
  const appearance = {
    'workbench.colorCustomizations': {
      'terminal.background': '#163147',
      'terminal.foreground': '#DDEEFF',
      'terminal.ansiRed': '#C41134',
      'terminalCursor.foreground': '#FF9900',
    },
    'terminal.integrated.cursorStyle': 'line',
    'terminal.integrated.cursorWidth': 3,
    'terminal.integrated.minimumContrastRatio': 7,
    'terminal.integrated.drawBoldTextInBrightColors': false,
  };
  Future<void> change(_Host host, bool apply) async {
    final file = File(p.join(host.dir.path, 'settings.json'));
    final settings = jsonDecode(file.readAsStringSync()) as Map;
    for (final key in appearance.keys) {
      settings.remove(key);
    }
    if (apply) settings.addAll(appearance);
    file.writeAsStringSync(jsonEncode(settings));
    await host.invoke('workbench.files.action.refreshFilesExplorer');
  }

  testWidgets(
      'parity-ter-09-colors live ConPTY keeps its page and resets cursor and palette',
      (tester) async {
    final host = _Host(tester);
    await host.mount(
        project: true,
        settings: {'security.workspace.trust.enabled': false, ...appearance});
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    final pane = find.byWidgetPredicate(
        (w) => w is TerminalViewport && w.controller == item.controller);
    TerminalViewport view() => tester.widget<TerminalViewport>(pane);
    final before = view().appearance!;
    expect(item.controller.screen.palette['overrides'], isA<int>());
    expect(before.colors['terminal.foreground'], 0xffddeeff);
    expect(before.colors['terminal.ansiRed'], 0xffc41134);
    expect(before.colors['terminalCursor.foreground'], 0xffff9900);
    expect([before.active, before.width, before.minimum, before.bright],
        ['line', 3, 7, false]);
    await change(host, false);
    final reset = view().appearance!;
    expect([
      reset.active,
      reset.inactive,
      reset.width,
      reset.minimum,
      reset.bright,
      reset.blink
    ], [
      'block',
      'outline',
      1,
      4.5,
      true,
      false
    ]);
    expect(reset.colors['terminal.foreground'], 0xffcccccc);
    expect(host.model.active, same(item));
    expect(item.controller.screen.visibleText, contains('START-ONE'));
    await host.invoke(closeTerminalCommand);
  });

  testWidgets(
      'parity-ter-09-colors detached renderer receives theme changes on an idle shell',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    await f.move();
    final old = f.lastFrame!['appearance'] as String;
    final pid = f.item.pid;
    await change(f.host, true);
    await f.wait(() => f.lastFrame!['appearance'] != old, 'color frame');
    expect(f.lastFrame!['pid'], pid);
    expect(await f.settle(f.request('restore')), isTrue);
    final view = tester.widget<TerminalViewport>(find.byWidgetPredicate(
        (w) => w is TerminalViewport && w.controller == f.item.controller));
    expect(view.appearance!.colors['terminal.background'], 0xff163147);
    expect(view.appearance!.active, 'line');
    await f.host.invoke('workbench.action.terminal.killEditor');
  });
}
