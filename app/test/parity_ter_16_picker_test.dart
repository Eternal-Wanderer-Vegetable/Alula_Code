import 'dart:io';
import 'dart:convert';

import 'package:alula_app/terminal/terminal_history.dart';
import 'package:alula_app/terminal/terminal_keys.dart';
import 'package:alula_app/terminal/terminal_recent.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

void main() {
  group('parity-ter-16-picker', () {
    test('raw labels, controls, UTF-16 and submitted bytes', () {
      const text = 'echo   👩‍💻\r\nprintf é';
      final item = TerminalRecentItem(
          const TerminalHistoryEntry(text, TerminalHistorySource.native));
      expect(item.label, 'echo⋯👩‍💻⏎printf é');
      expect(item.raw, text);
      expect(item.matches('ECHO', fuzzy: false), isTrue);
      expect(item.matches('epf', fuzzy: false), isFalse);
      expect(item.matches('EPF', fuzzy: true), isTrue);
      expect(item.matches('👩💻', fuzzy: true), isTrue);
      expect(terminalRecentInput(text, execute: true, bracketed: true),
          'echo   👩‍💻\rprintf é\r');
      expect(terminalRecentInput(text, execute: false, bracketed: true),
          '\x1b[200~echo   👩‍💻\nprintf é\x1b[201~');
      for (final bad in [text, 'x\ry', 'x\ty', 'x\x1b[201~', 'x\u202e']) {
        expect(
            terminalRecentInput(bad, execute: false, bracketed: false), isNull);
      }
      expect(
          terminalRecentInput('echo \x1b[201~', execute: true, bracketed: true),
          isNull);
      expect(
          terminalRecentInput('one', execute: false, bracketed: false), 'one');
    });
    test('shell-specific cd quoting', () {
      String? cd(String path, String type) =>
          terminalDirectoryCommand(path, type, windows: true);
      const raw = r"C:\A & B's [📁] $x";
      expect(cd(raw, 'pwsh'), r"cd -LiteralPath 'C:\A & B''s [📁] $x'");
      expect(cd(raw, 'cmd'), 'cd /d "$raw"');
      expect(cd(raw, 'bash'), r"cd 'C:/A & B'\''s [📁] $x'");
      expect(cd(r'C:\%USERPROFILE%', 'cmd'), isNull);
      expect(cd(r"C:\smart’quote", 'pwsh'), isNull);
      expect(cd("C:\\a\nexit", 'pwsh'), isNull);
      expect(cd(raw, 'unknown'), isNull);
      expect(cd('relative', 'pwsh'), isNull);
      expect(terminalDirectoryCommand("/a'b", 'fish', windows: false),
          r"cd '/a\'b'");
    });
    test('PowerShell and Git Bash reach the exact temporary directory',
        () async {
      final root = Directory.systemTemp.createTempSync('ter16-picker-');
      addTearDown(() => root.deleteSync(recursive: true));
      final dir = Directory(p.join(root.path, r"A & B's [4] $x"))..createSync();
      final ps = terminalDirectoryCommand(dir.path, 'pwsh', windows: true)!;
      final result = await Process.run('powershell.exe', [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "$ps\n[Console]::Write([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((Get-Location).Path)))"
      ]);
      expect(result.exitCode, 0);
      expect(utf8.decode(base64Decode(result.stdout as String)), dir.path);
      final bash =
          p.join(Platform.environment['ProgramFiles']!, r'Git\bin\bash.exe');
      if (File(bash).existsSync()) {
        final line = terminalDirectoryCommand(dir.path, 'bash', windows: true)!;
        final output = await Process.run(
            bash, ['--noprofile', '--norc', '-c', "$line && pwd -W"],
            environment: {'HOME': root.path, 'BASH_ENV': '', 'HISTFILE': ''});
        expect(output.exitCode, 0);
        expect(p.equals((output.stdout as String).trim(), dir.path), isTrue);
      }
    }, skip: !Platform.isWindows);

    test('default bindings and accessibility alternatives', () {
      for (final platform in [
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS
      ]) {
        final bindings = KeybindingSet.terminalDefaultsFor(platform)
            .where((e) => terminalRecentCommands.containsKey(e.$2.commandId));
        final mod = platform == TargetPlatform.macOS ? 'cmd' : 'ctrl';
        expect(bindings.map((e) => e.$1), ['$mod+g', 'ctrl+alt+r', '$mod+r']);
        expect(bindings.last.$2.when, contains('accessibilityModeEnabled'));
      }
    });
    test('active command, output metadata, fresh source and workspace pins',
        () async {
      final root = Directory.systemTemp.createTempSync('ter16-picker-');
      addTearDown(() => root.deleteSync(recursive: true));
      final history = TerminalHistory(
          path: p.join(root.path, 'owner.json'),
          setting: () => 10,
          environment: {'HOME': root.path});
      final file = File(p.join(root.path, '.python_history'))
        ..writeAsStringSync('same\nnative\n');
      final session = history.session('python');
      session.record([
        {'command': 'same'},
        {'command': 'running'}
      ]);
      final rows = await terminalRecentItems(
          session,
          {
            'active': {
              'command': 'running',
              'executed': [0, 7]
            },
            'commands': [
              {
                'command': 'same',
                'prompt': [0, 1],
                'executed': [0, 3],
                'end': [0, 6],
                'exit': -1,
                'cwd': '/home'
              }
            ]
          },
          directories: false);
      expect(rows.map((r) => r.raw), ['running', 'same', 'native']);
      expect(rows.first.executing, isTrue);
      expect(rows[1].description, '/home · 失败');
      expect(rows[1].hasOutput, isTrue);
      expect((rows[1].first, rows[1].last), (1, 2));
      const scope = '1234567890123456';
      expect(await history.setRecentPin(scope, rows.last.pin, true), isTrue);
      expect(await history.recentPins(scope), [rows.last.pin]);
      expect(await history.recentPins('aaaaaaaaaaaaaaaa'), isEmpty);
      expect(await history.setRecentPin(scope, rows.last.pin, false), isTrue);
      expect(await history.recentPins(scope), isEmpty);
      file.writeAsStringSync('changed');
      expect(
          (await session.entries(refreshNative: true)).last.value, 'changed');
    });
  });
}
