part of 'parity_ter_04_panel_test.dart';

void _terminalDecorationTests() {
  if (!Platform.isWindows) return;
  testWidgets('parity-ter-15-decorations ConPTY live and completed icons',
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
Osc 'D;0'
Osc 'A'
[Console]::Write('second> ')
Osc 'B'
[Console]::WriteLine('false')
Osc 'E;false'
Osc 'C'
[Console]::WriteLine('RUNNING')
$null=[Console]::ReadLine()
Osc 'D;17'
Osc 'A'
[Console]::Write('READY> ')
Osc 'B'
$null=[Console]::ReadLine()
''';
    await host.mount(settings: {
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
    Finder icon(String kind) => find.byWidgetPredicate(
        (w) => w is ProductIcon && w.id == 'terminal-decoration-$kind');
    expect(item.controller.send('\r'), isTrue);
    await host.see(item, 'RUNNING');
    expect(item.controller.screen.decorations.map((d) => d['status']),
        ['success', 'running']);
    expect(icon('success'), findsOneWidget);
    expect(icon('incomplete'), findsOneWidget);
    expect(item.controller.send('\r'), isTrue);
    await host.see(item, 'READY>');
    final records = item.controller.screen.decorations;
    expect(records.map((d) => d['status']), ['success', 'error', 'unknown']);
    expect(records[1]['exit'], 17);
    expect(records[1]['duration'], isA<int>());
    expect(records[1].containsKey('command'), isFalse);
    expect(icon('error'), findsOneWidget);
    expect(find.byKey(const ValueKey('terminal-command-overview')),
        findsOneWidget);
    final cols = item.controller.screen.cols;
    final settings = File(p.join(host.dir.path, 'settings.json'));
    const key = 'terminal.integrated.shellIntegration.decorationsEnabled';
    for (final mode in ['never', 'both']) {
      final view = find.byType(TerminalViewport);
      t.widget<TerminalViewport>(view).appearance!.changeDecorations!(mode);
      await t.runAsync(() => until(
          () =>
              settings.existsSync() &&
              settings.readAsStringSync().contains(key) &&
              settings.readAsStringSync().contains('"$mode"'),
          () => settings.readAsStringSync()));
      await t.pumpAndSettle();
      expect(t.widget<TerminalViewport>(view).appearance!.decorations, mode);
      expect(icon('error'), mode == 'both' ? findsOneWidget : findsNothing);
      expect(item.controller.screen.decorations[1]['exit'], 17);
      expect(host.model.active, same(item));
      expect(item.controller.screen.cols, cols);
    }
    await host.invoke(killAllTerminalsCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
