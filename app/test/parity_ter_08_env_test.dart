import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_environment.dart';
import 'package:alula_app/terminal/terminal_profile_probe.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final _os = Platform.isWindows
    ? 'windows'
    : Platform.isMacOS
        ? 'osx'
        : 'linux';
final _env = 'terminal.integrated.env.$_os';
final _profiles = 'terminal.integrated.profiles.$_os';
final _default = 'terminal.integrated.defaultProfile.$_os';
const _cwd = 'terminal.integrated.cwd';
const _wsl = 'terminal.integrated.useWslProfiles';
const _inherit = 'terminal.integrated.inheritEnv';
const _raw = '\uFEFF中文 👩🏾‍💻e\u0301\r\nX=Y';

class _Probe implements TerminalProfileProbe {
  @override
  Map<String, String> get environment =>
      const {'BASE': 'process', 'ALULA_DROP': 'remove'};
  @override
  Future<bool> executable(String path) async =>
      path == Platform.resolvedExecutable;
  @override
  Future<List<String>> children(String path) async => [];
  @override
  Future<List<String>> distributions(Future<void> cancelled) async => [];
  @override
  Future<List<String>> unixShells() async => [];
}

TypeMatcher<TerminalLaunchException> _failure(TerminalLaunchIssue code) =>
    isA<TerminalLaunchException>().having((e) => e.issue, 'issue', code);

Future<String> _screen(TerminalBridge term) async {
  final watch = Stopwatch()..start();
  final output = StringBuffer();
  try {
    while (watch.elapsed < const Duration(seconds: 20)) {
      final event = await term.read();
      if (event == null) continue;
      if (event.kind == 'exit') return output.toString();
      if (event.kind == 'data') {
        for (final row in event.changedRows) {
          output.writeln(row['text']);
        }
        await term.acknowledge(event);
      }
    }
    fail('PTY exit timeout');
  } finally {
    await term.release();
  }
}

