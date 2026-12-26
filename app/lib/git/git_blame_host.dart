import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'git_blame.dart';
import 'git_cli.dart';

class GitBlameSource {
  const GitBlameSource(
      {required this.git,
      required this.document,
      required this.version,
      required this.snapshot,
      required this.commit,
      required this.path,
      required this.readText,
      required this.isCurrent,
      this.previous,
      this.ignoreWhitespace = false,
      this.historical = false});

  final GitCli git;
  final Object document, snapshot;
  final int version;
  final String commit, path;
  final String? previous;
  final bool ignoreWhitespace, historical;
  final String? Function() readText;
  final bool Function() isCurrent;

  bool sameBase(GitBlameSource other) =>
      identical(snapshot, other.snapshot) &&
      git.root == other.git.root &&
      path == other.path &&
      previous == other.previous &&
      historical == other.historical &&
      commit == other.commit &&
      ignoreWhitespace == other.ignoreWhitespace;
}

class GitBlameFile {
  GitBlameFile._(GitBlameSource source, this._lines)
      : git = source.git,
        isCurrent = source.isCurrent,
        root = source.git.root,
        path = source.path,
        commit = source.commit,
        document = source.document,
        version = source.version;
  final GitCli git;
  final bool Function() isCurrent;
  final Object document;
  final String root, path, commit;
  final int version;
  final List<GitBlameLine> _lines;
  int get length => _lines.length;
  GitBlameLine? at(int line) =>
      line < 1 || line > length ? null : _lines[line - 1];
}

/// The first subscriber starts the active-file query. Only one decoded
/// base survives across edits. No observer means no timer, cache or runner.
class GitBlameController extends ChangeNotifier
    implements ValueListenable<GitBlameFile?> {
  GitBlameController(this._active);
  final GitBlameSource? Function() _active;
  GitBlameSource? _source;
  GitBlameBase? _base;
  GitBlameFile? _file;
  GitBlameReader? _reader;
  Timer? _timer;
  bool _disposed = false;

  @override
  GitBlameFile? get value => _file;
  bool get cached => _base != null;
  bool get reading => _reader != null;

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) refresh();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _clear();
  }

  void _clear() {
    _timer?.cancel();
    _timer = null;
    _reader?.close();
    _reader = null;
    _source = null;
    _file = null;
    _base = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _clear();
    super.dispose();
  }

  void refresh() {
    if (_disposed || !hasListeners) return;
    final next = _active(), old = _source;
    if (old == null && next == null) return;
    final reuse = old != null && next != null && old.sameBase(next);
    if (reuse &&
        identical(old.document, next.document) &&
        old.version == next.version) {
      return;
    }
    final cached = reuse ? _base : null;
    final changed = _file != null;
    _clear();
    _source = next;
    _base = cached;
    // Parent rebuilds can change the active editor. Invalidate immediately
    // but notify listeners only outside the build pass.
    if (changed) {
      scheduleMicrotask(() {
        if (!_disposed && hasListeners && _file == null) notifyListeners();
      });
    }
    if (next == null) return;
    _timer = Timer(const Duration(milliseconds: 100), () {
      _timer = null;
      unawaited(_load(next));
    });
  }

  Future<void> _load(GitBlameSource request) async {
    bool current() =>
        !_disposed && identical(request, _source) && request.isCurrent();
    if (!current()) return;
    GitBlameReader? reader;
    try {
      final text = request.readText();
      if (text == null ||
          text.length > GitBlameReader.maxSize ||
          text.contains('\x00')) {
        return;
      }
      var base = _base;
      if (base == null) {
        _reader = reader = GitBlameReader(request.git);
        final raw = await reader.read(
            commit: request.commit,
            path: request.previous ?? request.path,
            indexPath: request.historical ? null : request.path,
            ignoreWhitespace: request.ignoreWhitespace);
        if (raw == null || !current()) return;
        base = await compute<GitBlameRaw, GitBlameBase>(parseGitBlame, raw);
        if (!current()) return;
        _base = base;
      }
      final lines = await compute(projectGitBlame, (base: base, text: text));
      if (!current()) return;
      _file = GitBlameFile._(request, lines);
      notifyListeners();
    } on Exception {
      // Missing history, large or binary blobs, cancelled or failed reads
      // all leave this version without an attribution.
      if (current()) _base = null;
    } finally {
      reader?.close();
      if (identical(reader, _reader)) _reader = null;
    }
  }
}

class GitBlameHost extends StatefulWidget {
  const GitBlameHost({super.key, required this.active, required this.child});
  final GitBlameSource? Function() active;
  final Widget child;
  static ValueListenable<GitBlameFile?> of(BuildContext context) =>
      context.findAncestorStateOfType<_GitBlameHostState>()!.model;
  @override
  State<GitBlameHost> createState() => _GitBlameHostState();
}

class _GitBlameHostState extends State<GitBlameHost> {
  late final model = GitBlameController(() => widget.active());
  @override
  void didUpdateWidget(GitBlameHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    model.refresh();
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
