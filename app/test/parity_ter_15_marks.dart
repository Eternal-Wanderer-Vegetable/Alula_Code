part of 'parity_ter_04_panel_test.dart';

void _terminalMarkTests() {
  if (!Platform.isWindows) return;
  testWidgets('parity-ter-15-marks ConPTY workbench commands and soft wraps',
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
Osc 'SetMark;Id=target'
Osc 'A'
[Console]::Write('second> ')
Osc 'B'
[Console]::WriteLine('echo lines')
Osc 'E;echo lines'
Osc 'C'
[Console]::WriteLine('BEGIN-OUTPUT')
[Console]::WriteLine(('x'*320))
for($i=0;$i -lt 60;$i++){ [Console]::WriteLine('line '+$i) }
Osc 'D;0'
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
    final writes = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    expect(item.controller.send('\r'), isTrue);
    await host.see(item, 'READY>');
    for (final id in terminalMarkCommands.keys) {
      expect(host.commands.byId(id), isNotNull);
    }
    await host.invoke(terminalCopyLast);
    await host.invoke(terminalCopyOutput);
    await host.invoke(terminalCopyBoth);
    final output = [
      'BEGIN-OUTPUT',
      'x' * 320,
      for (var i = 0; i < 60; i++) 'line $i',
      ''
    ].join('\n');
    expect(writes, ['echo lines', output, 'echo lines\n$output']);
    expect(item.focus.hasPrimaryFocus, isTrue);
    expect(
        TerminalViewport.canMark(item.focus, terminalPreviousCommand), isTrue);
    await t.runAsync(() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
    for (var i = 0;
        i < 80 && !item.controller.screen.visibleText.contains('second>');
        i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    expect(item.controller.screen.visibleText, contains('second>'),
        reason: (await t.runAsync(item.controller.commands)).toString());
    await host.see(item, 'second>');
    await host.invoke(terminalSelectPreviousCommand);
    await host.see(item, 'first>');
    await host.invoke(terminalCopyCommand);
    expect(writes.last, 'first> true');
    await host.invoke(terminalNextCommand);
    await host.invoke(terminalNextCommand);
    await host.see(item, 'READY>');
    expect(
        await t.runAsync(
            () => TerminalViewport.scrollToMark(item.focus, 'target')),
        isTrue);
    await host.see(item, 'second>');
    expect(item.controller.screen.rows.first.text, contains('second>'));
    await host.invoke(killAllTerminalsCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
