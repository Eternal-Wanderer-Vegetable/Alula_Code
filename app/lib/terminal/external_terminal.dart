import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart' as win;

import '../configuration/configuration_layers.dart';
import 'terminal_profile_menu.dart';

const openNativeConsoleCommand = 'workbench.action.terminal.openNativeConsole';

enum ExternalTerminalFailure implements Exception {
  directory('外部终端的工作目录无效或无法访问'),
  executable('找不到外部终端程序，请检查应用设置中的可执行文件路径'),
  invalid('外部终端配置无效，请指定程序，勿附带命令或参数'),
  launch('外部终端启动失败，请检查程序和执行权限');

  const ExternalTerminalFailure(this.message);
  final String message;
}

/// A short-lived handoff to an independent application. Never persist this
/// object or render the host environment in error messages.
class ExternalTerminalLaunch {
  const ExternalTerminalLaunch(
      this.executable, this.arguments, this.cwd, this.environment);
  final String executable;
  final List<String> arguments;
  final String cwd;
  final Map<String, String> environment;

  static ExternalTerminalLaunch resolve({
    required ConfigurationLayers settings,
    required Map<String, String> host,
    required String? directory,
    required String platform,
    bool debian = false,
  }) {
    final windows = platform == 'windows';
    final paths = p.Context(style: windows ? p.Style.windows : p.Style.posix);
    final os = switch (platform) {
      'windows' => 'windows',
      'macos' => 'osx',
      'linux' => 'linux',
      _ => throw ExternalTerminalFailure.launch,
    };
    final inspected = settings.inspect('terminal.external.${os}Exec');
    final custom = inspected.source == ConfigurationLayer.defaults
        ? null
        : inspected.value;
    if (custom != null && custom is! String) {
      throw ExternalTerminalFailure.invalid;
    }
    final env = <String, String>{};
    final excluded = RegExp(
        r'^(ELECTRON_.+|GDK_PIXBUF_.+|SNAP(_.*)?|VSCODE_(?!(PORTABLE|SHELL_LOGIN|ENV_REPLACE|ENV_APPEND|ENV_PREPEND)).+)$');
    for (final entry in host.entries) {
      final name = windows ? entry.key.toUpperCase() : entry.key;
      if (!excluded.hasMatch(name)) env[name] = entry.value;
    }
    var cwd = directory ?? env[windows ? 'USERPROFILE' : 'HOME'];
    if (cwd == null || !paths.isAbsolute(cwd) || cwd.contains('\x00')) {
      throw ExternalTerminalFailure.directory;
    }
    if (windows && cwd.length >= 2 && cwd[1] == ':') {
      cwd = cwd[0].toUpperCase() + cwd.substring(1);
    }
    final program = custom is String && custom.isNotEmpty
        ? custom
        : switch (os) {
            'windows' => paths.join(
                env['WINDIR'] ?? env['SYSTEMROOT'] ?? r'C:\Windows',
                env.containsKey('PROCESSOR_ARCHITEW6432')
                    ? 'Sysnative'
                    : 'System32',
                'cmd.exe'),
            'osx' => 'Terminal.app',
            _ => debian
                ? 'x-terminal-emulator'
                : switch (env['DESKTOP_SESSION']) {
                    'gnome' || 'gnome-classic' => 'gnome-terminal',
                    'kde-plasma' => 'konsole',
                    _ => [env['COLORTERM'], env['TERM'], 'xterm']
                        .whereType<String>()
                        .firstWhere((s) => s.isNotEmpty),
                  },
          };
    if (program.trim().isEmpty ||
        program.contains('\x00') ||
        program.startsWith('-') ||
        program.length > 32767 ||
        !paths.isAbsolute(program) && paths.basename(program) != program) {
      throw ExternalTerminalFailure.invalid;
    }
    if (os == 'osx') {
      return ExternalTerminalLaunch(
          '/usr/bin/open', ['-a', program, cwd], cwd, env);
    }
    final name = paths.basename(program).toLowerCase();
    if (windows &&
        (program.contains('"') ||
            paths.extension(name).isNotEmpty && !name.endsWith('.exe'))) {
      throw ExternalTerminalFailure.invalid;
    }
    final args = switch ((windows, name)) {
      (true, 'wt' || 'wt.exe') => ['-d', '.'],
      (true, 'cmder' || 'cmder.exe') => [cwd],
      (false, 'ghostty') => ['--working-directory=$cwd'],
      _ => const <String>[],
    };
    return ExternalTerminalLaunch(program, args, cwd, env);
  }

