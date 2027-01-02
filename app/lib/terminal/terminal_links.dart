import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'terminal_view_controller.dart';

part 'terminal_link_parser.dart';
part 'terminal_link_actions.dart';

enum TerminalLinkKind { explicit, web, localPort, file, directory, search }

/// Physical columns and row-local UTF-16 offsets, both half-open. The row
/// is viewport-relative. Never reuse coordinates from an earlier frame.
typedef TerminalLinkSpan = ({int row, int left, int right, int start, int end});
typedef _Json = Map<String, Object?>;
typedef TerminalFileProbe = Future<FileSystemEntityType> Function(String path);

class TerminalLink {
  TerminalLink._(this.kind, this.text, this.target, this.spans, this._valid,
      {this.line, this.column});
  final TerminalLinkKind kind;
  final String text, target;
  final int? line, column;
  final List<TerminalLinkSpan> spans;
  final bool Function() _valid;
  bool get current => _valid();
  bool contains(int x, int y) =>
      current && spans.any((s) => s.row == y && s.left <= x && x < s.right);
}

class TerminalLinkContext {
  TerminalLinkContext(
      {required this.cwd,
      this.home,
      this.roots = const [],
      this.fileLinks = true,
      this.providers = const [],
      this.wordSeparators,
      this.allowedSchemes = const {'http', 'https', 'file', 'mailto'},
      bool? windows})
      : windows = windows ?? Platform.isWindows;
  final String cwd;
  final String? home;
  final Iterable<String> roots;
  final bool fileLinks, windows;
  final List<TerminalLinkProvider> providers;
  final String? wordSeparators;
  final Set<String> allowedSchemes;
}

abstract interface class TerminalLinkHints {
  TerminalSurface get owner;
  Future<List<TerminalLinkSpan>> hint(TerminalPosition cell);
  void cancel();
}

/// One foreground scan per view. Pending stats cannot be aborted by dart:io.
/// Reserve their slots until they finish even after the UI drops the result.
class TerminalLinkDetector implements TerminalLinkHints {
  TerminalLinkDetector(this.owner, this.context,
      {TerminalFileProbe? probe,
      this.timeout = const Duration(milliseconds: 300)})
      : _probe = probe ?? FileSystemEntity.type;
  @override
  final TerminalSurface owner;
  final TerminalLinkContext Function() context;
  final TerminalFileProbe _probe;
  final Duration timeout;
  static int _pending = 0;
  int _generation = 0;
  Completer<void>? _cancel;

  @override
  Future<List<TerminalLinkSpan>> hint(TerminalPosition cell) async {
    final links = await detect(cell: cell, includeWords: true);
    return links.isEmpty || !links.first.current ? const [] : links.first.spans;
  }

  @override
  void cancel() {
    _generation++;
    _cancel?.complete();
    _cancel = null;
  }

  Future<List<TerminalLink>> detect(
      {TerminalPosition? cell, bool includeWords = false}) async {
    cancel();
    if (owner.closed) return const [];
    final revision = owner.screen.revision;
    final generation = _generation;
    final stop = _cancel = Completer<void>();
    bool valid() =>
        generation == _generation &&
        !owner.closed &&
        owner.screen.revision == revision;
    void changed() {
      if (generation == _generation && !valid()) cancel();
    }

    owner.addListener(changed);
    try {
      final config = context();
      final links = await Future.any<List<TerminalLink>>([
        _scan(config, cell, valid),
        stop.future.then<List<TerminalLink>>((_) => const []),
      ]);
      if (!valid()) return const [];
      if (includeWords &&
          config.wordSeparators != null &&
          links.length < 128 &&
          (cell == null || links.isEmpty)) {
        _addSearchLinks(
            owner.screen, config.wordSeparators!, cell, valid, links);
      }
      return List.unmodifiable(links);
    } finally {
      owner.removeListener(changed);
      if (identical(_cancel, stop)) _cancel = null;
    }
  }

