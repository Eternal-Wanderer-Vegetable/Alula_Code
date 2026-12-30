part of 'terminal_profile_detector.dart';

extension _WindowsSources on _Scan {
  String? under(String variable, String path) {
    final base = env[variable];
    return base == null || !paths.isAbsolute(base)
        ? null
        : paths.join(base, path);
  }

  Future<List<String>> powerShellPaths(String legacy) async {
    final stable = <String>[], preview = <String>[];
    final versionPattern = RegExp(r'^([0-9]+)(-preview)?$');
    for (final base in {
      under('PROGRAMW6432', 'PowerShell'),
      under('PROGRAMFILES', 'PowerShell'),
      under('PROGRAMFILES(X86)', 'PowerShell')
    }.nonNulls) {
      final dirs = await read(() => probe.children(base), const <String>[]);
      final versions = dirs.where(versionPattern.hasMatch).toList();
      int version(String dir) => int.tryParse(dir.split('-').first) ?? 0;
      versions.sort((a, b) => version(b).compareTo(version(a)));
      for (final dir in versions.take(16)) {
        (dir.endsWith('-preview') ? preview : stable)
            .add(paths.join(base, dir, 'pwsh.exe'));
      }
    }
    final apps = under('LOCALAPPDATA', r'Microsoft\WindowsApps');
    final store = <String>[], storePreview = <String>[];
    if (apps != null) {
      for (final dir
          in await read(() => probe.children(apps), const <String>[])) {
        if (dir.startsWith('Microsoft.PowerShell_')) {
          store.add(paths.join(apps, dir, 'pwsh.exe'));
        } else if (dir.startsWith('Microsoft.PowerShellPreview_')) {
          storePreview.add(paths.join(apps, dir, 'pwsh.exe'));
        }
      }
    }
    return [
      ...stable,
      ...store.take(1),
      if (under('USERPROFILE', r'.dotnet\tools\pwsh.exe') case final value?)
        value,
      ...preview,
      ...storePreview.take(1),
      if (under('USERPROFILE', r'scoop\apps\pwsh\current\pwsh.exe')
          case final value?)
        value,
      legacy,
    ];
  }

  Future<List<String>> gitBashPaths() async {
    final git = await find('git.exe');
    final roots = {
      if (git != null) paths.dirname(paths.dirname(git)),
      for (final key in ['PROGRAMW6432', 'PROGRAMFILES', 'PROGRAMFILES(X86)'])
        if (under(key, 'Git') case final value?) value,
      if (under('LOCALAPPDATA', r'Programs\Git') case final value?) value,
      if (under('LOCALAPPDATA', r'Program\Git') case final value?) value,
      if (under('USERPROFILE', r'scoop\apps\git\current') case final value?)
        value,
      if (under('USERPROFILE', r'scoop\apps\git-with-openssh\current')
          case final value?)
        value,
    };
    return [
      for (final root in roots) ...[
        paths.join(root, r'bin\bash.exe'),
        paths.join(root, r'usr\bin\bash.exe'),
      ]
    ];
  }

  Future<void> windowsCandidates(bool wsl) async {
    final sys = under(
            'WINDIR',
            env.containsKey('PROCESSOR_ARCHITEW6432')
                ? 'Sysnative'
                : 'System32') ??
        under('SYSTEMROOT', 'System32');
    final legacy = sys == null
        ? ''
        : paths.join(sys, r'WindowsPowerShell\v1.0\powershell.exe');
    sources['PowerShell'] = await powerShellPaths(legacy);
    sources['Git Bash'] = await gitBashPaths();
    const origin = ShellOrigin.windows;
    add('PowerShell', origin,
        {'source': 'PowerShell', 'icon': 'terminal-powershell'});
    add('Windows PowerShell', origin,
        {'path': legacy, 'icon': 'terminal-powershell'});
    add('Git Bash', origin, {
      'source': 'Git Bash',
      'args': const ['--login', '-i'],
      'icon': 'terminal-git-bash'
    });
    final cmd = sys == null ? '' : paths.join(sys, 'cmd.exe');
    add('Command Prompt', origin, {'path': cmd, 'icon': 'terminal-cmd'});
    final drive = env['HOMEDRIVE'];
    if (drive != null && RegExp(r'^[a-zA-Z]:$').hasMatch(drive)) {
      add(
          'Cygwin',
          origin,
          {
            'path': List.unmodifiable([
              '$drive\\cygwin64\\bin\\bash.exe',
              '$drive\\cygwin\\bin\\bash.exe'
            ]),
            'args': const ['--login']
          },
          unsafe: '');
      add(
          'bash (MSYS2)',
          origin,
          {
            'path': '$drive\\msys64\\usr\\bin\\bash.exe',
            'args': const ['--login', '-i'],
            'env': const {'CHERE_INVOKING': '1'},
            'icon': 'terminal-bash'
          },
          unsafe: '');
    }
    final cmder = under('CMDER_ROOT', r'vendor\bin\vscode_init.cmd');
    final init = cmder ?? '$drive\\cmder\\vendor\\bin\\vscode_init.cmd';
    if (await exists(init)) {
      add(
          'Cmder',
          origin,
          {
            'path': cmd,
            'args': List.unmodifiable(['/K', init])
          },
          unsafe: cmder == null ? init : null);
    }
    if (!wsl || sys == null) return;
    final tool = paths.join(sys, 'wsl.exe');
    if (!await exists(tool)) return;
    final names = await read(
        () => probe.distributions(run.future.then<void>((_) {})),
        const <String>[]);
    for (final entry in names.take(128)) {
      final name = entry.trim();
      if (name.isEmpty ||
          name.startsWith('docker-desktop') ||
          name.contains('\x00')) {
        continue;
      }
      add('$name (WSL)', ShellOrigin.wsl, {
        'path': tool,
        'args': List.unmodifiable(['-d', name]),
        'icon': name.contains('Ubuntu')
            ? 'terminal-ubuntu'
            : name.contains('Debian')
                ? 'terminal-debian'
                : 'terminal-linux'
      });
    }
  }
}
