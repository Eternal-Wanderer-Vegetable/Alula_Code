// Alternate Windows entry point. Run first, second, then restart against a
// fresh private test home as described in parity-ter-16-history.md.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alula_app/terminal/terminal_history.dart';
import 'package:alula_app/terminal/terminal_panel.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/desktop_window.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

const _ps = r'''
function Osc($body){ [Console]::Write(([char]27).ToString()+']633;'+$body+[char]7) }
$null=[Console]::ReadLine()
Osc 'P;Cwd=/one'
Osc 'A'
Osc 'B'
[Console]::WriteLine('echo one')
Osc 'E;echo one'
Osc 'C'
Osc 'D;0'
[Console]::WriteLine('READY-ONE')
$null=[Console]::ReadLine()
''';
const _bash = r'''
read -r ignored
printf '\033]633;P;Cwd=/two\007\033]633;A\007\033]633;B\007echo two\n'
printf '\033]633;E;echo two\007\033]633;C\007\033]633;D;0\007READY-TWO\n'
read -r ignored
''';

Future<void> _waitFor(bool Function() done, String stage) async {
  final clock = Stopwatch()..start();
  while (!done()) {
    if (clock.elapsed > const Duration(seconds: 45)) {
      throw TimeoutException(stage);
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final dir = env['ALULA_TERMINAL_HISTORY_HOME'];
  final role = env['ALULA_TERMINAL_HISTORY_ROLE'];
  if (!Platform.isWindows ||
      dir == null ||
      !p.isAbsolute(dir) ||
      !p.basename(dir).startsWith('ter16-') ||
      env['HOME'] != dir ||
      env['USERPROFILE'] != dir ||
      env['APPDATA'] != p.join(dir, 'appdata') ||
      !const ['first', 'second', 'restart'].contains(role)) {
    exit(2);
  }
  final output = File(p.join(dir, '$role.json'));
  final report = <String, Object?>{'pid': pid, 'role': role};
  FlutterError.onError = (details) {
    report['flutterError'] = details.exceptionAsString();
  };
  final second = role == 'second';
  final restart = role == 'restart';
  final name = second ? 'two' : 'one';
  final root = Directory(p.join(dir, name))..createSync();
  final home = UserDataProfile.currentDefault();
  final store = UserDataProfileStore(home);
  final session = p.join(dir, '$name-session.json');
  TerminalPanelModel? panel;
  try {
    final key = workspaceProfileKey(root.path, workspaceFile: false);
    if (second) {
      final other =
          await store.save(name: 'Other', icon: UserDataProfile.defaultIcon);
      await store.setWorkspaceProfile(key, other.id);
    }
    final profiles =
        await WindowUserDataProfiles.load(store, session, workspace: key);
    report['profile'] = profiles.current.name;
    report['root'] = name;
    if (profiles.current.isDefault == second) throw StateError('profile');
    final source =
        terminalShellSource('pwsh', windows: true, environment: env)!;
    final native = File(source.path);
    if (role == 'first') {
      native.createSync(exclusive: true, recursive: true);
      native.writeAsStringSync('native-entry\n');
    }
    final settings = File(profiles.current.settingsPath);
    settings.parent.createSync(recursive: true);
    settings.writeAsStringSync(jsonEncode({
      terminalHistorySetting: second ? 10 : 20,
      'terminal.integrated.useWslProfiles': false,
      'terminal.integrated.defaultProfile.windows': 'Fixture',
      'terminal.integrated.profiles.windows': {
        'Fixture': {
          'cwd': root.path,
          'path': second
              ? p.join(env['ProgramFiles']!, r'Git\bin\bash.exe')
              : p.join(env['SystemRoot']!,
                  r'System32\WindowsPowerShell\v1.0\powershell.exe'),
          'args': second
              ? ['--noprofile', '--norc', '-c', _bash]
              : [
                  '-NoProfile',
                  '-NoLogo',
                  '-NonInteractive',
                  '-EncodedCommand',
                  base64Encode(
                      Uint16List.fromList(_ps.codeUnits).buffer.asUint8List())
                ]
        }
      }
    }));
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
        const WindowOptions(
            title: 'Alula history probe', size: Size(1040, 720)), () async {
      await windowManager.show();
    });
    final ready = Completer<void>();
    late CommandService commands;
    runApp(MaterialApp(
        home: WorkbenchPage(
            autoFolder: root.path,
            windowControls: true,
            sessionStore: SessionStore(path: session),
            layoutStore: LayoutStore(path: '$session.layout'),
            recentHistoryPath: p.join(home.location, 'recent.json'),
            windowProfiles: profiles,
            keybindingsStore: KeybindingsStore(profile: profiles.current),
            workspaceTrustStore:
                WorkspaceTrustStore(applicationDataDirectory: home.location),
            onCommandServiceReady: (value) => commands = value,
            onTerminalPanelReady: (value) {
              panel = value;
              if (!ready.isCompleted) ready.complete();
            })));
    await ready.future.timeout(const Duration(seconds: 15));
    await WidgetsBinding.instance.endOfFrame;
    final model = panel!;
    final history = model.history!;
    report['limit'] = history.limit;
    if (history.limit != (second ? 10 : 20)) throw StateError('settings');
    Future<void> check(
        String tag, TerminalHistorySession view, List<String> expected,
        {bool dirs = false}) async {
      final rows = await view.entries(directories: dirs);
      final actual = [for (final e in rows) '${e.source.name} ${e.value}'];
      report[tag] = actual;
      if (jsonEncode(actual) != jsonEncode(expected)) throw StateError(tag);
    }

    if (!restart) {
      final status = await commands.execute(newTerminalCommand);
      if (status != CommandExecutionStatus.executed || model.active == null) {
        throw StateError('launch $status');
      }
      final item = model.active!;
      report['shellPid'] = item.pid;
      report['shell'] = item.shellType;
      if (item.shellType != (second ? 'bash' : 'pwsh')) {
        throw StateError('shell');
      }
      item.controller.send('\r');
      await _waitFor(
          () => item.controller.screen.visibleText
              .contains(second ? 'READY-TWO' : 'READY-ONE'),
          'terminal');
      await check('own', item.controller.history!,
          ['current echo $name', if (!second) 'native native-entry']);
      if (!second) {
        File(p.join(dir, 'first.ready')).createSync(exclusive: true);
        await _waitFor(() => File(p.join(dir, 'second.ready')).existsSync(),
            'other window');
      }
    }
    await check('powershell', history.session('pwsh'),
        ['previous echo one', 'native native-entry']);
    await check('bash', history.session('bash'), ['previous echo two']);
    await check('directories', history.session('pwsh'),
        ['previous /two', 'previous /one'],
        dirs: true);
    if (native.readAsStringSync() != 'native-entry\n') {
      throw StateError('native file modified');
    }
    if (second) {
      File(p.join(dir, 'second.ready')).createSync(exclusive: true);
    }
  } catch (error, stack) {
    report['error'] = '$error\n$stack';
  } finally {
    await panel?.shutdown();
    output.writeAsStringSync(jsonEncode(report), flush: true);
  }
  exit(report.containsKey('error') || report.containsKey('flutterError')
      ? 1
      : 0);
}
