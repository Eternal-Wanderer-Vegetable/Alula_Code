part of 'parity_ter_04_panel_test.dart';

void _integrationTests() {
  testWidgets(
      'parity-ter-14-integration manual OSC, focus, relaunch and ordinary input',
      (tester) async {
    final host = _Host(tester);
    await host.mount(
        settings: {'terminal.integrated.shellIntegration.enabled': false});
    await host.invoke(newTerminalCommand);
    final first = host.model.active!;
    await host.see(first, 'START-ONE');
    const key = 'terminalShellIntegrationEnabled';
    expect(first.details, contains('自动注入已关闭'));
    expect(host.commands.context[key], isFalse);
    first.controller.send('manual\r');
    await host.see(first, 'REPORTED');
    expect(first.details, contains('手动集成 OSC 633'));
    expect(first.details, contains('工作目录（未验证）'));
    expect(host.commands.context[key], isTrue);
    await host.invoke(newTerminalCommand);
    final second = host.model.active!;
    await host.see(second, 'START-ONE');
    expect(host.commands.context[key], isFalse);
    expect(first.controller.integrationEnabled, isTrue);
    await host.invoke(previousTerminalCommand);
    expect(host.commands.context[key], isTrue);
    await host.invoke(relaunchTerminalCommand);
    final next = host.model.active!;
    expect(next.id, first.id);
    await host.see(next, 'START-ONE');
    expect(host.commands.context[key], isFalse);
    expect(first.controller.closed, isTrue);
    next.controller.send('normal\r');
    await host.see(next, 'ONE=normal');
  });
}
