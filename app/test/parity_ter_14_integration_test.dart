import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alula_app/terminal/terminal_environment.dart';
import 'package:alula_app/terminal/terminal_integration.dart';
import 'package:alula_app/terminal/terminal_profile_probe.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final _ps = p.join(Platform.environment['SystemRoot']!,
    r'System32\WindowsPowerShell\v1.0\powershell.exe');

class _Probe implements TerminalProfileProbe {
  @override
  Map<String, String> get environment => Platform.environment;
  @override
  Future<bool> executable(String path) async => path == _ps;
  @override
  Future<List<String>> children(String path) async => [];
  @override
  Future<List<String>> distributions(Future<void> cancelled) async => [];
  @override
  Future<List<String>> unixShells() async => [];
}

Future<void> _wait(TerminalViewController controller, String text) async {
  final clock = Stopwatch()..start();
  while (!controller.screen.visibleText.contains(text)) {
    if (clock.elapsed > const Duration(seconds: 15) || controller.closed) {
      fail('Missing $text, session error ${controller.error}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  IntegrationLaunch plan(String shell, List<String> argv,
          {bool windows = false,
          bool strict = false,
          bool enabled = true,
          int timeout = -1,
          String? raw}) =>
      IntegrationLaunch.resolve(
          windows: windows,
          executable: shell,
          argv: argv,
          raw: raw,
          enabled: enabled,
          strict: strict,
          timeout: timeout,
          bootstrap: (shell, login) => [shell.name, if (login) 'login']);

  test('parity-ter-14-integration launch policy and login arguments', () {
    for (final shell in ['bash', 'fish', 'zsh']) {
      expect(plan('/usr/bin/$shell', []).arguments, [shell]);
      expect(plan(shell, ['-i', '--login']).arguments, [shell, 'login']);
      expect(plan(shell, ['-i']).mode, IntegrationMode.arguments);
      expect(plan(shell, ['-c', 'x']).mode, IntegrationMode.arguments);
    }
    expect(plan(r'C:\Git\bash.EXE', ['-l'], windows: true).arguments,
        ['bash', 'login']);
    expect(plan('PWsh.exe', ['-NoLogo', '-L'], windows: true).arguments,
        ['powershell', 'login']);
    expect(plan('pwsh', []).arguments, ['powershell']);
    expect(plan('pwsh', [], raw: '-nol').arguments, ['powershell']);
    expect(plan('pwsh', [], raw: '-nol -l').mode, IntegrationMode.arguments);
    expect(plan('pwsh', ['-command', 'exit']).mode, IntegrationMode.arguments);
    expect(plan('pwsh.exe', [], windows: true, strict: true).mode,
        IntegrationMode.strict);
    expect(plan('pwsh', [], enabled: false).mode, IntegrationMode.disabled);
    expect(plan('sh', []).mode, IntegrationMode.unsupported);
    expect(plan('cmd.exe', [], windows: true).arguments, isNull);
    expect(plan('bash', []).timeout.inMilliseconds, 5000);
    expect(plan('bash', [], enabled: false).timeout.inMilliseconds, 2000);
    expect(plan('bash', [], timeout: 0).timeout.inMilliseconds, 0);
    expect(plan('bash', [], timeout: 2).timeout.inMilliseconds, 500);
    expect(plan('bash', [], timeout: 60000).timeout.inMilliseconds, 60000);
    expect(plan('bash', [], timeout: 63000).timeout.inMilliseconds, 60000);
  });

  test('parity-ter-14-integration snapshots and late frames stay session local',
      () {
    final data = <String, Object?>{
      'revision': 1,
      'full': true,
      'cols': 1,
      'height': 1,
      'base': 0,
      'viewport': 0,
      'alternate': false,
      'title': '',
      'modes': <String, Object?>{},
      'palette': <String, Object?>{},
      'cursor': [0, 0],
      'rows': [
        <String, Object?>{
          'row': 0,
          'text': ' ',
          'wrapped': false,
          'spans': [],
          'styles': []
        }
      ],
    };
    final screen = TerminalScreen(data);
    expect(screen.integration.detected, isFalse);
    final observation = <String, Object?>{
      'protocol': '633',
      'cwd': false,
      'line': true,
      'commands': true
    };
    screen.apply({...data, 'revision': 2, 'integration': observation});
    final copy = TerminalScreen(screen.snapshot());
    expect(copy.integration, screen.integration);
    expect(screen.apply(data), isFalse);
    expect(screen.integration.describe(IntegrationMode.manual, false),
        contains('工作目录（未验证）'));
    expect(screen.integration.describe(IntegrationMode.injected, false),
        contains('命令行（已验证）'));
    screen.apply({...data, 'revision': 3});
    expect(screen.integration.detected, isFalse);
    expect(copy.integration.detected, isTrue);
    expect(screen.integration.describe(IntegrationMode.injected, true),
        contains('超时'));
  });

  if (!Platform.isWindows) return;
  Future<TerminalLaunchPlan> resolve(
      {bool enabled = true, bool strict = false, ShellBootstrap? bootstrap}) {
    final home = Directory.systemTemp.path;
    return TerminalLaunchContext(
        window: 866,
        profileId: 'test',
        workspace: 'integration',
        userHome: home,
        probe: _Probe(),
        configuration: WorkspaceConfiguration(
            roots: const WorkspaceRoots.empty(),
            workspaceTrusted: true,
            user: {
              'terminal.integrated.profiles.windows': {
                'test': {
                  'path': _ps,
                  'args': ['-NoLogo']
                }
              },
              'terminal.integrated.defaultProfile.windows': 'test',
              'terminal.integrated.useWslProfiles': false,
              'terminal.integrated.shellIntegration.enabled': enabled,
              'terminal.integrated.shellIntegration.timeout': 0,
            })).resolve(strictEnv: strict, bootstrap: bootstrap, environment: {
      'vScOdE_NoNcE': 'forged',
      'VSCODE_INJECTION': '1',
    });
  }

  test(
      'parity-ter-14-integration settings and strict environment never inject stale credentials',
      () async {
    List<String> unexpected(IntegrationShell shell, bool login) =>
        fail('unexpected adapter');
    final disabled = await resolve(enabled: false, bootstrap: unexpected);
    final strict = await resolve(strict: true, bootstrap: unexpected);
    final manual = await resolve();
    expect(disabled.integration.mode, IntegrationMode.disabled);
    expect(strict.integration.mode, IntegrationMode.strict);
    expect(manual.integration.mode, IntegrationMode.manual);
    for (final item in [disabled, strict, manual]) {
      expect(item.environment.keys.map((key) => key.toUpperCase()),
          isNot(contains('VSCODE_NONCE')));
      expect(item.environment['VSCODE_INJECTION'], isNull);
      expect(item.argv, ['-NoLogo']);
      expect(item.integration.arguments, isNull);
    }
  });

  test(
      'parity-ter-14-integration real ConPTY timeout, late handshake and replacement',
      () async {
    const script = r'''
$n=$env:VSCODE_NONCE
if($n.Length -ne 32 -or $env:VSCODE_INJECTION -ne '1'){exit 99}
Remove-Item Env:VSCODE_NONCE,Env:VSCODE_INJECTION
[Console]::WriteLine("WAITING")
while(($value=[Console]::ReadLine()) -ne $null){
 if($value -eq 'start'){
  [Console]::Write("$([char]27)]633;A$([char]7)$([char]27)]633;E;private;$n$([char]7)$([char]27)]633;P;Cwd=/tmp;wrong$([char]7)")
  [Console]::WriteLine("EMITTED")
 }else{[Console]::WriteLine("INPUT-"+$value)}
}
''';
    final item = await resolve(
        bootstrap: (shell, login) => [
              '-NoProfile',
              '-NonInteractive',
              '-EncodedCommand',
              base64Encode(
                  Uint16List.fromList(script.codeUnits).buffer.asUint8List())
            ]);
    expect(item.integration.injected, isTrue);
    expect(item.environment.containsKey('VSCODE_NONCE'), isFalse);
    for (final generation in [1, 2]) {
      final bridge = await item.open(
          terminal: 1, generation: generation, isCurrent: () => true);
      final owner = TerminalViewController(bridge, launch: item.integration);
      try {
        await _wait(owner, 'WAITING');
        expect(owner.integrationTimedOut, isTrue);
        expect(owner.integrationEnabled, isFalse);
        expect(owner.send('ping\r'), isTrue);
        await _wait(owner, 'INPUT-ping');
        if (generation == 1) {
          expect(owner.send('start\r'), isTrue);
          await _wait(owner, 'EMITTED');
          expect(owner.integrationEnabled, isTrue);
          expect(owner.integrationTimedOut, isFalse);
          expect(owner.screen.integration.line, isTrue);
          expect(owner.screen.integration.cwd, isFalse);
          expect(owner.screen.visibleText, isNot(contains('private')));
        }
      } finally {
        await owner.close();
        owner.dispose();
      }
    }
  });
}
