part of 'parity_ter_04_panel_test.dart';

void _terminalPasteTests() {
  if (!Platform.isWindows) return;
  testWidgets(
      'parity-ter-11-paste Windows command, confirmation and saved warning',
      (t) async {
    final host = _Host(t);
    const script = _rawInputSetup +
        r'''
[Console]::Write("RAW<")
while($true){
  $b=$inputStream.ReadByte()
  if($b -lt 0){ break }
  [Console]::Write($b.ToString("X2"))
}
''';
    await host.mount(settings: {
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoProfile',
            '-NoLogo',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(script.codeUnits).buffer.asUint8List())
          ],
        }
      },
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'RAW<');
    final messenger = t.binding.defaultBinaryMessenger;
    var text = 'X\r\n';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': text};
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await host.invoke(terminalPasteCommand);
    await host.see(item, 'RAW<58');
    text = 'A\r\nB';
    final view = find.byType(TerminalViewport);
    await t.tapAt(t.getCenter(view), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('terminal-paste-warning')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('terminal-paste-0')));
    await t.pumpAndSettle();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyV);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await t.tap(find.text('不再询问'));
    await t.tap(find.byKey(const ValueKey('terminal-paste-1')));
    await t.pumpAndSettle();
    await host.see(item, 'RAW<584142');
    final file = File(p.join(host.dir.path, 'settings.json'));
    const setting = 'terminal.integrated.enableMultiLinePasteWarning';
    await t.runAsync(() => until(
        () => file.existsSync() && file.readAsStringSync().contains(setting),
        () => file.readAsStringSync()));
    await t.pumpAndSettle();
    expect(t.widget<TerminalViewport>(view).appearance!.clipboard.warning,
        'never');
    expect(item.focus.hasPrimaryFocus, isTrue);
    await host.invoke(terminalPasteCommand);
    await host.see(item, 'RAW<584142410D42');
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