  // Never search the selected project or a relative PATH entry implicitly.
  Future<String> _findExecutable() async {
    final program =
        Platform.isWindows && !executable.toLowerCase().endsWith('.exe')
            ? '$executable.exe'
            : executable;
    final candidates = p.isAbsolute(program)
        ? [program]
        : [
            for (final dir in (environment['PATH'] ?? '')
                .split(Platform.isWindows ? ';' : ':'))
              if (p.isAbsolute(dir)) p.join(dir, program),
          ];
    for (final path in candidates) {
      if (await File(path).exists()) return path;
    }
    throw ExternalTerminalFailure.executable;
  }

  Future<void> start({bool hidden = false, bool Function()? isCurrent}) async {
    if (!await Directory(cwd).exists().timeout(const Duration(seconds: 3))) {
      throw ExternalTerminalFailure.directory;
    }
    final path = await _findExecutable().timeout(const Duration(seconds: 5));
    if (isCurrent != null && !isCurrent()) return;
    if (Platform.isWindows) {
      await Isolate.run(() => _createConsole(path, hidden));
    } else if (Platform.isMacOS) {
      final result = await Process.run(path, arguments,
              workingDirectory: cwd,
              environment: environment,
              includeParentEnvironment: false,
              stdoutEncoding: null,
              stderrEncoding: null)
          .timeout(const Duration(seconds: 10));
      if (result.exitCode != 0) throw ExternalTerminalFailure.launch;
    } else {
      await Process.start(path, arguments,
          workingDirectory: cwd,
          environment: environment,
          includeParentEnvironment: false,
          mode: ProcessStartMode.detached);
    }
  }

  // Pass the absolute application name separately. Neither cwd nor executable
  // is interpolated into a command interpreter or a "start" expression.
  void _createConsole(String path, bool hidden) {
    final line =
        TerminalProfileLaunch.quoteWindowsArguments([path, ...arguments]);
    final keys = environment.keys.toList()..sort();
    final block = keys.map((k) => '$k=${environment[k]}').join('\x00');
    if (line.length >= 32767 ||
        block.length > 96 * 1024 ||
        line.contains('\x00') ||
        keys.any((k) =>
            k.isEmpty ||
            k.contains('=') ||
            k.contains('\x00') ||
            environment[k]!.contains('\x00'))) {
      throw ExternalTerminalFailure.invalid;
    }
    using((arena) {
      final info = arena<win.STARTUPINFO>();
      info.ref.cb = sizeOf<win.STARTUPINFO>();
      if (hidden) {
        info.ref.dwFlags = win.STARTF_USESHOWWINDOW;
        info.ref.wShowWindow = win.SW_HIDE;
      }
      final process = arena<win.PROCESS_INFORMATION>();
      final ok = win.CreateProcess(
          path.toNativeUtf16(allocator: arena),
          line.toNativeUtf16(allocator: arena),
          nullptr,
          nullptr,
          0,
          win.CREATE_NEW_CONSOLE | win.CREATE_UNICODE_ENVIRONMENT,
          '$block\x00'.toNativeUtf16(allocator: arena),
          cwd.toNativeUtf16(allocator: arena),
          info,
          process);
      if (ok == 0) throw ExternalTerminalFailure.launch;
      win.CloseHandle(process.ref.hThread);
      win.CloseHandle(process.ref.hProcess);
    });
  }
}
