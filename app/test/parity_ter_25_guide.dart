part of 'parity_ter_04_panel_test.dart';

void _terminalGuideTests() {
  if (!Platform.isWindows) return;
  testWidgets('parity-ter-25-guide ConPTY output, scroll, tabs and exit',
      (t) async {
    final host = _Host(t);
    const fixture = r'''
function Osc($body){ [Console]::Write(([char]27).ToString()+']633;'+$body+[char]7) }
$null=[Console]::ReadLine()
Osc 'A'
[Console]::Write('first> ')
Osc 'B'
[Console]::WriteLine('true')
Osc 'E;true'
Osc 'C'
for($i=0;$i -lt 60;$i++){ [Console]::WriteLine('line '+$i) }
Osc 'D;0'
Osc 'A'
[Console]::Write('READY> ')
Osc 'B'
$null=[Console]::ReadLine()
''';
    await host.mount(settings: {
      'terminal.integrated.shellIntegration.decorationsEnabled': 'never',
      'workbench.colorCustomizations': {
        'terminalCommandGuide.foreground': '#123456'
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
    expect(item.controller.send('\r'), isTrue);
    await host.see(item, 'READY>');
    final view = find.byType(TerminalViewport);
    final screen = item.controller.screen;
    final guide = find.byKey(const ValueKey('terminal-command-guide'));
    final end = screen.viewport +
        screen.rows.indexWhere((r) => r.text.contains('READY>'));
    expect(screen.decorations.first['guide'], [end - 61, end]);
    final grid = _terminalGridRect(t, view);
    final pointer = await t.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.addPointer(location: Offset.zero);
    await pointer.moveTo(grid.center);
    await t.pump();
    expect(guide, findsOneWidget);
    expect(t.getTopLeft(guide).dy, grid.top);
    final box = t.widget<DecoratedBox>(guide).decoration as BoxDecoration;
    expect(box.color, const Color(0xff123456));
    item.controller.scroll(-screen.base);
    await host.see(item, 'first>');
    final start = screen.rows.indexWhere((r) => r.text.contains('first>'));
    expect(start, greaterThanOrEqualTo(0));
    expect(screen.viewport, 0);
    expect(start + 61, end);
    final height = t.widget<TerminalViewport>(view).metrics.height;
    expect(t.getTopLeft(guide).dy, closeTo(grid.top + start * height, 0.01));
    expect(t.getSize(guide).height,
        closeTo((screen.height - start) * height, 0.01));
    await host.invoke(newTerminalCommand);
    expect(guide, findsNothing);
    await t.tap(find.byKey(ValueKey('terminal-tab-${item.id}')),
        kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(host.model.active, same(item));
    expect(guide, findsNothing);
    await pointer.removePointer();
    await host.invoke(killAllTerminalsCommand);
    expect(guide, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
