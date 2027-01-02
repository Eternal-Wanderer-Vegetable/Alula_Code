part of 'terminal_history.dart';

typedef TerminalShellSource = ({String path, String label});

/// Only process-owned locations are used, never environment supplied by a
/// terminal, workspace or OSC. Remote terminals cannot fall back to local files.
TerminalShellSource? terminalShellSource(String shell,
    {required bool windows, required Map<String, String> environment}) {
  final paths = windows ? p.windows : p.posix;
  TerminalShellSource? resolve(String key, String suffix) {
    final root = environment[key];
    if (root == null || !paths.isAbsolute(root)) return null;
    final parts = suffix.split('/');
    final relative = paths.joinAll(parts);
    final alias = key == 'HOME' ? '~' : '\$$key';
    return (
      path: paths.join(root, relative),
      label: '$alias${paths.separator}$relative'
    );
  }

  return switch (shell) {
    'pwsh' when windows => resolve('APPDATA',
        'Microsoft/Windows/PowerShell/PSReadLine/ConsoleHost_history.txt'),
    'pwsh' => resolve(
        'HOME', '.local/share/powershell/PSReadline/ConsoleHost_history.txt'),
    'python' => resolve('HOME', '.python_history'),
    'bash' when !windows => resolve('HOME', '.bash_history'),
    'zsh' when !windows => resolve('HOME', '.zsh_history'),
    'fish' when !windows => (environment['XDG_DATA_HOME'] ?? '').isNotEmpty
        ? resolve('XDG_DATA_HOME', 'fish/fish_history')
        : resolve('HOME', '.local/share/fish/fish_history'),
    _ => null
  };
}

String _fishCommand(String line) {
  final result = StringBuffer();
  var slash = 0;
  for (final unit in line.codeUnits) {
    if (unit == 92) {
      slash++;
      continue;
    }
    final newline = unit == 110 && slash.isOdd;
    result.write('\\' * (newline ? slash - 1 : slash));
    result.writeCharCode(newline ? 10 : unit);
    slash = 0;
  }
  result.write('\\' * slash);
  return result.toString();
}

/// Most recent first, preserving the first occurrence in a native file as
/// the upstream parsers do. This is a parser, never a shell invocation.
List<String> parseTerminalShellHistory(String shell, String content) {
  if (content.length > _fileBudget || content.contains('\x00')) return const [];
  final result = <String>{};
  void add(String raw) {
    final command = raw.trim();
    if (!_valid(command)) return;
    result.add(command);
    if (result.length > _maximum) result.remove(result.first);
  }

  if (shell == 'zsh') {
    final extended = RegExp(r':\s\d+:\d+;');
    final separator = extended.matchAsPrefix(content) != null
        ? extended
        : RegExp(r'(?<!\\)\n');
    var start = 0;
    for (final match in separator.allMatches(content)) {
      add(content.substring(start, match.start).replaceAll('\\\n', '\n'));
      start = match.end;
    }
    add(content.substring(start).replaceAll('\\\n', '\n'));
  } else {
    int? quote;
    final pending = StringBuffer();
    for (final line in LineSplitter.split(content)) {
      switch (shell) {
        case 'python':
          add(line);
        case 'fish':
          if (line.startsWith('- cmd:')) add(_fishCommand(line.substring(6)));
        case 'pwsh':
          final more = line.endsWith('`') && '`'.allMatches(line).length.isOdd;
          if (more) {
            pending.writeln(line.substring(0, line.length - 1));
          } else {
            add((pending..write(line)).toString());
            pending.clear();
          }
        case 'bash':
          for (final c in line.codeUnits) {
            if (quote == null && (c == 34 || c == 39)) {
              quote = c;
            } else if (quote == c) {
              quote = null;
            }
          }
          if (quote != null) {
            pending.writeln(line);
          } else {
            add((pending..write(line)).toString());
            pending.clear();
          }
        default:
          return const [];
      }
    }
  }
  return result.toList().reversed.toList(growable: false);
}

Future<List<String>> _readShell(
    TerminalShellSource source, String shell) async {
  try {
    return await Isolate.run(() {
      final data = _read(source.path);
      return data == null ? <String>[] : parseTerminalShellHistory(shell, data);
    });
  } on Object {
    return const [];
  }
}
