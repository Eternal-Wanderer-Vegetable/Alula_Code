import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_defaults.dart';
import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/terminal/terminal_profile_detector.dart';
import 'package:alula_app/terminal/terminal_profile_probe.dart';
import 'package:flutter_test/flutter_test.dart';

const _win = ConfigurationDefaults(ConfigurationPlatform.windows);
const _profiles = 'terminal.integrated.profiles.windows';
const _default = 'terminal.integrated.defaultProfile.windows';
const _useWsl = 'terminal.integrated.useWslProfiles';
const _cmd = r'C:\Windows\System32\cmd.exe';
const _ps = r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';
const _wsl = r'C:\Windows\System32\wsl.exe';

class _Fixture implements TerminalProfileProbe {
  @override
  final environment = <String, String>{
    'WinDir': r'C:\Windows',
    'ProgramFiles': r'D:\Apps',
    'HomeDrive': 'C:',
    'USERPROFILE': r'F:\Home',
    'Path': r'.;;D:\Odd Git\cmd;D:\Tools'
  };
  final files = {_cmd, _ps};
  final dirs = <String, List<String>>{};
  final shells = <String>[];
  final distros = <String>[];
  int queries = 0;
  bool cancelled = false;
  Completer<List<String>>? pending;
  final started = Completer<void>();
  @override
  Future<List<String>> children(String path) async => dirs[path] ?? [];
  @override
  Future<bool> executable(String path) async {
    if (path.contains('denied')) throw const FileSystemException('denied');
    return files.contains(path);
  }

  @override
  Future<List<String>> unixShells() async => shells;
  @override
  Future<List<String>> distributions(Future<void> stop) async {
    queries++;
    if (!started.isCompleted) started.complete();
    if (pending != null) {
      unawaited(stop.then((_) {
        cancelled = true;
      }));
      return pending!.future;
    }
    return distros;
  }
}

extension on ShellDiscovery {
  DetectedShell named(String name) =>
      profiles.singleWhere((p) => p.name == name);
}

