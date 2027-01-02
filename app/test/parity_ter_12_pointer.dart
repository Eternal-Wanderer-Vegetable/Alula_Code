part of 'parity_ter_04_panel_test.dart';

void _terminalPointerTests() {
  if (!Platform.isWindows) return;
  const name = 'parity-ter-12-pointer';
  const script = _rawInputSetup +
      r'''
$esc=[char]27
[Console]::Write("PROMPT<")
while($true){
  $b=$inputStream.ReadByte()
  if($b -lt 0){ break }
  if($b -eq 33){
    [Console]::Write("$esc[?1049h$esc[?1000h$esc[?1006h$esc[HAPP<")
  } elseif ($b -eq 126) {
    [Console]::Write("$esc[?1006l$esc[?1000l$esc[?1049lBACK<")
  } elseif ($b -eq 13) {
    [Console]::WriteLine('>')
    [Console]::Write('<')
  } else { [Console]::Write($b.ToString("X2")) }
}
''';
  Future<_Host> open(WidgetTester t, {bool tab = false}) async {
    final host = _Host(t);
    await host.mount(settings: {
      'editor.tabFocusMode': tab,
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoLogo',
            '-NoProfile',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(script.codeUnits).buffer.asUint8List())
          ]
        }
      }
    });
    await host.invoke(newTerminalCommand);
    await host.see(host.model.active!, 'PROMPT<');
    return host;
  }

  Future<void> toggle(WidgetTester t) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  for (final enabled in [false, true]) {
    testWidgets('$name Tab mode $enabled, command toggle and focus return',
        (t) async {
      final host = await open(t, tab: enabled);
      final item = host.model.active!;
      final id = item.pid;
      final commands = <String>[];
      final observe = host.commands.onWillExecute;
      host.commands.onWillExecute = (id) {
        commands.add(id);
        observe?.call(id);
      };
      if (!enabled) await toggle(t);
      expect(
          t
              .widget<TerminalViewport>(find.byType(TerminalViewport))
              .appearance!
              .pointer
              .tabFocus,
          isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(item.focus.hasPrimaryFocus, isFalse);
      expect(host.commands.context['terminalFocus'], isFalse);
      await host.invoke(focusTerminalCommand);
      expect(item.focus.hasPrimaryFocus, isTrue);
      await toggle(t);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await host.see(item, 'PROMPT<091B5B5A>');
      expect(item.focus.hasPrimaryFocus, isTrue);
      expect(commands.where((id) => id == terminalTabModeCommand),
          hasLength(enabled ? 1 : 2));
      expect(host.model.active!.pid, id);
      await host.invoke(closeTerminalCommand);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets(
      '$name live ConPTY changes normal, fullscreen and restored routing',
      (t) async {
    final host = await open(t);
    final item = host.model.active!;
    final screen = item.controller.screen;
    final view = find.byType(TerminalViewport);
    final size = t.widget<TerminalViewport>(view).metrics;
    final origin = _terminalGridRect(t, view).topLeft;
    final cell = origin + Offset(size.width * 2.5, size.height * 1.5);
    expect(screen.alternate, isFalse);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.tapAt(origin +
        Offset((screen.cursor.x - 1.5) * size.width,
            (screen.cursor.y + 0.5) * size.height));
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(item, 'PROMPT<1B5B441B5B44>');
    expect(item.controller.send('!'), isTrue);
    await host.see(item, 'APP<');
    expect(screen.alternate, isTrue);
    expect(screen.modes['mouse'], 'vt200', reason: screen.modes.toString());
    expect(screen.modes['encoding'], 'sgr');
    await t.tapAt(cell);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(item, 'APP<1B5B3C303B333B324D1B5B3C303B333B326D>');
    await t.sendEventToBinding(
        PointerScrollEvent(position: cell, scrollDelta: const Offset(0, -90)));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(item, '<1B5B3C36343B333B324D>');
    expect(item.controller.send('~'), isTrue);
    await host.see(item, 'BACK<');
    expect(screen.alternate, isFalse);
    expect(screen.modes['mouse'], 'none');
    await t.tapAt(cell);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(item, 'BACK<09>');
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