void main() {
  late Directory home;
  late String left, right, child;
  setUp(() {
    home = Directory.systemTemp.createTempSync('alula ter08 中文 ');
    left = p.join(home.path, 'left', 'same');
    right = p.join(home.path, 'right', 'same');
    child = p.join(right, '工作 区');
    Directory(left).createSync(recursive: true);
    Directory(child).createSync(recursive: true);
    addTearDown(() => home.delete(recursive: true));
  });

  TerminalLaunchContext context(
      {bool trusted = true,
      String profile = 'one',
      bool empty = false,
      Map<String, Object?> user = const {},
      Map<String, Object?> workspace = const {},
      Map<String, Object?> folder = const {}}) {
    final roots = empty
        ? const WorkspaceRoots.empty()
        : WorkspaceRoots.untitled([left, right]);
    return TerminalLaunchContext(
        window: 3,
        profileId: profile,
        workspace: 'multi',
        configuration: WorkspaceConfiguration(
            roots: roots,
            workspaceTrusted: trusted,
            user: {
              _profiles: {
                'fixture': {
                  'path': Platform.resolvedExecutable,
                  'args': [
                    r'${workspaceFolder}',
                    r'${fileBasename}',
                    r'${userHome}',
                    r'${config:editor.tabSize}'
                  ],
                  'env': {'LAYER': profile, 'DROP': null}
                }
              },
              _default: 'fixture',
              _wsl: false,
              'editor.tabSize': 7,
              ...user,
            },
            workspace: workspace,
            folders: {right: folder}),
        probe: _Probe(),
        userHome: home.path,
        resourceUri: empty ? null : localFileUri(p.join(right, 'a b.txt')),
        shellEnvironment: const {
          'BASE': 'shell',
          'DROP': 'x',
          'ELECTRON_RUN_AS_NODE': '1',
          'VSCODE_TEST': 'x',
          'VSCODE_IPC_HOOK_CLI': 'kept',
          'SNAP': '1',
          'LANG': 'old'
        },
        version: 'fixture',
        locale: 'zh-cn');
  }

  test(
      'parity-ter-08-env exact root, overrides, arguments, deletions and locale',
      () async {
    final input = {'LAYER': 'request', 'KEEP': '', 'BOM': _raw};
    final plan = await context(workspace: {
      _env: {'LAYER': 'workspace', 'WS': r'${env:BASE}'}
    }, folder: {
      _cwd: '工作 区',
      _env: {'ILLEGAL': 'folder'}
    }).resolve(environment: input);
    expect(plan.cwd, child);
    expect(plan.window, 3);
    expect(plan.argv, [right, 'a b.txt', home.path, '7']);
    expect(plan.arguments, contains('"$right"'));
    expect(plan.environment, {
      'BASE': 'shell',
      'LANG': 'zh_CN.UTF-8',
      'VSCODE_IPC_HOOK_CLI': 'kept',
      'WS': 'shell',
      'TERM_PROGRAM': 'vscode',
      'TERM_PROGRAM_VERSION': 'fixture',
      'COLORTERM': 'truecolor',
      ...input
    });
    expect(plan.issues, isEmpty);
    expect(plan.toString(), isNot(contains(home.path)));
    expect(() => plan.environment['X'] = 'x', throwsUnsupportedError);
  });

  test(
      'parity-ter-08-env empty window, profile and trust change use fresh P07 values',
      () async {
    final empty =
        await context(empty: true, user: {_cwd: 'relative'}).resolve();
    expect(empty.cwd, home.path);
    final workspace = {
      _cwd: '工作 区',
      _env: {'EXTRA': 'workspace', 'USER': 'workspace'},
      _profiles: {
        'fixture': {
          'env': {'LAYER': 'workspace'}
        }
      }
    };
    final user = {
      _env: {'USER': 'user'},
      _inherit: false,
      'terminal.integrated.detectLocale': 'off'
    };
    final trusted = await context(user: user, workspace: workspace).resolve();
    expect(trusted.cwd, child);
    expect(trusted.environment['EXTRA'], 'workspace');
    expect(trusted.environment['LAYER'], 'workspace');
    final untrusted = await context(
            user: user, workspace: workspace, trusted: false, profile: 'two')
        .resolve();
    expect(untrusted.cwd, right);
    expect(untrusted.environment['LAYER'], 'two');
    expect(untrusted.environment['USER'], 'user');
    expect(untrusted.environment['BASE'], 'process');
    expect(untrusted.environment, isNot(contains('LANG')));
    expect(untrusted.environment, isNot(contains('EXTRA')));
    expect(trusted.environment['USER'], 'workspace');
    expect(
        (await context(workspace: workspace)
                .resolve(ignoreConfigurationCwd: true))
            .cwd,
        right);
    expect((await context().resolve(cwd: '"$child"')).cwd, child);
  });

  test('parity-ter-08-env strict, case matching and no inherited variables',
      () async {
    final layers = [
      {'Path': 'one', 'Keep': 'original'},
      {'PATH': 'two', 'keep': null}
    ];
    expect(mergeTerminalEnvironment(layers, windows: true).entries.single.key,
        'Path');
    expect(mergeTerminalEnvironment(layers, windows: true)['path'], 'two');
    expect(mergeTerminalEnvironment(layers, windows: false),
        {'Path': 'one', 'Keep': 'original', 'PATH': 'two'});
    final strict = await context(workspace: {
      _env: {'SECRET': 'private'}
    }).resolve(
        strictEnv: true,
        environment: const {'ONLY': r'${env:BASE}', 'DROP': null});
    expect(strict.environment, {'ONLY': r'${env:BASE}'});
    expect((await context().resolve(strictEnv: true)).environment, isEmpty);
    expect(strict.toString(), isNot(contains('private')));
  });

  test(
      'parity-ter-08-env unresolved and ambiguous references, missing directory and bounded errors',
      () async {
    final plan = await context().resolve(environment: const {
      'UNKNOWN': r'${unknown:secret}',
      'MISSING': r'${env:NOT_HERE}',
      'SAME': r'${workspaceFolder:same}',
      'FOLDER': r'${workspaceFolderBasename}',
    });
    expect(plan.environment['UNKNOWN'], r'${unknown:secret}');
    expect(plan.environment['MISSING'], '');
    expect(plan.environment['SAME'], r'${workspaceFolder:same}');
    expect(plan.environment['FOLDER'], 'same');
    expect(
        plan.issues,
        containsAll([
          TerminalLaunchIssue.ambiguousRoot,
          TerminalLaunchIssue.missingVariable,
          TerminalLaunchIssue.unresolvedVariable
        ]));
    expect(plan.toString(), isNot(contains('secret')));
    await expectLater(context().resolve(cwd: 'no such secret'),
        throwsA(_failure(TerminalLaunchIssue.missingDirectory)));
    await expectLater(context().resolve(cwd: r'${command:secret}'),
        throwsA(_failure(TerminalLaunchIssue.missingDirectory)));
    await expectLater(
        context().resolve(environment: const {'BAD=secret': 'private'}),
        throwsA(_failure(TerminalLaunchIssue.invalidEnvironment)
            .having((e) => e.toString(), 'safe', isNot(contains('secret')))));
    await expectLater(
        context().resolve(environment: {'SECRET': 'a' * (96 * 1024)}),
        throwsA(_failure(TerminalLaunchIssue.tooLarge)));
    await expectLater(
        plan.open(terminal: 1, generation: 1, isCurrent: () => false),
        throwsA(_failure(TerminalLaunchIssue.staleContext)));
  });

  if (!Platform.isWindows) return;
  test(
      'parity-ter-08-env real ConPTY environment, Unicode and working directory',
      () async {
    final root = Platform.environment['SystemRoot']!;
    final exe =
        p.join(root, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
    final script = r'''
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::WriteLine("VAR="+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($env:ALULA_SENTINEL)))
[Console]::WriteLine("CWD="+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes([Environment]::CurrentDirectory)))
if ($env:ALULA_DROP -or $env:ALULA_PRIVATE) { [Console]::WriteLine("UNEXPECTED") }
[Console]::WriteLine("END_ENV")
''';
    final encoded = base64Encode(
        Uint16List.fromList(script.codeUnits).buffer.asUint8List());
    final live = TerminalLaunchContext(
        window: 838,
        profileId: 'test',
        workspace: 'live',
        shellEnvironment: {
          for (final key in [
            'SystemRoot',
            'WINDIR',
            'PATH',
            'TEMP',
            'TMP',
            'OS',
            'USERPROFILE',
            'SystemDrive'
          ])
            if (Platform.environment[key] case final value?) key: value,
        },
        userHome: home.path,
        configuration:
            WorkspaceConfiguration(roots: WorkspaceRoots.folder(right), user: {
          _wsl: false,
          _default: 'Probe',
          _profiles: {
            'Probe': {
              'path': exe,
              'args': [
                '-NoProfile',
                '-NonInteractive',
                '-NoLogo',
                '-EncodedCommand',
                encoded
              ],
              'env': {'ALULA_DROP': null}
            }
          },
          _env: {'ALULA_SENTINEL': _raw, 'ALULA_DROP': 'delete'}
        }));
    final plan = await live.resolve(cwd: child);
    expect(plan.environment['ALULA_SENTINEL'], _raw);
    expect(plan.environment, isNot(contains('ALULA_DROP')));
    final output = await _screen(await plan.open(
        terminal: 1, generation: 1, cols: 300, isCurrent: () => true));
    expect(output, contains('VAR=${base64Encode(utf8.encode(_raw))}'));
    expect(output, contains('CWD=${base64Encode(utf8.encode(child))}'));
    expect(output, contains('END_ENV'));
    expect(output, isNot(contains('UNEXPECTED')));
  });

  test(
      'parity-ter-08-env explicit empty block, malformed input and stale release',
      () async {
    final cmd =
        p.join(Platform.environment['SystemRoot']!, 'System32', 'cmd.exe');
    final live = TerminalLaunchContext(
        window: 838,
        profileId: 'test',
        workspace: 'empty',
        userHome: home.path,
        configuration:
            WorkspaceConfiguration(roots: const WorkspaceRoots.empty(), user: {
          _wsl: false,
          _default: 'Probe',
          _profiles: {
            'Probe': {
              'path': cmd,
              'args':
                  '/d /q /c "if defined USERPROFILE (echo INHERITED) else (echo EMPTY_ENV)"'
            }
          }
        }));
    final plan = await live.resolve(strictEnv: true);
    expect(plan.environment, isEmpty);
    final output = await _screen(
        await plan.open(terminal: 2, generation: 1, isCurrent: () => true));
    expect(output, contains('EMPTY_ENV'));
    expect(output, isNot(contains('INHERITED')));
    await expectLater(
        TerminalBridge.open(
            window: 838,
            terminal: 2,
            generation: 2,
            workspace: 'empty',
            executable: cmd,
            cwd: home.path,
            environment: const {'BAD=': 'sensitive'}),
        throwsA(isA<TerminalFailure>()
            .having((e) => e.code, 'code', 'InvalidInput')));
    var checks = 0;
    await expectLater(
        plan.open(terminal: 2, generation: 3, isCurrent: () => ++checks == 1),
        throwsA(_failure(TerminalLaunchIssue.staleContext)));
    await _screen(
        await plan.open(terminal: 2, generation: 4, isCurrent: () => true));
  });
}
