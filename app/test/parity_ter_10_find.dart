part of 'parity_ter_04_panel_test.dart';

void _terminalFindTests() {
  if (!Platform.isWindows) return;
  testWidgets(
      'parity-ter-10-find Windows terminal input, options, history and switch',
      (t) async {
    final host = _Host(t);
    await host.mount(settings: {
      'terminal.integrated.copyOnSelection': true,
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoLogo',
            '-NoProfile',
            '-EncodedCommand',
            base64Encode(Uint16List.fromList(r'''
[Console]::WriteLine('SCOPE')
for($i=0;$i -lt 60;$i++){ [Console]::WriteLine('line '+$i) }
[Console]::WriteLine('scope scope_more')
[Console]::WriteLine('READY')
while(($value=[Console]::ReadLine()) -ne $null){
  [Console]::WriteLine('INPUT='+$value)
}
'''
                    .codeUnits)
                .buffer
                .asUint8List())
          ]
        }
      }
    });
    final writes = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') writes.add(call.method);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'READY');
    expect(item.controller.screen.base, greaterThan(0));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    final input = find.byKey(const ValueKey('terminal-find-input'));
    expect(input, findsOneWidget);
    await t.enterText(input, 'scope');
    Future<void> see(String label) async {
      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 90));
        if (find.text(label).evaluate().isNotEmpty) return;
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
      }
      expect(find.text(label), findsOneWidget);
    }

    await see('3/3');
    await host.invoke(terminalFindNext);
    await see('1/3');
    await host.see(item, 'SCOPE');
    await host.invoke(terminalFindWord);
    await see('2/2');
    await host.invoke(terminalFindCase);
    await see('1/1');
    expect(writes, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(input, findsNothing);
    expect(item.focus.hasPrimaryFocus, isTrue);
    await host.type(LogicalKeyboardKey.keyB, 'b');
    await host.see(item, 'INPUT=b');
    await host.invoke(terminalFindFocus);
    expect(input, findsOneWidget);
    await host.invoke(newTerminalCommand);
    expect(input, findsNothing);
    expect(host.model.active, isNot(item));
    await host.invoke(previousTerminalCommand);
    expect(input, findsNothing);
    expect(writes, isEmpty);
    await host.invoke(killAllTerminalsCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
