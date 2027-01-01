import 'package:path/path.dart' as p;

import 'terminal_paste.dart';

const runTerminalSelection = 'workbench.action.terminal.runSelectedText';
const runTerminalFile = 'workbench.action.terminal.runActiveFile';

/// An explicit editor command executes once, including an empty current line.
/// The final Enter is outside any bracketed paste block.
String terminalExecution(String source,
    {bool currentLine = false, bool bracketed = false}) {
  final text = (currentLine ? source.trim() : source)
      .replaceAll('\r\n', '\r')
      .replaceAll('\n', '\r');
  final data = TerminalPaste.wrap(text, bracketed);
  return data.endsWith('\r') ? data : '$data\r';
}

/// Decline paths that the target shell could interpret as a different command.
/// The caller has already checked that the path names a local file.
String? terminalFileCommand(String path, String shell,
    {required bool windows}) {
  if (RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(path)) return null;
  if (!(windows ? p.windows : p.posix).isAbsolute(path)) return null;
  if (windows && path.contains('"')) return null;
  if (shell == 'pwsh' || shell == 'powershell') {
    // PowerShell treats smart single quotes as quote delimiters too.
    if (RegExp(r'[\u2018-\u201b]').hasMatch(path)) return null;
    if (RegExp(r'^[a-zA-Z0-9_./:\\-]+$').hasMatch(path)) return path;
    return "& '${path.replaceAll("'", "''")}'";
  }
  if (windows && shell == 'cmd') {
    if (path.contains('%') || path.contains('!')) return null;
    return RegExp(r'[\s&|<>()^]').hasMatch(path) ? '"$path"' : path;
  }
  if (const {'bash', 'sh', 'zsh', 'dash', 'ksh'}.contains(shell)) {
    final file = windows ? path.replaceAll('\\', '/') : path;
    return "'${file.replaceAll("'", "'\\''")}'";
  }
  return null;
}
