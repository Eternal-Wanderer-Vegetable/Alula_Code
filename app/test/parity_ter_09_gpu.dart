part of 'parity_ter_04_panel_test.dart';

void _terminalGpuTests() {
  if (!Platform.isWindows) return;
  testWidgets(
      'parity-ter-09-gpu live settings keep the floating PTY and restore its renderer policy',
      (tester) async {
    final f = _TerminalWindowFixture(tester);
    await f.mount();
    await f.move();
    final shell = f.item.pid;
    final file = File(p.join(f.host.dir.path, 'settings.json'));
    final settings = jsonDecode(file.readAsStringSync()) as Map;
    for (final mode in ['off', 'on', 'auto']) {
      settings['terminal.integrated.gpuAcceleration'] = mode;
      settings['terminal.integrated.enableImages'] = mode != 'off';
      file.writeAsStringSync(jsonEncode(settings));
      await f.host.invoke('workbench.files.action.refreshFilesExplorer');
      await f.wait(
          () =>
              TerminalAppearance.decode(f.lastFrame!['appearance'] as String)
                  .gpu ==
              mode,
          'renderer $mode');
      expect(
          TerminalAppearance.decode(f.lastFrame!['appearance'] as String)
              .transparency,
          mode != 'off');
      expect(f.lastFrame!['pid'], shell);
    }
    expect(await f.settle(f.request('restore')), isTrue);
    final pane = tester.widget<TerminalViewport>(find.byWidgetPredicate(
        (w) => w is TerminalViewport && w.controller == f.item.controller));
    expect(pane.appearance!.gpu, 'auto');
    expect(pane.appearance!.transparency, isTrue);
    expect(f.item.controller.send('size\r'), isTrue);
    await f.host.see(f.item, 'SIZE=');
    await f.host.invoke('workbench.action.terminal.killEditor');
  });
}
