part of 'parity_ter_04_panel_test.dart';

void _terminalSelectionTests() {
  if (!Platform.isWindows) return;
  const script = _rawInputSetup +
      r'''
$esc=[char]27
for($i=0;$i -lt 80;$i++){[Console]::WriteLine("HISTORY-$i")}
[Console]::Write("hello.example READY")
while($true){
  $b=$inputStream.ReadByte()
  if($b -lt 0){ break }
  if($b -eq 33){
    [Console]::Write("$esc[?1049h${esc}[HOTHER-SCREEN")
  } elseif($b -eq 126) {
    [Console]::Write("$esc[?1049lBACK")
  } else { [Console]::Write($b.ToString("X2")) }
}
''';
  testWidgets(
      'parity-ter-11-selection ConPTY word, logical line, extend, copy history and switch buffers',
      (t) async {
    final host = _Host(t);
    await host.mount(settings: {
      'terminal.integrated.wordSeparators': ' .',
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
    final item = host.model.active!;
    await host.see(item, 'hello.example READY');
    final screen = item.controller.screen;
    expect(screen.base, greaterThan(0));
    final view = find.byType(TerminalViewport);
    final metrics = t.widget<TerminalViewport>(view).metrics;
    final y = screen.rows.indexWhere((r) => r.text.contains('hello.example'));
    Offset cell(int x) =>
        _terminalGridRect(t, view).topLeft +
        Offset(metrics.width * (x + 0.25), metrics.height * (y + 0.5));
    GridSelection? selection() {
      final grid = t
          .widget<CustomPaint>(find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is TerminalGridPainter))
          .painter as TerminalGridPainter;
      return grid.selection;
    }

    Future<void> expectRange(String expected) async {
      for (var n = 0; n < 100; n++) {
        await t.pump();
        if (selection()?.text(screen) == expected) return;
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      expect(selection()?.text(screen), expected);
    }

    await t.tapAt(cell(8));
    await t.tapAt(cell(8));
    await expectRange('example');
    expect(selection()!.start.x, 6);
    expect(selection()!.end.x, 12);
    await t.tapAt(cell(8));
    await expectRange('hello.example READY');
    expect(selection()!.end.x, screen.cols - 1);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(selection(), isNull);
    await t.tapAt(cell(1));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.tapAt(cell(4));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await expectRange('ello');
    await host.invoke(terminalSelectAllCommand);
    expect(selection()!.start.y, -screen.base);
    final clipboard = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    expect(await t.runAsync(() => TerminalViewport.copySelection(item.focus)),
        isTrue);
    expect(clipboard.single, contains('HISTORY-0\r\nHISTORY-1\r\n'));
    expect(clipboard.single, contains('HISTORY-79\r\nhello.example READY'));
    item.controller.send('!');
    await host.see(item, 'OTHER-SCREEN');
    expect(screen.alternate, isTrue);
    expect(selection(), isNull);
    await host.invoke(terminalSelectAllCommand);
    expect(selection()!.start.y, 0);
    item.controller.send('~');
    await host.see(item, 'BACK');
    expect(screen.alternate, isFalse);
    expect(selection(), isNull);
    await host.invoke(terminalSelectAllCommand);
    expect(selection(), isNotNull);
    final cols = screen.cols;
    t.view.physicalSize = const Size(940, 800);
    await t.pumpAndSettle();
    await t.runAsync(
        () => until(() => screen.cols != cols, () => 'no resize from $cols'));
    await t.pumpAndSettle();
    expect(selection(), isNull);
    expect(await TerminalViewport.copySelection(item.focus), isFalse);
    expect(clipboard, hasLength(1));
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