  Future<List<TerminalLink>> _scan(TerminalLinkContext config,
      TerminalPosition? cell, bool Function() valid) async {
    final screen = owner.screen;
    final output = <TerminalLink>[];
    final paths = <(_Candidate, List<TerminalLinkSpan>)>[];
    bool wanted(List<TerminalLinkSpan> range) =>
        range.isNotEmpty &&
        (cell == null ||
            range.any((s) =>
                s.row == cell.y && s.left <= cell.x && cell.x < s.right));
    for (final link in _explicit(screen, valid)) {
      if (wanted(link.spans)) output.add(link);
      if (output.length >= 128 || cell != null && output.isNotEmpty) {
        return output;
      }
    }
    for (final group in _logicalLines(screen, cell)) {
      for (final provider in config.providers.take(8)) {
        try {
          for (final match in provider(group.text).take(32)) {
            if (match.start < 0 ||
                match.end <= match.start ||
                match.end > group.text.length ||
                match.target.isEmpty ||
                match.target.length > 2048 ||
                _bad.hasMatch(match.target)) {
              continue;
            }
            final spans = group.spans(match.start, match.end);
            if (!wanted(spans) || _overlaps(output, spans)) continue;
            output.add(TerminalLink._(
                TerminalLinkKind.explicit,
                group.text.substring(match.start, match.end),
                match.target,
                spans,
                valid));
            if (output.length >= 128 || cell != null) return output;
          }
        } on Object {
          // A failed provider cannot prevent the built-in detectors running.
        }
      }
      var files = 0;
      for (final candidate in _parse(group.text)) {
        final spans = group.spans(candidate.start, candidate.end);
        if (!wanted(spans) || _overlaps(output, spans)) {
          continue;
        }
        if (candidate.kind == TerminalLinkKind.file) {
          if (config.fileLinks && files++ < 10 && paths.length < 32) {
            paths.add((candidate, spans));
          }
        } else {
          output.add(TerminalLink._(
              candidate.kind, candidate.text, candidate.target, spans, valid));
          if (output.length >= 128) return output;
        }
      }
    }
    if (paths.isEmpty || !valid()) return output;
    _Json? metadata;
    final session = owner;
    if (session is TerminalSelectionSource &&
        (screen.integration.commands || screen.integration.cwd != null)) {
      try {
        metadata = await (session as TerminalSelectionSource).selection(
            {'commands': true, 'content': screen.content}).timeout(timeout);
      } on Exception {
        return output;
      }
      if (!valid() || metadata?['content'] != screen.content) return output;
    }
    final clock = Stopwatch()..start();
    var budget = 64;
    for (final (candidate, spans) in paths) {
      if (!valid()) return const [];
      final row = screen.viewport + spans.first.row;
      final cwd = _directory(metadata, row);
      for (final path in _locations(config, candidate.target, cwd)) {
        if (!valid()) return const [];
        if (_pending >= 8 || budget-- <= 0 || clock.elapsed >= timeout) {
          return output;
        }
        _pending++;
        FileSystemEntityType type;
        try {
          type = await Future.sync(() => _probe(path)).whenComplete(() {
            _pending--;
          }).timeout(timeout - clock.elapsed);
        } on TimeoutException {
          return output;
        } on Exception {
          continue;
        }
        if (!valid()) return const [];
        if (type != FileSystemEntityType.file &&
            type != FileSystemEntityType.directory) {
          continue;
        }
        output.add(TerminalLink._(
            type == FileSystemEntityType.directory
                ? TerminalLinkKind.directory
                : TerminalLinkKind.file,
            candidate.text,
            path,
            spans,
            valid,
            line: candidate.line,
            column: candidate.column));
        if (output.length >= 128) return output;
      }
    }
    return output;
  }
}

String? _directory(_Json? data, int row) {
  if (data == null) return null;
  for (final item in [
    data['active'],
    ...(data['commands'] as List? ?? const []).reversed
  ]) {
    if (item is! _Json) continue;
    final prompt = item['prompt'];
    if (prompt is List && (prompt[1] as int) <= row) {
      return item['cwd'] as String?;
    }
  }
  // The current directory must never be applied retroactively to output
  // that predates the first known prompt.
  if (data['active'] != null ||
      (data['commands'] as List?)?.isNotEmpty == true) {
    return null;
  }
  return data['cwd'] as String?;
}

Iterable<String> _locations(
    TerminalLinkContext context, String raw, String? cwd) sync* {
  final win = context.windows;
  final paths = win ? p.windows : p.posix;
  if (raw.toLowerCase().startsWith('file://')) {
    try {
      final uri = Uri.parse(raw);
      if (uri.host.isNotEmpty && uri.host != 'localhost') return;
      raw = uri.replace(host: '').toFilePath(windows: win);
    } on Exception {
      return;
    } on UnsupportedError {
      return;
    }
  }
  if (raw.startsWith('~/') || win && raw.startsWith('~\\')) {
    if (context.home == null) return;
    raw = paths.join(context.home!, raw.substring(2));
  }
  if (raw.isEmpty || raw.contains(RegExp(r'[\x00-\x1f\x7f]'))) return;
  final absolute = paths.isAbsolute(raw);
  final bases = absolute
      ? const ['']
      : cwd != null && paths.isAbsolute(cwd)
          ? [cwd]
          : [context.cwd, ...context.roots.take(16)];
  final seen = <String>{};
  for (final base in bases) {
    final location = paths.normalize(absolute ? raw : paths.join(base, raw));
    // No UNC, device or drive-relative probes on hover.
    if (!paths.isAbsolute(location) ||
        location.length > 4096 ||
        win &&
            (!RegExp(r'^[A-Za-z]:[\\/]').hasMatch(location) ||
                location.substring(2).contains(RegExp(r'[:*?"<>|]')))) {
      continue;
    }
    if (seen.add(win ? location.toLowerCase() : location)) yield location;
  }
}
