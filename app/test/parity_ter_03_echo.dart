part of 'parity_ter_04_panel_test.dart';

void _terminalEchoTests() {
  if (!Platform.isWindows) return;
  const script = r'''
[Console]::Write("ECHO-READY> ")
$hidden = $false
while ($true) {
  $k = [Console]::ReadKey($true)
  Start-Sleep -Milliseconds 180
  if ($hidden) {
    if ($k.Key -eq 'Enter') { [Console]::WriteLine("DONE") }
    continue
  }
  if ($k.Key -eq 'Enter') {
    $hidden = $true
    [Console]::WriteLine()
    [Console]::Write("Password: ")
  } elseif ($k.Key -eq 'Backspace') {
    [Console]::Write([char]8)
    [Console]::Write(' ')
    [Console]::Write([char]8)
  } elseif ($k.KeyChar -ceq 'x') {
    [Console]::Write('X')
  } else {
    [Console]::Write($k.KeyChar)
  }
}
''';
  testWidgets(
      'parity-ter-03-echo delayed ConPTY corrects mismatches and hides input',
      (t) async {
    final host = _Host(t);
    await host.mount(settings: {
      'terminal.integrated.localEchoEnabled': 'on',
      'terminal.integrated.localEchoLatencyThreshold': 0,
      'terminal.integrated.localEchoStyle': 'italic',
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoProfile',
            '-NoLogo',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(script.codeUnits).buffer.asUint8List())
          ]
        }
      }
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'ECHO-READY>');
    final screen = item.controller.screen;
    final paint = find.byWidgetPredicate((w) =>
        w is CustomPaint &&
        w.painter is TerminalGridPainter &&
        (w.painter! as TerminalGridPainter).screen == screen);
    TerminalGridPainter grid() =>
        t.widget<CustomPaint>(paint).painter! as TerminalGridPainter;
    Future<void> type(String text) async {
      t.testTextInput.enterText(text);
      await t.pump();
    }

    expect(grid().appearance!.echo.mode, 'on');
    await type('a');
    expect(grid().prediction, isNull);
    await host.see(item, 'ECHO-READY> a');
    await type('b');
    expect(grid().prediction?.cells, 'b', reason: screen.visibleText);
    expect(grid().prediction?.run[1], 4);
    expect(screen.visibleText, isNot(contains('> ab')));
    await host.see(item, 'ECHO-READY> ab');
    expect(grid().prediction, isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(grid().prediction?.cells, ' ');
    await t.runAsync(() => until(
        () => !screen.visibleText.contains('> ab'), () => screen.visibleText));
    await t.pumpAndSettle();
    await type('x');
    expect(grid().prediction?.cells, 'x');
    expect(jsonEncode(screen.snapshot()), isNot(contains('> ax')));
    await host.see(item, 'ECHO-READY> aX');
    expect(grid().prediction, isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(item, 'Password:');
    await type('dummy');
    expect(grid().prediction, isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(item, 'DONE');
    expect(jsonEncode(screen.snapshot()), isNot(contains('dummy')));
    await host.invoke(closeTerminalCommand);
  });

  testWidgets('parity-ter-03-echo detached window follows live settings',
      (t) async {
    final f = _TerminalWindowFixture(t);
    await f.mount();
    await f.move();
    final file = File(p.join(f.host.dir.path, 'settings.json'));
    final settings = jsonDecode(file.readAsStringSync()) as Map;
    TerminalAppearance current() =>
        TerminalAppearance.decode(f.lastFrame!['appearance'] as String);
    expect(current().echo.mode, 'off');
    for (final mode in ['on', 'auto', 'off']) {
      settings['terminal.integrated.localEchoEnabled'] = mode;
      settings['terminal.integrated.localEchoStyle'] = '#123456';
      settings['terminal.integrated.localEchoExcludePrograms'] = ['custom'];
      file.writeAsStringSync(jsonEncode(settings));
      await f.host.invoke('workbench.files.action.refreshFilesExplorer');
      await f.wait(() => current().echo.mode == mode, 'echo settings');
      expect(current().echo.enabled(), mode == 'on');
      expect(current().echo.style, '#123456');
      expect(current().echo.excludes('shell - CUSTOM'), isTrue);
    }
    expect(await f.settle(f.request('restore')), isTrue);
    await f.host.invoke('workbench.action.terminal.killEditor');
  });
}
