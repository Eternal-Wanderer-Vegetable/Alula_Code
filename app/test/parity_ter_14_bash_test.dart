import 'dart:convert';
import 'dart:io';

import 'package:alula_app/terminal/terminal_environment.dart';
import 'package:alula_app/terminal/terminal_integration.dart';
import 'package:alula_app/terminal/terminal_profile_probe.dart';
import 'package:alula_app/terminal/terminal_shell_scripts.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _asset = 'assets/shell_integration/shellIntegration-bash.sh';
final _bash = Platform.isWindows
    ? p.join(Platform.environment['ProgramFiles']!, r'Git\bin\bash.exe')
    : '/bin/bash';

class _Probe implements TerminalProfileProbe {
  _Probe(this.environment);
  @override
  final Map<String, String> environment;
  @override
  Future<bool> executable(String path) async => path == _bash;
  @override
  Future<List<String>> children(String path) async => [];
  @override
  Future<List<String>> distributions(Future<void> cancelled) async => [];
  @override
  Future<List<String>> unixShells() async => [];
}

void main() {
  late Directory home;
  late File script;
  late Map<String, String> environment;
  late TerminalShellScripts scripts;
  setUp(() {
    home = Directory.systemTemp.createTempSync('alula bash space ');
    addTearDown(() => home.delete(recursive: true));
    script = File(p.join(home.path, _asset));
    script.parent.createSync(recursive: true);
    File(_asset).copySync(script.path);
    scripts = TerminalShellScripts(assetRoot: home);
    environment = {
      for (final entry in Platform.environment.entries)
        if (const {
          'PATH',
          'SYSTEMROOT',
          'TEMP',
          'TMP',
          'WINDIR',
          'COMSPEC',
          'SYSTEMDRIVE',
          'PROGRAMFILES',
          'PROGRAMFILES(X86)'
        }.contains(entry.key.toUpperCase()))
          entry.key: entry.value,
      'HOME': home.path.replaceAll(r'\', '/'),
      'USERPROFILE': home.path,
      'TERM': 'xterm-256color',
      'HISTFILE': '/dev/null',
      'HISTCONTROL': 'ignoredups',
      'FIXTURE': script.path.replaceAll(r'\', '/'),
    };
  });

  Future<IntegrationLaunch> prepare(List<String> args, {bool enabled = true}) =>
      scripts.prepare(
          IntegrationLaunch.resolve(
              windows: Platform.isWindows,
              executable: _bash,
              argv: args,
              enabled: enabled,
              strict: false,
              timeout: -1),
          environment);

  test(
      'parity-ter-14-bash missing, modified, disabled and noninteractive retain original arguments',
      () async {
    expect((await prepare(['-c', 'false'])).mode, IntegrationMode.arguments);
    expect(
        (await prepare(['-l'], enabled: false)).mode, IntegrationMode.disabled);
    script.writeAsStringSync('exit 8\n');
    expect((await prepare(['-l'])).mode, IntegrationMode.manual);
    script.deleteSync();
    expect((await prepare(['--login', '-i'])).arguments, isNull);
    expect(environment.containsKey('VSCODE_SHELL_LOGIN'), isFalse);
    expect(environment.containsKey('VSCODE_NONCE'), isFalse);
  });

  final skip = File(_bash).existsSync() ? false : 'Bash unavailable';
  for (final mode in ['login', 'rc', 'manual', 'both']) {
    test('parity-ter-14-bash $mode real hooks and raw OSC', () async {
      final login = mode == 'login';
      final manual = mode == 'manual' || mode == 'both';
      final sources = <File, String>{
        for (final file in [
          '.bashrc',
          '.bash_profile',
          '.bash_login',
          '.profile'
        ])
          File(p.join(home.path, file)): [
            'echo START$file',
            "PS1='Prompt# '",
            if (mode == 'both')
              r'''PROMPT_COMMAND=('echo HOOK:$?' 'echo SECOND')'''
            else
              r'''PROMPT_COMMAND='echo HOOK:$?' ''',
            if (manual) r'source "$FIXTURE"',
            if (manual) r'source "$FIXTURE"',
            ''
          ].join('\n'),
      };
      sources.forEach((f, body) => f.writeAsStringSync(body));
      final plan = await prepare(login ? ['--login', '-i'] : [],
          enabled: mode != 'manual');
      expect(plan.injected, mode != 'manual');
      if (plan.injected) environment['VSCODE_INJECTION'] = '1';
      final proc = await Process.start(_bash, [...?plan.arguments, '-i'],
          workingDirectory: home.path,
          environment: environment,
          includeParentEnvironment: false);
      try {
        final stdout = proc.stdout
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        final stderr = proc.stderr
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        proc.stdin.write('false\ntrue\nexit 17\n');
        await proc.stdin.close();
        expect(await proc.exitCode.timeout(const Duration(seconds: 15)), 17);
        final output = await stdout;
        final prompt = await stderr;
        final markers = RegExp('\x1b\\]633;([^\x07]*)\x07');
        List<String> pick(String text) =>
            markers.allMatches(text).map((m) => m[1]!).toList();
        expect(pick(output).where((body) => !body.startsWith('P;')),
            ['E;false;', 'C', 'D;1', 'E;true;', 'C', 'D;0', 'E;exit 17;', 'C']);
        expect(
            pick(output).where((body) =>
                body.startsWith('P;Cwd=') &&
                body.contains('alula bash space ')),
            hasLength(3));
        expect(
            pick(output)
                .where((body) => body == 'P;HasRichCommandDetection=True'),
            hasLength(1));
        expect(pick(prompt), ['A', 'B', 'A', 'B', 'A', 'B']);
        expect('Prompt# '.allMatches(prompt), hasLength(3));
        expect(RegExp(r'START\.\w+').allMatches(output).map((m) => m[0]),
            [login ? 'START.bash_profile' : 'START.bashrc']);
        expect(RegExp(r'HOOK:\d+').allMatches(output).map((m) => m[0]),
            ['HOOK:0', 'HOOK:1', 'HOOK:0']);
        if (mode == 'both') expect('SECOND'.allMatches(output), hasLength(3));
        sources.forEach((file, body) => expect(file.readAsStringSync(), body));
      } finally {
        proc.kill();
      }
    }, skip: skip);
  }
  if (!Platform.isWindows) return;
  test('parity-ter-14-bash Windows ConPTY init file and authenticated input',
      () async {
    for (final login in [false, true]) {
      final startup =
          File(p.join(home.path, login ? '.bash_profile' : '.bashrc'));
      startup.writeAsStringSync(r'''
if [[ -n "${VSCODE_NONCE:-}" || -n "${VSCODE_INJECTION:-}" ]]; then exit 77; fi
PS1='Ready# '
echo INIT-OK
''');
      final plan = await TerminalLaunchContext(
          window: 867,
          profileId: 'test',
          workspace: 'integration',
          userHome: home.path,
          probe: _Probe(environment),
          configuration: WorkspaceConfiguration(
              roots: const WorkspaceRoots.empty(),
              workspaceTrusted: true,
              user: {
                'terminal.integrated.profiles.windows': {
                  'test': {
                    'path': _bash,
                    'args': login ? ['--login', '-i'] : []
                  }
                },
                'terminal.integrated.defaultProfile.windows': 'test',
                'terminal.integrated.useWslProfiles': false,
              })).resolve(scripts: scripts);
      expect(plan.integration.injected, isTrue);
      expect(plan.environment['VSCODE_SHELL_LOGIN'], login ? '1' : null);
      final bridge = await plan.open(
          terminal: 1, generation: login ? 2 : 1, isCurrent: () => true);
      final owner = TerminalViewController(bridge, launch: plan.integration);
      Future<void> wait(String label, bool Function() ready) async {
        final clock = Stopwatch()..start();
        while (!ready()) {
          if (owner.closed || clock.elapsed > const Duration(seconds: 12)) {
            fail(
                'Bash $label login=$login exit=${owner.exit} error=${owner.error} protocol=${owner.screen.integration.protocol}');
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      try {
        await wait(
            'startup',
            () =>
                owner.screen.visibleText.contains('INIT-OK') &&
                owner.screen.rows.any((row) => row.text.contains('Ready# ')));
        expect(owner.screen.integration.rich, isTrue);
        expect(owner.screen.integration.cwd, isFalse);
        expect(owner.send('read answer\r'), isTrue);
        await wait('command', () => owner.screen.integration.line == true);
        owner.send('done\r');
        owner.send('echo RESULT-\$answer\r');
        await wait(
            'result', () => owner.screen.visibleText.contains('RESULT-done'));
      } finally {
        await owner.close();
        owner.dispose();
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(seconds: 60)));
}
