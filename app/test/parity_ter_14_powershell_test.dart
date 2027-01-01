import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_integration.dart';
import 'package:alula_app/terminal/terminal_profile_menu.dart';
import 'package:alula_app/terminal/terminal_shell_scripts.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _asset = 'assets/shell_integration/shellIntegration.ps1';

void main() {
  late Directory home;
  late File script;
  late Map<String, String> environment;
  setUp(() {
    home = Directory.systemTemp.createTempSync("Alula 中文 ' dollar\$ ");
    addTearDown(() => home.delete(recursive: true));
    script = File(p.join(home.path, _asset));
    script.parent.createSync(recursive: true);
    File(_asset).copySync(script.path);
    environment = {
      for (final e in Platform.environment.entries)
        if (!e.key.toUpperCase().startsWith('VSCODE_')) e.key: e.value,
      'APPDATA': home.path,
      'LOCALAPPDATA': home.path,
      'SCRIPT_PATH': script.path,
    };
  });

  Future<IntegrationLaunch> resolve(String executable, List<String> args,
          {bool enabled = true}) =>
      TerminalShellScripts(assetRoot: home).prepare(
          IntegrationLaunch.resolve(
              windows: Platform.isWindows,
              executable: executable,
              argv: args,
              enabled: enabled,
              strict: false,
              timeout: -1),
          environment);

  test(
      'parity-ter-14-powershell literal paths, login, disabled, incompatible and missing script',
      () async {
    final exe = Platform.isWindows ? 'pwsh.exe' : 'pwsh';
    final plan = await resolve(exe, ['-l', '-NoLogo']);
    expect(plan.arguments!.take(3), ['-l', '-NoExit', '-Command']);
    expect(plan.arguments!.last, contains("中文 '' dollar\$ "));
    expect(plan.arguments!.join(' ').toLowerCase(),
        isNot(contains('executionpolicy')));
    expect(
        plan.arguments!.join(' ').toLowerCase(), isNot(contains('noprofile')));
    for (final arg in [
      '-NoProfile',
      '-Command',
      '-File',
      '-NonInteractive',
      '-EncodedCommand'
    ]) {
      expect((await resolve(exe, [arg])).mode, IntegrationMode.arguments);
    }
    expect((await resolve(exe, [], enabled: false)).mode,
        IntegrationMode.disabled);
    script.deleteSync();
    expect((await resolve(exe, [])).mode, IntegrationMode.manual);
  });

  if (!Platform.isWindows) return;
  final shells = {
    'Windows PowerShell': p.join(Platform.environment['SystemRoot']!,
        r'System32\WindowsPowerShell\v1.0\powershell.exe'),
    'pwsh': Platform.environment['PATH']!
        .split(';')
        .where(p.isAbsolute)
        .map((dir) => p.join(dir, 'pwsh.exe'))
        .where((exe) => File(exe).existsSync())
        .firstOrNull,
  };
  for (final entry in shells.entries) {
    final executable = entry.value;
    final label = entry.key;
    if (executable == null || !File(executable).existsSync()) {
      test('parity-ter-14-powershell $label unavailable', () {},
          skip: 'Missing host');
      continue;
    }

    Future<String> raw(String body, {bool restricted = false}) async {
      final run = await Process.run(
          executable,
          [
            '-NoProfile',
            '-NonInteractive',
            if (restricted) ...['-ExecutionPolicy', 'Restricted'],
            '-Command',
            r'''[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$ErrorActionPreference='Stop'
''' +
                body,
          ],
          environment: environment,
          includeParentEnvironment: false,
          workingDirectory: home.path,
          stdoutEncoding: utf8,
          stderrEncoding: const Utf8Codec(allowMalformed: true));
      expect(run.exitCode, 0, reason: run.stderr.toString());
      return run.stdout as String;
    }

    List<String> markers(String output) => RegExp('\x1b\\]633;([^\x07]*)\x07')
        .allMatches(output)
        .map((match) => match[1]!)
        .toList();

    test(
        'parity-ter-14-powershell $label manual markers preserve prompt, read function and bindings',
        () async {
      final output = await raw(r'''
Import-Module PSReadLine
Set-PSReadLineOption -HistorySaveStyle SaveNothing -ContinuationPrompt 'More;> '
Set-PSReadLineKeyHandler -Chord F12 -Function BeginningOfLine
function Global:Prompt { 'Original> ' }
function Global:PSConsoleHostReadLine { "echo '中文;ok'`nsecond" }
$global:fixture=1
function Global:Get-History { param($Count) [pscustomobject]@{Id=$global:fixture} }
. $env:SCRIPT_PATH
. $env:SCRIPT_PATH
if (-not (Get-PSReadLineKeyHandler -Bound | Where-Object { $_.Key -eq 'F12' -and $_.Function -eq 'BeginningOfLine' })) { exit 54 }
[Console]::Write((Prompt))
$line=PSConsoleHostReadLine
if ($line -ne "echo '中文;ok'`nsecond") {exit 55}
$global:fixture++
Write-Error fixture -ErrorAction Ignore
[Console]::Write((Prompt))
$null=PSConsoleHostReadLine
$global:fixture++
[Console]::Write((Prompt))
''');
      final fields = markers(output);
      expect(fields.where((s) => s.startsWith('P;Cwd=') && s.contains('中文')),
          hasLength(3));
      expect('Original> '.allMatches(output), hasLength(3));
      const line = r"E;echo '中文\x3bok'\x0asecond";
      expect(
          fields
              .where((s) => !s.startsWith('P;Cwd='))
              .map((s) => s == '$line;' ? line : s),
          [
            'P;HasRichCommandDetection=True',
            r'P;ContinuationPrompt=More\x3b> ',
            'P;IsWindows=True',
            'A',
            'B',
            line,
            'C',
            'D;1',
            'A',
            'B',
            line,
            'C',
            'D;0',
            'A',
            'B'
          ]);
    });

    test(
        'parity-ter-14-powershell $label no line editor and restrictive policy',
        () async {
      final plan = await resolve(executable, []);
      final command = plan.arguments!.last;
      const profile = r'''
if (Get-Module PSReadLine) { Remove-Module PSReadLine }
function Global:Prompt { 'Simple> ' }
$env:VSCODE_INJECTION='1'
$env:VSCODE_NONCE=[guid]::NewGuid().ToString('N')
''';
      const tail = r'''
if ($env:VSCODE_INJECTION -or $env:VSCODE_NONCE) {exit 56}
[Console]::Write((Prompt))
[Console]::Write('ordinary')
''';
      final partial = await raw('$profile\n$command\n$tail');
      expect(markers(partial).where((s) => !s.startsWith('P;Cwd=')),
          ['P;IsWindows=True', 'A', 'B']);
      expect(partial, contains('Simple> '));
      final blocked = await raw('$profile\n$command\n$tail', restricted: true);
      expect(markers(blocked), isEmpty);
      expect(blocked, 'Simple> ordinary');
    });

    test(
        'parity-ter-14-powershell $label ConPTY continuation, restart and ordinary fallback',
        () async {
      final launch = await resolve(executable, []);
      for (final generation in [1, 2, 3]) {
        final restricted = generation == 3;
        // The fixture substitutes a profile in a clean process. Production
        // launches neither disable profiles nor change execution policy.
        const profile = r'''
$ErrorActionPreference='Stop'
if (Get-Module PSReadLine) {
  Set-PSReadLineOption -HistorySaveStyle SaveNothing -ContinuationPrompt 'More> '
}
function Global:Prompt { 'Studio> ' }
''';
        const ready = r'''
if ($env:VSCODE_NONCE -or $env:VSCODE_INJECTION) {exit 57}
[Console]::WriteLine('INITIALIZED')
''';
        final args = [
          '-NoProfile',
          if (restricted) ...['-ExecutionPolicy', 'Restricted'],
          ...launch.arguments!.take(2),
          '$profile\n${launch.arguments!.last}\n$ready'
        ];
        final bridge = await TerminalBridge.open(
            window: 870,
            terminal: shells.keys.toList().indexOf(label) + 1,
            generation: generation,
            workspace: 'fixture',
            executable: executable,
            cwd: home.path,
            environment: environment,
            arguments: TerminalProfileLaunch.quoteWindowsArguments(args),
            inject: true);
        final owner = TerminalViewController(bridge, launch: launch);
        Future<void> see(String text) async {
          final clock = Stopwatch()..start();
          while (!owner.screen.visibleText.contains(text)) {
            if (owner.closed || clock.elapsed > const Duration(seconds: 12)) {
              fail(
                  'Missing $text generation=$generation exit=${owner.exit} error=${owner.error} capabilities=${owner.screen.integration}');
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }

        try {
          await see('INITIALIZED');
          await see('Studio>');
          expect(owner.integrationEnabled, !restricted);
          if (!restricted) {
            expect(owner.screen.integration.rich, isTrue);
            expect(owner.screen.integration.cwd, isFalse);
            owner.send("Write-Output (\r");
            await see('More>');
            owner.send("'MARK-' + 'OK')\r");
          } else {
            owner.send("Write-Output ('MARK-' + 'OK')\r");
          }
          await see('MARK-OK');
        } finally {
          await owner.close();
          owner.dispose();
        }
      }
    }, timeout: const Timeout(Duration(seconds: 65)));
  }
}
