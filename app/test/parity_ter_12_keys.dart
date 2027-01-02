part of 'parity_ter_04_panel_test.dart';

const _rawInputSetup = r'''
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class KeyboardInput {
  [DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int h);
  [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, uint flags);
}
"@
$h = [KeyboardInput]::GetStdHandle(-10)
if (![KeyboardInput]::SetConsoleMode($h,512)) { throw 'VT input unavailable' }
$inputStream = [Console]::OpenStandardInput()
''';

void _terminalKeyTests() {
  if (!Platform.isWindows) return;
  const prefix = 'parity-ter-12-keys';
  const raw = _rawInputSetup +
      r'''
[Console]::WriteLine("KEYS-READY")
while ($true) {
  $b = $inputStream.ReadByte()
  if ($b -lt 0) { break }
  if ($b -eq 13) {
    [Console]::WriteLine('>')
    [Console]::Write('<')
  } else { [Console]::Write($b.ToString("X2")) }
}
''';
  Future<_Host> start(WidgetTester t,
      {List<Map<String, Object>> rules = const [],
      Map<String, Object> settings = const {}}) async {
    expect(defaultTargetPlatform, TargetPlatform.windows);
    final host = _Host(t);
    File(p.join(host.dir.path, 'keys.json'))
        .writeAsStringSync(jsonEncode(rules));
    await host.mount(settings: {
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoProfile',
            '-NoLogo',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(raw.codeUnits).buffer.asUint8List())
          ]
        }
      },
      ...settings,
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'KEYS-READY');
    expect(item.focus.hasPrimaryFocus, isTrue);
    expect(host.commands.context['terminalShellType'], 'pwsh');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(item, '<');
    return host;
  }

  Future<void> ctrl(WidgetTester t, LogicalKeyboardKey key) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(key);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  Future<void> verify(_Host host, String hex) async {
    await host.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await host.see(host.model.active!, '<$hex>');
  }

  List<String> record(_Host host) {
    final log = <String>[];
    final observe = host.commands.onWillExecute;
    host.commands.onWillExecute = (id) {
      log.add(id);
      observe?.call(id);
    };
    return log;
  }

  Map<String, Object> bind(String key, String text,
          {String when = 'terminalFocus'}) =>
      {
        'key': key,
        'command': sendSequenceCommand,
        'when': when,
        'args': {'text': text}
      };

  testWidgets(
      '$prefix ConPTY receives control, navigation, deletion and function keys once',
      (t) async {
    final host = await start(t, settings: {
      'terminal.integrated.commandsToSkipShell': [
        '-workbench.action.quickOpen'
      ],
    });
    final log = record(host);
    await ctrl(t, LogicalKeyboardKey.keyC);
    await ctrl(t, LogicalKeyboardKey.keyA);
    await ctrl(t, LogicalKeyboardKey.keyE);
    await ctrl(t, LogicalKeyboardKey.backspace);
    await ctrl(t, LogicalKeyboardKey.delete);
    expect(log, [sendSequenceCommand, sendSequenceCommand]);
    await verify(host, '030105171B64');
    for (final key in [
      LogicalKeyboardKey.home,
      LogicalKeyboardKey.end,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.f2,
      LogicalKeyboardKey.f8
    ]) {
      await t.sendKeyEvent(key);
    }
    await verify(host, '1B5B481B5B461B5B441B4F511B5B31397E');
    expect(log, [sendSequenceCommand, sendSequenceCommand]);
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('$prefix user rules, removals, focus, cancellation and timeout',
      (t) async {
    final host = await start(t, rules: [
      bind('ctrl+q', 'Q'),
      bind('ctrl+q', 'BAD', when: 'editorTextFocus'),
      {'key': 'ctrl+e', 'command': '-workbench.action.quickOpen'},
      bind('ctrl+k ctrl+e', 'Z'),
      {'key': 'ctrl+delete', 'command': '-$sendSequenceCommand'},
    ]);
    final log = record(host);
    await ctrl(t, LogicalKeyboardKey.keyQ);
    await ctrl(t, LogicalKeyboardKey.delete);
    await ctrl(t, LogicalKeyboardKey.keyK);
    await ctrl(t, LogicalKeyboardKey.keyE);
    expect(log, [sendSequenceCommand, sendSequenceCommand]);
    await verify(host, '511B5B333B357E5A');
    await ctrl(t, LogicalKeyboardKey.keyK);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await ctrl(t, LogicalKeyboardKey.keyE);
    await ctrl(t, LogicalKeyboardKey.keyK);
    await t.pump(const Duration(seconds: 6));
    await ctrl(t, LogicalKeyboardKey.keyE);
    await ctrl(t, LogicalKeyboardKey.keyK);
    final node = host.model.active!.focus;
    node.unfocus();
    await t.pump();
    expect(node.hasPrimaryFocus, isFalse);
    node.requestFocus();
    await t.pump();
    await ctrl(t, LogicalKeyboardKey.keyE);
    expect(log, [sendSequenceCommand, sendSequenceCommand]);
    await verify(host, '050505');
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('$prefix default Ctrl+E opens Quick Open once', (t) async {
    final host = await start(t);
    final log = record(host);
    await ctrl(t, LogicalKeyboardKey.keyE);
    await t.pumpAndSettle();
    expect(log, ['workbench.action.quickOpen']);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    host.model.active!.focus.requestFocus();
    await t.pump();
    await ctrl(t, LogicalKeyboardKey.keyA);
    await verify(host, '01');
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('$prefix selection consumes Ctrl+C once, next key interrupts',
      (t) async {
    final host = await start(t);
    final log = record(host);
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
    final view = find.byType(TerminalViewport);
    final metrics = t.widget<TerminalViewport>(view).metrics;
    final origin = _terminalGridRect(t, view).topLeft +
        Offset(metrics.width * 2.25, metrics.height / 2);
    final drag = await t.startGesture(origin);
    await drag.moveBy(Offset(metrics.width * 3, 0));
    await drag.up();
    await t.pump();
    final grid = t
        .widget<CustomPaint>(find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TerminalGridPainter))
        .painter as TerminalGridPainter;
    expect(grid.selection?.text(grid.screen), startsWith('YS-'),
        reason: grid.screen.visibleText);
    expect(host.model.active!.focus.hasPrimaryFocus, isTrue);
    await ctrl(t, LogicalKeyboardKey.keyC);
    await t.pump();
    expect(log, [copyClearCommand]);
    expect(clipboard.single, startsWith('YS-'));
    await ctrl(t, LogicalKeyboardKey.keyC);
    expect(log, [copyClearCommand]);
    await verify(host, '03');
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
      '$prefix user skip addition consumes one stroke, invalid chord leaves the next intact',
      (t) async {
    const id = 'test.terminal.trace';
    final host = await start(t, rules: [
      {'key': 'ctrl+q', 'command': id, 'when': 'terminalFocus'},
      bind('ctrl+k ctrl+e', 'bad'),
    ], settings: {
      'terminal.integrated.commandsToSkipShell': [id],
    });
    var calls = 0;
    host.commands.register(Command(
        id: id,
        title: 'Trace',
        category: 'Test',
        run: () async {
          calls++;
        }));
    final log = record(host);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.keyQ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await ctrl(t, LogicalKeyboardKey.keyK);
    await t.sendKeyEvent(LogicalKeyboardKey.f9);
    await ctrl(t, LogicalKeyboardKey.keyA);
    expect(calls, 1);
    expect(log, [id]);
    await verify(host, '01');
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  for (final bypass in [true, false]) {
    testWidgets(
        '$prefix sendToShell=$bypass skips commands and honors allowChords',
        (t) async {
      final host = await start(t, rules: [
        bind('ctrl+q', 'Q'),
        bind('ctrl+k ctrl+e', 'Z'),
      ], settings: {
        'terminal.integrated.sendKeybindingsToShell': bypass,
        'terminal.integrated.allowChords': bypass,
        'terminal.integrated.commandsToSkipShell': [
          if (!bypass) '-$sendSequenceCommand',
          if (!bypass) '-workbench.action.quickOpen',
        ],
      });
      final log = record(host);
      await ctrl(t, LogicalKeyboardKey.keyQ);
      await ctrl(t, LogicalKeyboardKey.keyK);
      await ctrl(t, LogicalKeyboardKey.keyE);
      expect(log, bypass ? [sendSequenceCommand] : isEmpty);
      await verify(host, bypass ? '115A' : '110B05');
      await host.invoke(closeTerminalCommand);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}
