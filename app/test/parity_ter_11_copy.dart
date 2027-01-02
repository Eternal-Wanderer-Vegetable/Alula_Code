part of 'parity_ter_04_panel_test.dart';

void _terminalCopyTests() {
  if (!Platform.isWindows) return;
  testWidgets('parity-ter-11-copy Windows panel settings and command routing',
      (t) async {
    final host = _Host(t);
    await host.mount(settings: {
      'terminal.integrated.copyOnSelection': true,
      'terminal.integrated.rightClickBehavior': 'copyPaste',
    });
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    await host.see(item, 'START-ONE');
    final messenger = t.binding.defaultBinaryMessenger;
    final copied = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    expect(host.commands.byId(terminalHtmlCommand), isNotNull);
    expect(host.commands.byId(terminalPrimaryCommand), isNull);
    await host.invoke(terminalHtmlCommand);
    expect(copied, isEmpty);
    final view = find.byType(TerminalViewport);
    final m = t.widget<TerminalViewport>(view).metrics;
    final origin = _terminalGridRect(t, view).topLeft +
        Offset(m.width * 0.25, m.height * 0.5);
    final pointer = await t.startGesture(origin);
    await pointer.moveBy(Offset(m.width * 4, 0));
    await t.pump();
    expect(copied, isEmpty);
    await pointer.moveBy(Offset(m.width * 4, 0));
    await pointer.up();
    await t.pumpAndSettle();
    expect(copied, ['START-ONE']);
    await host.invoke(terminalCopyCommand);
    expect(copied, hasLength(2));
    await t.tapAt(origin, buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(copied, List.filled(3, 'START-ONE'));
    expect(await TerminalViewport.copySelection(item.focus), isFalse);
    expect(item.focus.hasPrimaryFocus, isTrue);
    await host.invoke(closeTerminalCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
