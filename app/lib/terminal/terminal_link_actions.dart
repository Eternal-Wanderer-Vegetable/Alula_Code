part of 'terminal_links.dart';

/// Providers describe half-open UTF-16 ranges. They cannot supply an action
/// or bypass the workbench's URI and file checks.
typedef TerminalLinkProvider = Iterable<({int start, int end, String target})>
    Function(String logicalLine);

class TerminalLinkServices {
  const TerminalLinkServices(
      {this.providers = const [], this.external, this.localhost});
  final List<TerminalLinkProvider> providers;
  final Future<bool> Function(Uri)? external;

  /// P12 WEB-11 can supply a local browser here. Called only after consent.
  /// A declined or failed handoff must not trigger another opener.
  final Future<bool> Function(Uri)? localhost;
}

bool _overlaps(List<TerminalLink> links, List<TerminalLinkSpan> spans) =>
    spans.any((s) => links.any((l) => l.spans
        .any((r) => r.row == s.row && r.left < s.right && s.left < r.right)));

void _addSearchLinks(TerminalScreen screen, String separators,
    TerminalPosition? cell, bool Function() valid, List<TerminalLink> output) {
  final split = separators.codeUnits.toSet();
  for (final group in _logicalLines(screen, cell)) {
    final text = group.text;
    void add(int start, int end, String query, {int? line, int? column}) {
      if (query.isEmpty || query.length > 1024 || _bad.hasMatch(query)) return;
      final spans = group.spans(start, end);
      if (spans.isEmpty ||
          cell != null &&
              !spans.any((s) =>
                  s.row == cell.y && s.left <= cell.x && cell.x < s.right) ||
          _overlaps(output, spans)) {
        return;
      }
      output.add(TerminalLink._(TerminalLinkKind.search,
          text.substring(start, end), query, spans, valid,
          line: line, column: column));
    }

    // Preserve a missing quoted path as one query, including its location.
    for (final c in _parse(text)) {
      if (c.kind != TerminalLinkKind.file) continue;
      add(c.start, c.end, c.target, line: c.line, column: c.column);
      if (output.length >= 128 || cell != null && output.isNotEmpty) return;
    }
    var start = 0;
    for (var i = 0; i <= text.length; i++) {
      if (i < text.length &&
          text.codeUnitAt(i) > 32 &&
          !split.contains(text.codeUnitAt(i))) {
        continue;
      }
      if (start < i) {
        final query = _trim(text.substring(start, i));
        add(start, start + query.length, query);
        if (output.length >= 128 || cell != null && output.isNotEmpty) return;
      }
      start = i + 1;
    }
  }
}

bool terminalLocalUri(Uri uri) =>
    const {'localhost', '0.0.0.0', '::1'}.contains(uri.host) ||
    uri.host.startsWith('127.') && InternetAddress.tryParse(uri.host) != null;

/// Restrict the OS handoff to understood protocols, even when a user or
/// workspace setting includes arbitrary handlers.
Uri? terminalExternalUri(String raw, Set<String> allowed) {
  if (raw.isEmpty ||
      raw.length > 2048 ||
      _bad.hasMatch(raw) ||
      RegExp(r'''[\s\\<>"]''').hasMatch(raw) ||
      RegExp(r'%(?![0-9A-Fa-f]{2})').hasMatch(raw)) {
    return null;
  }
  try {
    final uri = Uri.parse(raw);
    if (!allowed.contains(uri.scheme) ||
        _bad.hasMatch(Uri.decodeComponent(raw))) {
      return null;
    }
    if (uri.scheme == 'mailto') {
      return !uri.hasAuthority &&
              !uri.hasFragment &&
              RegExp(r'^[\w.+-]+@[\w.-]+$').hasMatch(uri.path)
          ? uri
          : null;
    }
    if ((uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.port < 1 ||
        uri.port > 65535 ||
        !raw.contains('://') ||
        raw
            .substring(raw.indexOf('://') + 3)
            .split(RegExp(r'[/#?]'))
            .first
            .contains(RegExp(r'[@%]')) ||
        !(RegExp(r'^[a-z0-9._-]+$').hasMatch(uri.host) ||
            InternetAddress.tryParse(uri.host) != null)) {
      return null;
    }
    return uri;
  } on FormatException {
    return null;
  }
}

extension TerminalLinkAction on TerminalLink {
  bool get isFile =>
      kind == TerminalLinkKind.file ||
      kind == TerminalLinkKind.directory ||
      kind == TerminalLinkKind.explicit &&
          target.toLowerCase().startsWith('file://');

  /// Explicit file URIs use the same local-only path rules as printed paths.
  ({String path, int? line, int? column})? location(
      TerminalLinkContext config) {
    if (!isFile ||
        !config.fileLinks ||
        !config.allowedSchemes.contains('file')) {
      return null;
    }
    if (kind != TerminalLinkKind.explicit) {
      return (path: target, line: line, column: column);
    }
    final candidate = _path(0, target);
    if (candidate == null) return null;
    final path = _locations(config, candidate.target, null).firstOrNull;
    if (path == null) return null;
    return (path: path, line: candidate.line, column: candidate.column);
  }

  String get searchQuery {
    // Never let terminal output select a command or symbol provider.
    final value = kind == TerminalLinkKind.search
        ? target
        : (target.contains(r'\') ? p.windows : p.posix).basename(target);
    final safe = value
        .trim()
        .replaceFirst(RegExp(r'^[^a-zA-Z0-9_./\\\u0080-\uffff]+'), '');
    if (safe.isEmpty || _bad.hasMatch(safe)) return '';
    return line == null ? safe : '$safe:$line:${column ?? 1}';
  }
}

List<TerminalLink> terminalLinkChoices(Iterable<TerminalLink> links) {
  final sorted = links.where((l) => l.current).toList()
    ..sort((a, b) {
      final x = a.spans.first, y = b.spans.first;
      final row = y.row.compareTo(x.row);
      return row != 0 ? row : y.left.compareTo(x.left);
    });
  final seen = <(String, int?, int?, bool)>{};
  return [
    for (final l in sorted)
      if (seen
          .add((l.target, l.line, l.column, l.kind == TerminalLinkKind.search)))
        l
  ];
}
