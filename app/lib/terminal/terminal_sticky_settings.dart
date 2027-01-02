import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Render options shared with detached windows. Match whole commands only.
/// The identifier is for comparison, never authentication or execution.
class TerminalStickySettings {
  TerminalStickySettings._(this.enabled, this.limit, this.ignored, this.toggle);
  final bool enabled;
  final int limit;
  final Set<String> ignored;
  final void Function()? toggle;

  static final defaults = TerminalStickySettings.read((_) => null);
  factory TerminalStickySettings.read(Object? Function(String) setting,
      {void Function()? toggle}) {
    final limit = setting('stickyScroll.maxLineCount');
    final ignored = setting('stickyScroll.ignoredCommands');
    final names = ignored is List
        ? ignored.whereType<String>()
        : const [
            'clear',
            'cls',
            'clear-host',
            'agent',
            'agy',
            'copilot',
            'claude',
            'codex',
            'gemini'
          ];
    return TerminalStickySettings._(
      setting('stickyScroll.enabled') != false,
      limit is num && limit.isFinite ? limit.clamp(1, 10).floor() : 5,
      Set.unmodifiable(names.take(256).where((v) => v.length <= 4096).map((v) =>
          base64Encode(sha256.convert(utf8.encode(v.toLowerCase())).bytes))),
      toggle,
    );
  }

  List<Object> get wire => [enabled, limit, ignored.toList()];
  factory TerminalStickySettings.decode(List data, void Function()? toggle) =>
      TerminalStickySettings._(
          data[0] == true,
          (data[1] as int).clamp(1, 10),
          Set.unmodifiable((data[2] as List).whereType<String>().take(256)),
          toggle);
}