void main() {
  late _Fixture io;
  late TerminalProfileDetector detector;
  setUp(() {
    io = _Fixture();
    detector = TerminalProfileDetector(probe: io);
  });
  const standard = ConfigurationLayers(defaults: _win);

  test(
      'parity-ter-07-detect sources prefer stable by version, then preview and legacy',
      () async {
    const stable = r'D:\Apps\PowerShell\10\pwsh.exe';
    const preview = r'D:\Apps\PowerShell\11-preview\pwsh.exe';
    const seven = r'D:\Apps\PowerShell\7\pwsh.exe';
    io.dirs[r'D:\Apps\PowerShell'] = ['7', '10', '11-preview', '12', 'bad'];
    io.files.addAll([
      stable,
      seven,
      preview,
      r'D:\Odd Git\cmd\git.exe',
      r'D:\Odd Git\bin\bash.exe'
    ]);
    final first = await detector.detect(standard);
    expect(first.selected?.path, stable);
    expect(first.named('Git Bash').path, r'D:\Odd Git\bin\bash.exe');
    expect(first.named('Git Bash').settings['args'], ['--login', '-i']);
    expect(first.named('Command Prompt').path, _cmd);
    io.files.removeAll([stable, seven]);
    expect((await detector.detect(standard)).selected?.path, preview);
    io.files.remove(preview);
    expect((await detector.detect(standard)).selected?.path, _ps);
    io.files.remove(_ps);
    expect((await detector.detect(standard)).selected?.path, _cmd);
    io.files.clear();
    expect((await detector.detect(standard)).selected, isNull);
  });

  test(
      'parity-ter-07-detect P07 overlays, trust and disabled entries leave settings intact',
      () async {
    const value = r'D:\Tools\new 🐚.exe';
    io.files.add(value);
    final user = <String, Object?>{
      _profiles: {
        'New': {
          'path': ['', r'D:\denied', r'${env:missing}\cmd.exe', 'new 🐚']
        },
        'Bad': {'source': 'unknown'},
        'Broken': {'path': 'relative/path'},
        'Windows PowerShell': null
      },
      _default: 'New',
      'terminal.integrated.defaultProfile.linux': 'fish',
    };
    final before = jsonEncode(user);
    ConfigurationLayers layers(bool trusted) => ConfigurationLayers(
            defaults: _win,
            user: user,
            workspaceTrusted: trusted,
            workspace: const {
              _profiles: {'New': null, 'PowerShell': null},
              _default: 'New'
            },
            folder: const {
              _profiles: {'Command Prompt': null}
            });
    final local = await detector.detect(layers(false));
    expect(local.selected?.path, value);
    expect(local.selected?.fromPath, isTrue);
    expect(local.unavailable, containsAll(['Bad', 'Broken']));
    expect(local.profiles.map((p) => p.name),
        isNot(contains('Windows PowerShell')));
    final trusted = await detector.detect(layers(true));
    expect(trusted.selected?.path, _cmd);
    expect(trusted.fellBack, isTrue);
    expect(trusted.profiles.map((p) => p.name), ['Command Prompt']);
    io.files.remove(value);
    expect((await detector.detect(layers(false))).fellBack, isTrue);
    io.files.add(value);
    expect((await detector.detect(layers(false))).selected?.name, 'New');
    expect(jsonEncode(user), before);
    expect(() => local.named('New').settings['path'] = 'later',
        throwsUnsupportedError);
  });

  test(
      'parity-ter-07-detect unsafe executable and required script never silently win',
      () async {
    const cygwin = r'C:\cygwin\bin\bash.exe';
    const script = r'C:\cmder\vendor\bin\vscode_init.cmd';
    io.files.addAll([cygwin, script, r'C:\msys64\usr\bin\bash.exe']);
    const layers =
        ConfigurationLayers(defaults: _win, user: {_default: 'Cmder'});
    final result = await detector.detect(layers);
    expect(result.named('Cygwin').warning, contains(cygwin));
    expect(
        result.named('bash (MSYS2)').unsafePath, r'C:\msys64\usr\bin\bash.exe');
    expect(result.named('Cmder').path, _cmd);
    expect(result.named('Cmder').warning, contains(script));
    expect(result.selected?.path, _ps);
    io.files.remove(script);
    expect((await detector.detect(layers)).profiles.map((p) => p.name),
        isNot(contains('Cmder')));
    io.environment['CMDER_ROOT'] = r'C:\cmder';
    io.files.add(script);
    expect((await detector.detect(layers)).named('Cmder').warning, isNull);
  });

  test('parity-ter-07-detect WSL filtering, duplicate names, override, opt out',
      () async {
    io.files.add(_wsl);
    io.distros.addAll(
        ['Debian', 'Ubuntu', 'Ubuntu', 'docker-desktop-data', '', 'Lab']);
    const layers = ConfigurationLayers(defaults: _win, user: {
      _profiles: {
        'Debian (WSL)': null,
        'Lab (WSL)': {'path': _cmd}
      },
      _default: 'Ubuntu (WSL)'
    });
    final result = await detector.detect(layers);
    expect(result.selected?.settings['args'], ['-d', 'Ubuntu']);
    expect(result.named('Lab (WSL)').path, _cmd);
    expect(result.profiles.where((p) => p.origin == ShellOrigin.wsl),
        hasLength(1));
    await detector.detect(
        const ConfigurationLayers(defaults: _win, user: {_useWsl: false}));
    expect(io.queries, 1);
  });

  for (final action in ['cancel', 'timeout', 'replace']) {
    test('parity-ter-07-detect $action and rediscover while old IO is pending',
        () async {
      io.files.add(_wsl);
      final blocked = io.pending = Completer<List<String>>();
      final first = detector.detect(standard,
          timeout: Duration(milliseconds: action == 'timeout' ? 150 : 4000));
      await io.started.future.timeout(const Duration(seconds: 2));
      io.pending = null;
      if (action == 'cancel') detector.cancel();
      if (action == 'timeout') {
        expect((await first).state, DetectionState.timedOut);
      }
      final second = await detector.detect(const ConfigurationLayers(
          defaults: _win, user: {_default: 'Command Prompt'}));
      if (action != 'timeout') {
        expect((await first).state, DetectionState.cancelled);
      }
      expect(io.cancelled, isTrue);
      blocked.complete(['Stale']);
      await Future<void>.delayed(Duration.zero);
      expect(second.selected?.path, _cmd);
      expect(
          second.profiles.map((e) => e.name), isNot(contains('Stale (WSL)')));
      expect((await detector.detect(standard)).selected?.path, _ps);
    });
  }

  test(
      'parity-ter-07-detect simulated unix shells, comments and platform defaults',
      () async {
    io.environment.addAll({'PATH': '/bin:/opt/bin', 'SHELL': '/bin/zsh'});
    io.files.addAll(['/bin/zsh', '/opt/bin/zsh', '/lab/zsh', '/bin/bash']);
    io.shells.addAll([
      '# comment',
      '/bin/zsh',
      '/opt/bin/zsh # second',
      '/lab/zsh',
      '/nope'
    ]);
    const settings = {
      'terminal.integrated.defaultProfile.linux': 'bash',
      'terminal.integrated.profiles.linux': {'zsh (2)': null}
    };
    final mac = await detector.detect(const ConfigurationLayers(
        defaults: ConfigurationDefaults(ConfigurationPlatform.macOS),
        user: settings));
    expect(mac.selected?.path, '/bin/zsh');
    expect(mac.selected?.settings['args'], ['-l']);
    expect(mac.named('zsh (2)').path, '/opt/bin/zsh');
    expect(mac.named('zsh (3)').path, '/lab/zsh');
    final linux = await detector.detect(const ConfigurationLayers(
        defaults: ConfigurationDefaults(ConfigurationPlatform.linux),
        user: settings));
    expect(linux.selected?.path, '/bin/bash');
    expect(linux.profiles.map((p) => p.name), isNot(contains('zsh (2)')));
    expect(linux.selected?.settings['args'], isNull);
  });

  test('parity-ter-07-detect candidate and path caps, retry after overflow',
      () async {
    final result =
        await detector.detect(ConfigurationLayers(defaults: _win, user: {
      _profiles: {
        'Too long': {
          'path': [...List.filled(64, ''), _cmd]
        },
        for (var i = 0; i < 300; i++) 'Alias $i': {'path': _cmd},
        'Windows PowerShell': null,
      }
    }));
    expect(result.limited, isTrue);
    expect(result.profiles.length, lessThanOrEqualTo(256));
    expect(result.unavailable, contains('Too long'));
    expect(result.profiles.map((p) => p.name),
        isNot(contains('Windows PowerShell')));
    expect((await detector.detect(standard)).limited, isFalse);
  });

  test(
      'parity-ter-07-detect no accidental default with only unsafe or arbitrary commands',
      () async {
    io.files.add(r'C:\cygwin64\bin\bash.exe');
    final result =
        await detector.detect(const ConfigurationLayers(defaults: _win, user: {
      _profiles: {
        'PowerShell': null,
        'Windows PowerShell': null,
        'Command Prompt': null,
        'Custom': {
          'path': _cmd,
          'args': ['/c', 'echo hello']
        },
      },
      _default: 'Cygwin'
    }));
    expect(
        result.profiles.map((p) => p.name), containsAll(['Cygwin', 'Custom']));
    expect(result.selected, isNull);
  });

  test(
      'parity-ter-07-detect desktop real Windows candidates and non-standard file',
      () async {
    final temp = await Directory.systemTemp.createTemp('alula shell 🐚');
    addTearDown(() => temp.delete(recursive: true));
    final custom = File('${temp.path}\\Odd Shell.exe');
    await custom.writeAsString('discovery never executes this file');
    final live = TerminalProfileDetector();
    final layers = ConfigurationLayers(user: {
      _useWsl: false,
      _default: 'Odd',
      _profiles: {
        'Odd': {
          'path': ['${custom.path}.missing', custom.path]
        }
      }
    });
    final result = await live.detect(layers);
    expect(result.selected?.path, custom.path);
    expect(result.named('Command Prompt').path.toLowerCase(),
        endsWith(r'\cmd.exe'));
    expect(
        await File(result.named('Windows PowerShell').path).exists(), isTrue);
    await custom.delete();
    final after = await live.detect(layers);
    expect(after.fellBack, isTrue);
    expect(after.selected, isNotNull);
    expect(after.unavailable, contains('Odd'));
  }, skip: !Platform.isWindows);
}
