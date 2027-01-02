part of 'parity_ter_04_panel_test.dart';

void _terminalHistoryTests() {
  if (!Platform.isWindows) return;
  for (final limit in [0, 2]) {
    testWidgets(
        'parity-ter-16-history ConPTY persistence and clear, limit $limit',
        (t) async {
      final host = _Host(t);
      const fixture = r'''
function Osc($body){ [Console]::Write(([char]27).ToString()+']633;'+$body+[char]7) }
$null=[Console]::ReadLine()
Osc 'P;Cwd=/from-pty'
Osc 'A'
[Console]::Write('first> ')
Osc 'B'
[Console]::WriteLine('echo fixture')
Osc 'E;echo fixture'
Osc 'C'
[Console]::WriteLine('not-in-history')
Osc 'D;0'
Osc 'A'
[Console]::Write('READY> ')
Osc 'B'
$null=[Console]::ReadLine()
''';
      await host.mount(project: true, settings: {
        terminalHistorySetting: limit,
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
      final history = host.model.history!;
      expect(history.limit, limit);
      expect(item.controller.send('\r'), isTrue);
      await host.see(item, 'READY>');
      final session = item.controller.history!;
      expect(session.shell, 'pwsh');
      final list = await t.runAsync(() => session.entries(native: false));
      final file = File(p.join(host.dir.path, 'terminal-history.json'));
      if (limit == 0) {
        expect(list, isEmpty);
        expect(file.existsSync(), isFalse);
      } else {
        expect(list!.single.value, 'echo fixture');
        expect(list.single.source, TerminalHistorySource.current);
        expect(file.readAsStringSync(), isNot(contains('not-in-history')));
        final fresh = history.session('pwsh');
        expect(
            (await t.runAsync(() => fresh.entries(native: false)))!
                .single
                .source,
            TerminalHistorySource.previous);
        await host.invoke(clearTerminalHistory);
        expect(await t.runAsync(() => fresh.entries(native: false)), isEmpty);
        expect(
            (await t.runAsync(() => session.entries(native: false)))!
                .single
                .value,
            'echo fixture');
        expect(
            (await t.runAsync(() => fresh.entries(directories: true)))!
                .single
                .value,
            '/from-pty');
      }
      await host.invoke(killAllTerminalsCommand);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}
