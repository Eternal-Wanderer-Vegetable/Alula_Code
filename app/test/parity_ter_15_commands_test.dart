import 'dart:io';

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_integration.dart';
import 'package:alula_app/terminal/terminal_profile_menu.dart';
import 'package:alula_app/terminal/terminal_shell_scripts.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  if (!Platform.isWindows) return;
  final shells = {
    'bash': p.join(Platform.environment['ProgramFiles']!, r'Git\bin\bash.exe'),
    'powershell': p.join(Platform.environment['SystemRoot']!,
        r'System32\WindowsPowerShell\v1.0\powershell.exe'),
  };
  for (final entry in shells.entries) {
    final bash = entry.key == 'bash';
    final exe = entry.value;
    test('parity-ter-15-commands Windows ConPTY ${entry.key}', () async {
      final home = Directory.systemTemp.createTempSync('alula commands ');
      addTearDown(() => home.delete(recursive: true));
      final cwd = Directory(p.join(home.path, 'space ; here'))..createSync();
      final env = {
        for (final e in Platform.environment.entries)
          if (const {
            'SYSTEMROOT',
            'WINDIR',
            'PATH',
            'SYSTEMDRIVE',
            'TEMP',
            'TMP',
            'PROGRAMFILES',
            'PROGRAMFILES(X86)',
            'COMSPEC',
            'PSMODULEPATH',
            'PATHEXT'
          }.contains(e.key.toUpperCase()))
            e.key: e.value,
        'HOME': home.path.replaceAll(r'\', '/'),
        'USERPROFILE': home.path,
        'APPDATA': home.path,
        'LOCALAPPDATA': home.path,
        'HISTFILE': '/dev/null',
        'HISTCONTROL': 'ignoredups',
        'TERM': 'xterm-256color',
      };
      if (bash) {
        File(p.join(home.path, '.bashrc'))
            .writeAsStringSync("PS1='Ready> '\nPS2='More> '\n");
      }
      final launch = await TerminalShellScripts(assetRoot: Directory.current)
          .prepare(
              IntegrationLaunch.resolve(
                  windows: true,
                  executable: exe,
                  argv: const [],
                  enabled: true,
                  strict: false,
                  timeout: -1),
              env);
      expect(launch.injected, isTrue);
      const init = r'''
$ErrorActionPreference='Stop'
Import-Module PSReadLine
Set-PSReadLineOption -HistorySaveStyle SaveNothing -ContinuationPrompt 'More> '
function Global:Prompt { 'Ready> ' }
''';
      final args = bash
          ? launch.arguments!
          : [
              '-NoProfile',
              ...launch.arguments!.take(2),
              [init, launch.arguments!.last].join('\n')
            ];
      final bridge = await TerminalBridge.open(
          window: 871,
          terminal: bash ? 1 : 2,
          generation: 1,
          workspace: 'fixture',
          executable: exe,
          arguments: TerminalProfileLaunch.quoteWindowsArguments(args),
          environment: env,
          inject: true,
          cwd: cwd.path);
      final owner = TerminalViewController(bridge, launch: launch);
      Future<TerminalJson> read(int count) async {
        final clock = Stopwatch()..start();
        TerminalJson? result;
        while (!owner.closed && clock.elapsed < const Duration(seconds: 12)) {
          result = await owner.commands();
          if (result != null &&
              (result['commands'] as List).length >= count &&
              (result['active'] as TerminalJson?)?['input'] != null) {
            return result;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        fail(
            'Missing command $count exit=${owner.exit} error=${owner.error} data=$result');
      }

      try {
        final start = await read(0);
        expect(start['commands'], isEmpty);
        expect(start['cwdTrusted'], false);
        if (!bash) {
          expect(start['continuationPrompt'], 'More> ');
        }
        expect(start['cwd'], endsWith('space ; here'));
        expect(
            owner.send(
                bash ? 'false\r' : "Write-Error fixture -ErrorAction Ignore\r"),
            isTrue);
        final first = await read(1);
        final record = (first['commands'] as List).first as TerminalJson;
        expect(record['command'],
            bash ? 'false' : 'Write-Error fixture -ErrorAction Ignore');
        expect(
            record['trusted'],
            bash ||
                !RegExp(r'build 1[0-9]{4}', caseSensitive: false)
                    .hasMatch(Platform.operatingSystemVersion));
        expect(record['exit'], 1);
        expect(record['cwd'], start['cwd']);
        expect(record['cwdTrusted'], isFalse);
        expect(record['input'], isNotNull);
        expect(record['executed'], isNotNull);
        expect(record['end'], isNotNull);
        await expectLater(
            bridge.commands(start['content'] as int),
            throwsA(isA<TerminalFailure>()
                .having((e) => e.code, 'code', 'StaleCommands')));
        expect(
            owner.send(bash ? "echo 'one;two'\r" : "Write-Output 'one;two'\r"),
            isTrue);
        final second = await read(2);
        final next = (second['commands'] as List)[1] as TerminalJson;
        expect(next['command'], endsWith("'one;two'"));
        expect(next['exit'], 0);
        expect(owner.send('\r'), isTrue);
        final third = await read(3);
        final empty = (third['commands'] as List)[2] as TerminalJson;
        expect(empty['command'], anyOf('', isNull));
        expect(empty['exit'], isNull);
        expect(owner.send(bash ? "echo 'continued\r" : "Write-Output (\r"),
            isTrue);
        final clock = Stopwatch()..start();
        while (!owner.screen.visibleText.contains('More>') &&
            clock.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(owner.screen.visibleText, contains('More>'));
        expect(owner.send(bash ? "line'\r" : "'continued')\r"), isTrue);
        final fourth = await read(4);
        final multi = (fourth['commands'] as List)[3] as TerminalJson;
        expect(multi['command'], contains('\n'));
        expect(multi['exit'], 0);
        if (bash) expect(multi['spans'], isNotEmpty);
      } finally {
        await owner.close();
        expect(await owner.commands(), isNull);
        owner.dispose();
      }
    },
        skip: File(exe).existsSync() ? false : 'Shell unavailable',
        timeout: const Timeout(Duration(seconds: 75)));
  }
}
