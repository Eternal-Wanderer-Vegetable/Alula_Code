import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'terminal_history.dart';
import 'terminal_paste.dart';
import 'terminal_run.dart';
import 'terminal_view_controller.dart';

final _unsafe =
    RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]');

/// Paths are data. Never use the displayed label as a shell argument.
String? terminalDirectoryCommand(String raw, String shell,
    {required bool windows}) {
  if (_unsafe.hasMatch(raw) || raw.contains(RegExp(r'[\r\n\t]'))) return null;
  final paths = windows ? p.windows : p.posix;
  final unixPath = p.posix.isAbsolute(raw);
  if (!paths.isAbsolute(raw) && !unixPath) return null;
  if (shell == 'pwsh' || shell == 'powershell') {
    if (RegExp(r'[\u2018-\u201b]').hasMatch(raw)) return null;
    final quoted = raw.replaceAll("'", "''");
    return raw.contains(RegExp(r'[\[\]*?]'))
        ? "cd -LiteralPath '$quoted'"
        : "cd '$quoted'";
  }
  if (shell == 'cmd' && windows) {
    if (raw.contains(RegExp(r'[%!"]')) || raw.startsWith(r'\\')) return null;
    return 'cd /d "$raw"';
  }
  if (const {'bash', 'sh', 'zsh', 'dash', 'ksh', 'fish'}.contains(shell)) {
    final value = windows ? raw.replaceAll('\\', '/') : raw;
    final quoted = shell == 'fish'
        ? value.replaceAll('\\', '\\\\').replaceAll("'", "\\'")
        : value.replaceAll("'", r"'\''");
    return "cd '$quoted'";
  }
  return null;
}

String? terminalRecentInput(String raw,
    {required bool execute, required bool bracketed}) {
  if (raw.trim().isEmpty ||
      raw.length > TerminalPaste.maxUnits ||
      _unsafe.hasMatch(raw)) {
    return null;
  }
  if (execute) return terminalExecution(raw);
  // A literal CR/LF accepts a line on an ordinary prompt. Tab can invoke
  // completion. Only admit these as data inside a bracketed paste.
  if (!bracketed && raw.contains(RegExp(r'[\r\n\t]'))) return null;
  return TerminalPaste.wrap(
      raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n'), bracketed);
}

typedef _Record = Map<String, Object?>;
int? _line(Object? at) => switch (at) { [int _, final int y] => y, _ => null };

class TerminalRecentItem {
  TerminalRecentItem(this.entry, {this.record, this.executing = false});
  final TerminalHistoryEntry entry;
  final Map<String, Object?>? record;
  final bool executing;
  String get raw => entry.value;
  late final String label = raw
      .replaceAll(RegExp(r'\r\n?|\n'), '⏎')
      .replaceAll(RegExp(r'\s{3,}'), '⋯');
  late final String _search = label.toLowerCase();
  // Only identifiers are written to workspace pin storage.
  late final String pin = sha256.convert(utf8.encode(raw)).toString();
  int? get first => _line(record?['prompt']) ?? _line(record?['input']);
  int? get last {
    final row = _line(record?['executed']);
    if (row == null || first == null) return first;
    return row > first! ? row - 1 : first;
  }

  bool get hasOutput {
    final start = _line(record?['executed']), end = _line(record?['end']);
    return start != null && end != null && end > start;
  }

  String? get description {
    final code = record?['exit'];
    final cwd = record?['cwd'];
    final text = [
      if (executing) '运行中',
      if (cwd is String) cwd,
      if (code is int && code != 0) code == -1 ? '失败' : '退出码 $code'
    ].join(' · ');
    return text.isEmpty ? null : text;
  }

  bool matches(String query, {required bool fuzzy}) {
    final needle = query.toLowerCase();
    if (!fuzzy) return _search.contains(needle);
    var offset = 0;
    for (final rune in needle.runes) {
      final char = String.fromCharCode(rune);
      final next = _search.indexOf(char, offset);
      if (next < 0) return false;
      offset = next + char.length;
    }
    return true;
  }

  Future<String?> output(TerminalViewController target, int content) async {
    if (!hasOutput || target.screen.content != content) return null;
    final result = await target.selection({
      'content': content,
      'extract': true,
      'unit': 'character',
      'separators': '',
      'from': [0, _line(record!['executed'])!],
      'to': [target.screen.cols - 1, _line(record!['end'])! - 1]
    });
    final text = result?['text'];
    if (result?['content'] != content ||
        target.screen.content != content ||
        text is! String) {
      return null;
    }
    return '${text.replaceAll('\r\n', '\n')}\n';
  }
}

/// Resolve scrollback markers once per picker, never once per keystroke.
Future<List<TerminalRecentItem>> terminalRecentItems(
    TerminalHistorySession session, Map<String, Object?>? metadata,
    {required bool directories}) async {
  if (!session.enabled) return const [];
  final records = <String, _Record>{};
  String? executing;
  _Record? active;
  if (!directories && metadata != null) {
    for (final item in (metadata['commands'] as List).whereType<_Record>()) {
      final name = item['command'];
      if (name is String) records[name.trim()] = item;
    }
    active = metadata['active'] as _Record?;
    if (active?['executed'] != null) {
      executing = (active?['command'] as String?)?.trim();
    }
  }
  final entries =
      await session.entries(directories: directories, executing: executing);
  return [
    if (executing != null && executing.isNotEmpty)
      TerminalRecentItem(
          TerminalHistoryEntry(executing, TerminalHistorySource.current),
          record: active,
          executing: true),
    for (final entry in entries)
      TerminalRecentItem(entry,
          record: entry.source == TerminalHistorySource.current &&
                  session.canPreview(entry.value)
              ? records[entry.value]
              : null)
  ];
}
