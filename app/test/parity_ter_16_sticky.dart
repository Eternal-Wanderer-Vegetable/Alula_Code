part of 'parity_ter_04_panel_test.dart';

void _terminalStickyTests() {
  if (!Platform.isWindows) return;
  testWidgets(
      'parity-ter-16-sticky ConPTY toggle, long output, click and focus',
      (t) async {
    final host = _Host(t);
    const fixture = r'''
function Osc($body){ [Console]::Write(([char]27).ToString()+']633;'+$body+[char]7) }
$null=[Console]::ReadLine()
Osc 'A'
[Console]::WriteLine('FIRST HEADER')
[Console]::Write('prompt> ')
Osc 'B'
[Console]::WriteLine('print')
Osc 'E;print'
Osc 'C'
for($i=0;$i -lt 90;$i++){ [Console]::WriteLine('sample '+$i) }
Osc 'D;0'
Osc 'A'
[Console]::Write('READY> ')
Osc 'B'
$null=[Console]::ReadLine()
''';
    await host.mount(settings: {
      'terminal.integrated.shellIntegration.decorationsEnabled': 'never',
      'terminal.integrated.stickyScroll.maxLineCount': 2,
      'workbench.colorCustomizations': {
        'terminalStickyScroll.background': '#123456'
      },
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoLogo',
            '-NoProfile',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(fixture.codeUnits).buffer.asUint8List())
          ]
        }
      }
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    final owner = item.controller;
    expect(owner.send('\r'), isTrue);
    await host.see(item, 'READY>');
    final screen = owner.screen;
    final version = owner.inputVersion;
    final view = find.byType(TerminalViewport);
    final header = find.byKey(const ValueKey('terminal-sticky-header'));
    final data = screen.sticky!;
    final start = data['start'];
    final rows = data['rows'] as List;
    expect(rows.map((r) => (r['text'] as String).trimRight()),
        ['FIRST HEADER', 'prompt> print']);
    expect(TerminalScreen(screen.snapshot()).sticky, data);
    final grid = _terminalGridRect(t, view);
    final viewport = t.widget<TerminalViewport>(view);
    expect(viewport.appearance!.colors['terminalStickyScroll.background'],
        0xff123456);
    await t.pump(const Duration(milliseconds: 120));
    expect(t.getTopLeft(header), grid.topLeft);
    expect(
        t.getSize(header).height, closeTo(2 * viewport.metrics.height, 0.001));
    const toggle = 'workbench.action.terminal.toggleStickyScroll';
    await host.invoke(toggle);
    expect(header, findsNothing);
    final settings = File(p.join(host.dir.path, 'settings.json'));
    expect(settings.readAsStringSync(),
        contains('"terminal.integrated.stickyScroll.enabled": false'));
    await host.invoke(toggle);
    await t.pump(const Duration(milliseconds: 120));
    expect(header, findsOneWidget);
    await t.tap(header, kind: PointerDeviceKind.mouse);
    await host.see(item, 'FIRST HEADER');
    expect(screen.viewport, start);
    expect(item.focus.hasPrimaryFocus, isTrue);
    expect(owner.inputVersion, version);
    expect(header, findsNothing);
    await host.invoke(killAllTerminalsCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
